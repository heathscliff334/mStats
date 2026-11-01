import Foundation

/// Finds AI-provider usage limits from data already on disk. Only Codex today:
/// its session logs carry the limits, whereas Claude and Antigravity would need
/// stored credentials and an undocumented network call, which is a separate
/// decision.
public struct QuotaProvider: SystemMetricProvider {
    private let codexSessions: URL

    /// Codex files sessions under `sessions/YYYY/MM/DD/`. A session left open
    /// for days keeps writing into its start day, so look back a week (the
    /// length of the longest limit window), not just at today.
    private static let dayFoldersToScan = 7
    private static let filesToTry = 5
    private static let tailBytes = 512 * 1024

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        codexSessions = home.appendingPathComponent(".codex/sessions")
    }

    public func poll() async -> QuotaSnapshot {
        QuotaSnapshot(providers: [Self.codex(in: codexSessions)].compactMap { $0 })
    }

    static func codex(in sessions: URL, now: Date = Date()) -> ProviderQuota? {
        for file in recentRollouts(in: sessions) {
            if let quota = CodexRateLimits.parse(jsonl: tail(of: file), now: now) { return quota }
        }
        return nil
    }

    /// Newest-modified first, from the most recent day folders.
    private static func recentRollouts(in root: URL) -> [URL] {
        let fm = FileManager.default
        func children(_ url: URL) -> [URL] {
            ((try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [])
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        }

        var days: [URL] = []
        outer: for year in children(root) {
            for month in children(year) {
                for day in children(month) {
                    days.append(day)
                    if days.count == dayFoldersToScan { break outer }
                }
            }
        }

        let files = days.flatMap { children($0) }.filter { $0.pathExtension == "jsonl" }
        let dated = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        return dated.sorted { $0.1 > $1.1 }.prefix(filesToTry).map(\.0)
    }

    private static func tail(of file: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return "" }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > UInt64(tailBytes) ? size - UInt64(tailBytes) : 0)
        return String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self)
    }
}
