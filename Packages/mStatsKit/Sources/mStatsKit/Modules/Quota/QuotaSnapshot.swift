import Foundation

public struct QuotaWindow: Sendable, Equatable, Identifiable {
    public let label: String
    public let usedPercent: Double
    public let resetsAt: Date?

    public var id: String { label }
    public var percentLeft: Double { min(100, max(0, 100 - usedPercent)) }

    public init(label: String, usedPercent: Double, resetsAt: Date?) {
        self.label = label
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
    }

    /// Time until the window resets, e.g. "2h 10m" or "4d 21h"; nil if unknown.
    public func resetText(now: Date = Date()) -> String? {
        guard let resetsAt else { return nil }
        let minutes = Int(max(0, resetsAt.timeIntervalSince(now)) / 60)
        let days = minutes / 1440, hours = minutes % 1440 / 60, mins = minutes % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }
}

public struct ProviderQuota: Sendable, Equatable, Identifiable {
    public let name: String
    public let windows: [QuotaWindow]

    public var id: String { name }

    public init(name: String, windows: [QuotaWindow]) {
        self.name = name
        self.windows = windows
    }
}

/// An empty `providers` list is the "nothing found" state, not a failure: the
/// card shows a hint instead of the module going dark.
public struct QuotaSnapshot: Sendable, Equatable {
    public var providers: [ProviderQuota]

    public static let empty = QuotaSnapshot(providers: [])

    public init(providers: [ProviderQuota]) {
        self.providers = providers
    }

    /// The tightest window across all providers, for the menu bar.
    public var lowestPercentLeft: Double? {
        providers.flatMap(\.windows).map(\.percentLeft).min()
    }
}
