import Liveline
import SwiftUI

extension StorybookCatalog {
    static let ecdfBasic = chart(
        id: .ecdfBasic,
        group: "ECDF",
        title: "Latency Percentiles",
        detail: "Exact cumulative sample fractions; repeated measurements create larger steps.",
        background: StorybookData.darkBackground
    ) {
        LivelineChart(
            ecdf: StorybookData.distributions,
            style: LivelineECDFStyle(colors: StorybookData.segmentColors),
            configuration: StorybookData.staticSnapshotConfig(theme: .dark, window: 180, suffix: " ms")
        )
    }

    static let stripPlotBasic = chart(
        id: .stripPlotBasic,
        group: "Strip plot",
        title: "Every Observation",
        detail: "Actual latency samples grouped by client, with stable perpendicular jitter.",
        background: .white
    ) {
        LivelineChart(
            stripPlot: StorybookData.distributions,
            style: LivelineStripPlotStyle(colors: StorybookData.segmentColors),
            configuration: StorybookData.staticSnapshotConfig(theme: .light, window: 180, suffix: " ms")
        )
    }
}
