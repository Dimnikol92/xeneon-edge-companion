import Foundation
import Testing
@testable import EdgeCore

@Suite struct UsageTests {
  /// Dec 23 2026, 10:10 in Athens (UTC+2).
  private let now = Date(timeIntervalSince1970: 1_798_013_400)
  private let threePM = Date(timeIntervalSince1970: 1_798_030_800)

  private func snapshot(_ used: Double, resets: Date?, at date: Date, fromLog: Bool = false) -> UsageSnapshot {
    UsageSnapshot(fiveHour: UsageWindow(usedPercent: used, resetsAt: resets), weekly: nil, updatedAt: date, fromLog: fromLog)
  }

  @Test func readsUsageText() {
    let text = """
    You are currently using your subscription to power your Claude Code usage

    Current session: 1% used · 9m of 5h · resets Dec 23 at 3pm (Europe/Athens)
    Current week (all models): 12% used · day 2 of 7 · resets Dec 28 at 6:30pm (Europe/Athens)
    Current week (Opus): 40% used · resets Dec 28 at 6pm (Europe/Athens)

    Last 24h · 21 requests · 1 session
      100%  Check which models your subagents use
    """
    let usage = ClaudeUsageText.parse(text, now: now)
    #expect(usage?.fiveHour == UsageWindow(usedPercent: 1, resetsAt: threePM))
    #expect(usage?.weekly == UsageWindow(usedPercent: 12, resetsAt: Date(timeIntervalSince1970: 1_798_475_400)))
    #expect(usage?.updatedAt == now)
  }

  @Test func readsMidnightNoonAndMissingParts() {
    func resets(_ s: String) -> TimeInterval? {
      ClaudeUsageText.parse("Current session: 5% used · resets \(s)", now: now)?.fiveHour?.resetsAt?.timeIntervalSince(now)
    }
    #expect(resets("Dec 24 at 12am (Europe/Athens)") == TimeInterval(13 * 3600 + 50 * 60))
    #expect(resets("Dec 23 at 12pm (Europe/Athens)") == TimeInterval(3600 + 50 * 60))
    #expect(resets("3pm (Europe/Athens)") == TimeInterval(4 * 3600 + 50 * 60))
    let unused = ClaudeUsageText.parse("Current session: 0% used", now: now)
    #expect(unused?.fiveHour == UsageWindow(usedPercent: 0, resetsAt: nil))
  }

  @Test func resetAfterNewYear() {
    let dec30 = now.addingTimeInterval(7 * 86400)
    let usage = ClaudeUsageText.parse("Current week (all models): 5% used · resets Jan 4 at 6pm (Europe/Athens)", now: dec30)
    #expect(usage?.weekly?.resetsAt == Date(timeIntervalSince1970: 1_799_078_400))
  }

  @Test func rejectsUnknownText() {
    #expect(ClaudeUsageText.parse("", now: now) == nil)
    #expect(ClaudeUsageText.parse("Failed to load usage data", now: now) == nil)
    #expect(ClaudeUsageText.parse("Current session: 5% used · resets soon", now: now) == nil)
  }

  @Test func windowExpires() {
    let usage = snapshot(60, resets: threePM, at: now)
    #expect(!usage.hasExpiredWindow(at: now))
    #expect(usage.hasExpiredWindow(at: threePM))
    #expect(!snapshot(0, resets: nil, at: now).hasExpiredWindow(at: threePM))
  }

  @Test func staleLocalReadingDoesNotReplaceLive() {
    let live = snapshot(40, resets: threePM, at: now)
    // An idle session repeats old numbers with a new timestamp.
    #expect(live.merging(local: snapshot(10, resets: threePM, at: now.addingTimeInterval(300))) == live)
    // A log from an earlier window.
    let earlier = threePM.addingTimeInterval(-5 * 3600)
    #expect(live.merging(local: snapshot(90, resets: earlier, at: now.addingTimeInterval(300), fromLog: true)) == live)
    // An unused window isn't replaced by one that was over before we asked.
    let unused = snapshot(0, resets: nil, at: now)
    #expect(unused.merging(local: snapshot(90, resets: earlier, at: now.addingTimeInterval(-60))) == unused)
  }

  @Test func newerLocalReadingCounts() {
    let live = snapshot(40, resets: threePM, at: now)
    let later = now.addingTimeInterval(60)
    let more = live.merging(local: snapshot(43, resets: threePM.addingTimeInterval(20), at: later))
    #expect(more.fiveHour?.usedPercent == 43)
    #expect(more.updatedAt == later)
    let next = live.merging(local: snapshot(2, resets: threePM.addingTimeInterval(5 * 3600), at: later, fromLog: true))
    #expect(next.fiveHour?.usedPercent == 2)
    #expect(next.fromLog)
    let started = snapshot(0, resets: nil, at: now).merging(local: snapshot(1, resets: threePM, at: later))
    #expect(started.fiveHour?.usedPercent == 1)
  }
}
