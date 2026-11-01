import Testing
import Foundation
@testable import mStatsKit

@Suite struct CodexRateLimitsTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func event(primary: Double, secondary: Double, resetsIn: Double = 3600) -> String {
        let reset = Int(now.timeIntervalSince1970 + resetsIn)
        return """
        {"timestamp":"t","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"codex","primary":{"used_percent":\(primary),"window_minutes":300,"resets_at":\(reset)},"secondary":{"used_percent":\(secondary),"window_minutes":10080,"resets_at":\(reset + 86400)},"plan_type":"plus"}}}
        """
    }

    @Test func readsSessionAndWeeklyWindows() throws {
        let quota = try #require(CodexRateLimits.parse(jsonl: event(primary: 8, secondary: 22), now: now))
        #expect(quota.name == "Codex")
        #expect(quota.windows.map(\.label) == ["Session", "Weekly"])
        #expect(quota.windows.map(\.percentLeft) == [92, 78])
    }

    @Test func newestEventWins() throws {
        let jsonl = [event(primary: 8, secondary: 22), event(primary: 40, secondary: 50)].joined(separator: "\n")
        let quota = try #require(CodexRateLimits.parse(jsonl: jsonl, now: now))
        #expect(quota.windows.map(\.percentLeft) == [60, 50])
    }

    @Test func skipsUnrelatedAndBrokenLines() throws {
        let jsonl = [
            event(primary: 8, secondary: 22),
            #"{"type":"event_msg","payload":{"type":"agent_message","text":"mentions rate_limits"}}"#,
            #"{"payload":{"rate_limits":null}}"#,
            #"{"payload":{"rate_limits":{"primary":{"used_percent":"oops"}}}"#,
            "not json at all rate_limits",
        ].joined(separator: "\n")
        let quota = try #require(CodexRateLimits.parse(jsonl: jsonl, now: now))
        #expect(quota.windows.map(\.percentLeft) == [92, 78])
    }

    @Test func aWindowThatHasAlreadyResetReadsAsFull() throws {
        let quota = try #require(CodexRateLimits.parse(jsonl: event(primary: 90, secondary: 10, resetsIn: -60), now: now))
        let session = quota.windows[0]
        #expect(session.percentLeft == 100)
        #expect(session.resetsAt == nil)
        // The weekly window resets a day later than the session one, so it is still live.
        #expect(quota.windows[1].percentLeft == 90)
    }

    @Test func noRateLimitsYieldsNil() {
        #expect(CodexRateLimits.parse(jsonl: "", now: now) == nil)
        #expect(CodexRateLimits.parse(jsonl: #"{"payload":{"type":"user_message"}}"#, now: now) == nil)
    }
}

@Suite struct QuotaSnapshotTests {
    private func window(used: Double, resetsIn: TimeInterval?, now: Date) -> QuotaWindow {
        QuotaWindow(label: "x", usedPercent: used, resetsAt: resetsIn.map { now.addingTimeInterval($0) })
    }

    @Test func resetTextMatchesTheReferenceFormats() {
        let now = Date()
        #expect(window(used: 0, resetsIn: 2 * 3600 + 10 * 60 + 5, now: now).resetText(now: now) == "2h 10m")
        #expect(window(used: 0, resetsIn: 4 * 86400 + 21 * 3600 + 30, now: now).resetText(now: now) == "4d 21h")
        #expect(window(used: 0, resetsIn: 8 * 60 + 5, now: now).resetText(now: now) == "8m")
        #expect(window(used: 0, resetsIn: nil, now: now).resetText(now: now) == nil)
        #expect(window(used: 0, resetsIn: -500, now: now).resetText(now: now) == "0m")
    }

    @Test func percentLeftIsClamped() {
        let now = Date()
        #expect(window(used: 130, resetsIn: nil, now: now).percentLeft == 0)
        #expect(window(used: -5, resetsIn: nil, now: now).percentLeft == 100)
    }

    @Test func lowestPercentLeftSpansAllProviders() {
        let now = Date()
        let snapshot = QuotaSnapshot(providers: [
            ProviderQuota(name: "A", windows: [window(used: 8, resetsIn: nil, now: now), window(used: 22, resetsIn: nil, now: now)]),
            ProviderQuota(name: "B", windows: [window(used: 63, resetsIn: nil, now: now)]),
        ])
        #expect(snapshot.lowestPercentLeft == 37)
        #expect(QuotaSnapshot.empty.lowestPercentLeft == nil)
    }
}

@Suite struct QuotaProviderTests {
    private func makeHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("mstats-quota-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    @discardableResult
    private func write(_ home: URL, day: String, name: String, primaryUsed: Double?, modified: Date) throws -> URL {
        let dir = home.appendingPathComponent(".codex/sessions/\(day)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(name)
        let reset = Int(Date().timeIntervalSince1970 + 3600)
        var text = #"{"type":"session_meta","payload":{}}"# + "\n"
        if let primaryUsed {
            text += #"{"payload":{"rate_limits":{"primary":{"used_percent":\#(primaryUsed),"window_minutes":300,"resets_at":\#(reset)}}}}"# + "\n"
        }
        try text.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
        return file
    }

    @Test func readsTheNewestSession() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try write(home, day: "2026/11/01", name: "rollout-a.jsonl", primaryUsed: 10, modified: Date())

        let snapshot = await QuotaProvider(home: home).poll()
        #expect(snapshot.providers.map(\.name) == ["Codex"])
        #expect(snapshot.providers[0].windows[0].percentLeft == 90)
    }

    @Test func aSessionKeptOpenFromAnEarlierDayStillCounts() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try write(home, day: "2026/10/30", name: "rollout-old.jsonl", primaryUsed: 70, modified: Date())
        try write(home, day: "2026/11/01", name: "rollout-new.jsonl", primaryUsed: 10, modified: Date().addingTimeInterval(-3600))

        let snapshot = await QuotaProvider(home: home).poll()
        #expect(snapshot.providers[0].windows[0].percentLeft == 30)
    }

    @Test func fallsBackWhenTheNewestFileHasNoLimits() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try write(home, day: "2026/11/01", name: "rollout-a.jsonl", primaryUsed: 25, modified: Date().addingTimeInterval(-600))
        try write(home, day: "2026/11/01", name: "rollout-b.jsonl", primaryUsed: nil, modified: Date())

        let snapshot = await QuotaProvider(home: home).poll()
        #expect(snapshot.providers[0].windows[0].percentLeft == 75)
    }

    @Test func missingCodexDirectoryIsEmptyNotAnError() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        #expect(await QuotaProvider(home: home).poll() == .empty)
    }
}
