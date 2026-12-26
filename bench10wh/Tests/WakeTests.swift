import XCTest
import SwiftUI
import Liveline
private final class Records: @unchecked Sendable {
    private let lock=NSLock()
    private var values=[(Double,Double,Double)]()
    func add(_ note:Notification) {
        guard let info=note.userInfo, let value=info["value"] as? Double, let width=info["width"] as? Double else{return}
        lock.lock();defer{lock.unlock()}
        values.append((ProcessInfo.processInfo.systemUptime,value,width))
    }
    func all()->[(Double,Double,Double)]{
        lock.lock();defer{lock.unlock()}
        return values
    }
}
private struct Probe: View {
    let optIn:Bool, value:Double, width:CGFloat
    var body:some View {
        var cfg=LivelineChartConfiguration(window:60)
        cfg.motion.pausesWhenSettled=optIn
        cfg.fadeEffects=false
        if value==116 {cfg.loading=true}
        var data = [LivelinePoint]()
        var bars = [LivelineCandle]()
        for i in 0..<180 {
            let t: Double = 1_700_000_000.0 + Double(i)
            let close: Double = i == 179 ? value : 100.0 + Double(i % 5)
            let high: Double = Swift.max(close + 1.0, 105.0)
            data.append(LivelinePoint(time:t,value:close))
            bars.append(LivelineCandle(time:t,open:100,high:high,low:95,close:close))
        }
        return LivelineChart(data:data,value:value,candles:bars,candleWidth:1,configuration:cfg).frame(width:width,height:225)
    }
}
final class WakeTests:XCTestCase {
    @MainActor func testPauseAndWake() async throws {
        let records=Records()
        let center=NotificationCenter.default
        let observer=center.addObserver(forName:Notification.Name("10WHFrame"),object:nil,queue:nil){records.add($0)}
        defer { center.removeObserver(observer) }
        try await Task.sleep(nanoseconds:1_000_000_000)
        let scenes=UIApplication.shared.connectedScenes.compactMap{$0 as? UIWindowScene}
        print("WAKE state",UIApplication.shared.applicationState.rawValue,scenes.map{$0.activationState.rawValue})
        let window=try XCTUnwrap(scenes.flatMap{$0.windows}.first(where:{$0.isKeyWindow}))
        let host=UIHostingController(rootView:Probe(optIn:false,value:101,width:310))
        window.rootViewController=host
        func waitMs(_ ms:UInt64) async throws {try await Task.sleep(nanoseconds:ms*1_000_000)}
        func now()->Double{ProcessInfo.processInfo.systemUptime}
        try await waitMs(5500)
        let live=records.all().count
        try await waitMs(1500)
        let control=records.all().count-live
        print("WAKE default 1500ms",control)
        XCTAssertGreaterThan(control,5)
        host.rootView=Probe(optIn:true,value:102,width:310)
        let start=records.all().count
        try await waitMs(6500)
        let atSix=records.all().count
        try await waitMs(1500)
        print("WAKE first 6500-8000ms",records.all().count-atSix)
        try await waitMs(1000)
        let settled=records.all().count
        XCTAssertGreaterThan(settled-start,10)
        try await waitMs(1500)
        print("WAKE opt-in warm",settled-start,"idle 1500ms",records.all().count-settled)
        XCTAssertLessThanOrEqual(records.all().count-settled,1)
        let t=now()
        host.rootView=Probe(optIn:true,value:113,width:310)
        try await waitMs(750)
        let wakes=records.all().filter{$0.0>=t && $0.1==113}
        print("WAKE changed data",wakes.count,"first ms",((wakes.first?.0 ?? t-1)-t)*1000)
        XCTAssertGreaterThan(wakes.count,3)
        try await waitMs(8250)
        let resumed=records.all().count
        try await waitMs(1500)
        print("WAKE second idle 1500ms",records.all().count-resumed)
        XCTAssertLessThanOrEqual(records.all().count-resumed,1)
        window.rootViewController=UIViewController()
        try await waitMs(800)
        let appeared=now()
        window.rootViewController=host
        try await waitMs(750)
        let restored=records.all().filter{$0.0>=appeared && $0.1==113}
        print("WAKE return",restored.count,"first ms",((restored.first?.0 ?? appeared-1)-appeared)*1000)
        XCTAssertGreaterThan(restored.count,3)
        try await waitMs(8250)
        let afterReturn=records.all().count
        try await waitMs(1500)
        print("WAKE after return idle 1500ms",records.all().count-afterReturn)
        XCTAssertLessThanOrEqual(records.all().count-afterReturn,1)
        let resize=now()
        host.rootView=Probe(optIn:true,value:113,width:270)
        try await waitMs(750)
        let widths=records.all().filter{$0.0>=resize && $0.2<290}
        print("WAKE resize",widths.count,"first ms",((widths.first?.0 ?? resize-1)-resize)*1000)
        XCTAssertGreaterThan(widths.count,3)
        host.rootView=Probe(optIn:false,value:114,width:310)
        try await waitMs(5500)
        let last=records.all().count
        try await waitMs(1500)
        print("WAKE default restored 1500ms",records.all().count-last)
        XCTAssertGreaterThan(records.all().count-last,5)
        let active=UIHostingController(rootView:Probe(optIn:true,value:115,width:310).environment(\.scenePhase,.active))
        window.rootViewController=active
        try await waitMs(9000)
        let forced=records.all().count
        try await waitMs(1500)
        print("WAKE forced active idle 1500ms",records.all().count-forced)
        XCTAssertLessThanOrEqual(records.all().count-forced,1)
        host.rootView=Probe(optIn:true,value:116,width:310)
        window.rootViewController=host
        try await waitMs(5500)
        let loading=records.all().count
        try await waitMs(1500)
        print("WAKE loading 1500ms",records.all().count-loading)
        XCTAssertGreaterThan(records.all().count-loading,5)
    }
}
