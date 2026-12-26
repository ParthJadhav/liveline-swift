import Foundation
import SwiftUI

final class LivelineOrderbookSummary {
    // Retain both buffers so an interior edit triggers copy-on-write and
    // changes the storage identity checked by matches(_:).
    private let source: LivelineOrderbookData
    let bidTotal: Double
    let askTotal: Double
    let totalWeight: Double
    let maxSize: Double

    init?(_ orderbook: LivelineOrderbookData) {
        guard !orderbook.bids.isEmpty || !orderbook.asks.isEmpty else { return nil }
        source = orderbook
        var weight = 0.0
        var largest = 0.001
        func sum(_ levels: [LivelineOrderbookLevel]) -> Double {
            var total = 0.0
            for level in levels {
                total += level.size
                weight += max(0, level.size)
                largest = max(largest, level.size)
            }
            return total
        }
        // Weight is one continuous sum across bids then asks. Adding the
        // two side totals instead can round differently at a pick boundary.
        bidTotal = sum(orderbook.bids)
        askTotal = sum(orderbook.asks)
        totalWeight = weight
        maxSize = largest
    }

    func matches(_ orderbook: LivelineOrderbookData) -> Bool {
        source.bids.livelineSharesStorage(with: orderbook.bids)
            && source.asks.livelineSharesStorage(with: orderbook.asks)
    }

    func pick(randomUnit: Double) -> (size: Double, isBid: Bool) {
        // Preserve the seeded draw's subtraction order, including its
        // first-level fallback if rounding leaves a positive remainder.
        var remaining = randomUnit * totalWeight
        for level in source.bids {
            remaining -= max(0, level.size)
            if remaining <= 0 { return (level.size, true) }
        }
        for level in source.asks {
            remaining -= max(0, level.size)
            if remaining <= 0 { return (level.size, false) }
        }
        if let first = source.bids.first { return (first.size, true) }
        return (source.asks[0].size, false)
    }
}

extension LivelineRenderState {
    func orderbookSummary(for orderbook: LivelineOrderbookData) -> LivelineOrderbookSummary? {
        if let orderbookSummary, orderbookSummary.matches(orderbook) { return orderbookSummary }
        orderbookSummary = LivelineOrderbookSummary(orderbook)
        return orderbookSummary
    }
}

extension LivelineRenderer {
    static func drawOrderbook(
        context: inout GraphicsContext,
        layout: LivelineLayout,
        palette: LivelinePalette,
        state: LivelineRenderState,
        orderbook: LivelineOrderbookData,
        randomSeed: UInt32?,
        textScale: LivelineTextScale,
        deltaTime: TimeInterval,
        swingMagnitude: Double,
        alpha: Double
    ) {
        guard alpha > 0.01, let summary = state.orderbookSummary(for: orderbook) else { return }

        let bidTotal = summary.bidTotal
        let askTotal = summary.askTotal
        let previousTotal = state.previousBidTotal + state.previousAskTotal
        var churn = 0.0
        if previousTotal > 0 {
            churn = min((abs(bidTotal - state.previousBidTotal) + abs(askTotal - state.previousAskTotal)) / previousTotal, 1)
        }
        state.previousBidTotal = bidTotal
        state.previousAskTotal = askTotal
        state.churnRate += (churn - state.churnRate) * (churn > state.churnRate ? 0.3 : 0.05)

        let activity = max(min(swingMagnitude * 5, 1), state.churnRate)
        let targetSpeed = CGFloat(60 + activity * 100)
        state.orderbookSpeed = LivelineMath.lerpCGFloat(state.orderbookSpeed, targetSpeed, speed: 0.05, deltaTime: deltaTime)

        let dtSeconds = deltaTime / 1000
        state.orderbookSpawnTimer += deltaTime
        let bottomY = layout.bottomY - 6
        let topY = layout.padding.top

        while state.orderbookSpawnTimer >= 40, state.orderbookLabels.count < 50, summary.totalWeight > 0 {
            state.orderbookSpawnTimer -= 40
            if state.orderbookLabels.contains(where: { abs($0.y - bottomY) < 22 }) { break }
            let randomUnit = randomSeed.map { state.nextRandom(seed: $0) } ?? Double.random(in: 0..<1)
            let picked = summary.pick(randomUnit: randomUnit)
            state.orderbookLabels.append(
                OrderbookLabel(
                    y: bottomY,
                    text: "+ \(formatOrderSize(picked.size))",
                    isBid: picked.isBid,
                    life: 6,
                    maxLife: 6,
                    intensity: 0.5 + min(picked.size / summary.maxSize, 1) * 0.5
                )
            )
        }

        for index in state.orderbookLabels.indices {
            let progress = (state.orderbookLabels[index].y - topY) / max(1, bottomY - topY)
            state.orderbookLabels[index].life -= dtSeconds
            state.orderbookLabels[index].y -= state.orderbookSpeed * (0.7 + 0.3 * progress) * CGFloat(dtSeconds)
        }
        state.orderbookLabels.removeAll { $0.life <= 0 || $0.y < topY - 14 }

        var layer = context
        layer.opacity *= alpha
        for label in state.orderbookLabels {
            let lifeRatio = label.life / label.maxLife
            let fadeIn = min((1 - lifeRatio) * 10, 1)
            let yRatio = Double((label.y - topY) / layout.chartHeight)
            let fadeOut = yRatio < 0.45 ? yRatio / 0.45 : 1
            let strength = label.intensity * fadeIn * fadeOut
            let baseColor = label.isBid ? LivelineRGBA.rise : LivelineRGBA.fall
            let fill = baseColor.blended(to: palette.backgroundRGB, t: 1 - strength)
            // The ticker column hugs the edge history scrolls off, opposite the
            // live edge, so it swaps sides with the reading direction.
            drawOrderbookText(
                label.text,
                context: &layer,
                at: CGPoint(x: layout.pastEdgeX + 8 * layout.forwardXDirection, y: label.y),
                fill: fill,
                outline: palette.backgroundRGB,
                textScale: textScale,
                isRTL: layout.isRTL
            )
        }
    }

