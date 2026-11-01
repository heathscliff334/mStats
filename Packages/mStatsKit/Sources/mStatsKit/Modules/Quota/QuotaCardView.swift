import SwiftUI

public struct QuotaCardView: View {
    @Bindable private var viewModel: QuotaViewModel

    public init(viewModel: QuotaViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        CardView(title: "AI Limits") {
            let providers = viewModel.snapshot?.providers ?? []
            if providers.isEmpty {
                UnavailableStateView(reason: "No Codex usage found yet")
            } else {
                ForEach(providers) { provider in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(provider.name).sectionLabelStyle()
                        ForEach(provider.windows) { window in
                            row(window)
                        }
                    }
                }
            }
        }
    }

    private func row(_ window: QuotaWindow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(window.label)
                    .font(Typography.legendLabel)
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                Text("\(Int(window.percentLeft.rounded()))% left")
                    .font(Typography.legendValue)
                    .foregroundStyle(Theme.primaryText)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.ringTrack)
                    Capsule()
                        .fill(color(for: window.percentLeft))
                        .frame(width: proxy.size.width * window.percentLeft / 100)
                }
            }
            .frame(height: 8)
            if let reset = window.resetText() {
                Text("Resets in \(reset)")
                    .font(Typography.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func color(for percentLeft: Double) -> Color {
        switch percentLeft {
        case ..<15: Theme.critical
        case ..<35: Theme.warning
        default: Theme.success
        }
    }
}
