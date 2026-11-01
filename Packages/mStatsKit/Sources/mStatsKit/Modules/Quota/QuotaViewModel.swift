import Foundation

public typealias QuotaViewModel = ModuleViewModel<QuotaProvider>

public extension ModuleViewModel where Provider == QuotaProvider {
    convenience init(settings: AppSettings) {
        self.init(
            provider: QuotaProvider(),
            category: "Quota",
            pollInterval: { [weak settings] in settings?.quotaPollInterval ?? 30.0 }
        )
    }
}