    static func updateParticles(
        state: LivelineRenderState,
        origin: CGPoint,
        palette: LivelinePalette,
        momentum: LivelineMomentum,
        swingMagnitude: Double,
        options: LivelineDegenOptions,
        randomSeed: UInt32?
    ) {
        let shouldSpawn = momentum == .up || (momentum == .down && options.downMomentum)
        if shouldSpawn, state.previousMomentum != momentum {
            let count = Int((8 + swingMagnitude * 14) * options.scale)
            for _ in 0..<count {
                let angle = randomCGFloat(
                    in: 0...(CGFloat.pi * 2),
                    state: state,
                    seed: randomSeed
                )
                let speed = randomCGFloat(
                    in: 35...120,
                    state: state,
                    seed: randomSeed
                ) * CGFloat(options.scale)
                let velocity = CGVector(dx: cos(angle) * speed, dy: sin(angle) * speed)
                let color = momentum == .up ? palette.dotUp : palette.dotDown
                let radius = randomCGFloat(
                    in: 1.5...3.5,
                    state: state,
                    seed: randomSeed
                )
                state.particles.append(
                    Particle(
                        position: origin,
                        velocity: velocity,
                        color: color,
                        radius: radius,
                        life: 0.55,
                        maxLife: 0.55
                    )
                )
            }
            state.shakeAmplitude = CGFloat(3 + swingMagnitude * 4)
        }
        state.previousMomentum = momentum
    }

    static func drawParticles(context: inout GraphicsContext, state: LivelineRenderState, deltaTime: TimeInterval) {
        let dt = deltaTime / 1000
        for index in state.particles.indices {
            state.particles[index].life -= dt
            state.particles[index].position.x += state.particles[index].velocity.dx * CGFloat(dt)
            state.particles[index].position.y += state.particles[index].velocity.dy * CGFloat(dt)
            state.particles[index].velocity.dy += 30 * CGFloat(dt)
        }
        state.particles.removeAll { $0.life <= 0 }

        for particle in state.particles {
            var layer = context
            layer.opacity *= particle.life / particle.maxLife
            layer.fill(Path(ellipseIn: CGRect(x: particle.position.x - particle.radius, y: particle.position.y - particle.radius, width: particle.radius * 2, height: particle.radius * 2)), with: .color(particle.color))
        }
    }

    /// The orderbook overlay's size label. `currencySymbol` defaults to `"$"`
    /// rather than the locale's symbol so that snapshot renders stay
    /// byte-identical across machines; pass
    /// `LivelineFormatters.currencySymbol()` for a locale-aware label.
    static func formatOrderSize(_ size: Double, currencySymbol: String = "$") -> String {
        // `Double(Int.max)` rounds to 2^63 on 64-bit platforms, which is one
        // greater than the largest representable Int. Converting that exact
        // boundary traps, so keep it on the floating-point formatting path.
        if size >= Double(Int.max) { return currencySymbol + String(format: "%.2e", size) }
        if size >= 10 { return "\(currencySymbol)\(Int(size.rounded()))" }
        if size >= 1 { return currencySymbol + String(format: "%.1f", size) }
        return currencySymbol + String(format: "%.2f", size)
    }

    static func drawOrderbookText(
        _ text: String,
        context: inout GraphicsContext,
        at point: CGPoint,
        fill: LivelineRGBA,
        outline: LivelineRGBA,
        textScale: LivelineTextScale,
        isRTL: Bool = false
    ) {
        drawOutlinedText(
            text,
            context: &context,
            at: CGPoint(
                x: point.x + (isRTL ? -orderbookTextOffsetX : orderbookTextOffsetX),
                y: point.y
            ),
            anchor: isRTL ? .trailing : .leading,
            fill: fill.color,
            outline: outline.color,
            font: textScale.font(13, weight: .semibold, design: .monospaced)
        )
    }

    /// Softens the edge history scrolls off — the left in LTR, the right in an
    /// RTL layout where time runs the other way.
    static func drawLeftFade(context: inout GraphicsContext, layout: LivelineLayout) {
        var rect = Path()
        if layout.isRTL {
            let inner = layout.rightX - fadeEdgeWidth
            rect.addRect(CGRect(x: inner, y: 0, width: max(0, layout.size.width - inner), height: layout.size.height))
        } else {
            rect.addRect(CGRect(x: 0, y: 0, width: layout.plotLeftX + fadeEdgeWidth, height: layout.size.height))
        }
        let start = CGPoint(x: layout.pastEdgeX, y: 0)
        let end = CGPoint(x: layout.pastEdgeX + fadeEdgeWidth * layout.forwardXDirection, y: 0)
        context.blendMode = .destinationOut
        context.fill(
            rect,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black.opacity(0), location: 1),
                ]),
                startPoint: start,
                endPoint: end
            )
        )
        context.blendMode = .normal
    }
}
