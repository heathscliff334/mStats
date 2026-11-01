import SwiftUI

public struct QuotaMenuBarLabel: View {
    @Bindable private var viewModel: QuotaViewModel

    public init(viewModel: QuotaViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let left = viewModel.snapshot?.lowestPercentLeft
        MenuBarTextLabel(systemImage: "gauge", text: left.map { "\(Int($0.rounded()))%" } ?? "--")
    }
}
