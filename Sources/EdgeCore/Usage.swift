import Foundation

/// One rate-limit window: how much is used and when it resets.
public struct UsageWindow: Codable, Equatable, Sendable {
  public var usedPercent: Double
  public var resetsAt: Date?

  public init(usedPercent: Double, resetsAt: Date?) {
    self.usedPercent = usedPercent
    self.resetsAt = resetsAt
  }

  /// The window has reset since this was read. What is used now is unknown until the next reading:
  /// the account may already be in use on another machine.
  public func hasExpired(at now: Date) -> Bool {
    resetsAt.map { $0 <= now } ?? false
  }
}

public struct UsageSnapshot: Codable, Equatable, Sendable {
  public var fiveHour: UsageWindow?
  public var weekly: UsageWindow?
  public var updatedAt: Date
  public var plan: String?
  /// True when the values come from Codex's last session log rather than a live query.
  public var fromLog = false

  public init(fiveHour: UsageWindow?, weekly: UsageWindow?, updatedAt: Date, plan: String? = nil, fromLog: Bool = false) {
    self.fiveHour = fiveHour
    self.weekly = weekly
    self.updatedAt = updatedAt
    self.plan = plan
    self.fromLog = fromLog
  }

  public func hasExpiredWindow(at now: Date) -> Bool {
    [fiveHour, weekly].contains { $0?.hasExpired(at: now) ?? false }
  }

  /// Adds a reading that only knows about this Mac (Claude Code's status line, a Codex session log)
  /// to an account-wide one. Such a reading can be older than its timestamp suggests, because an
  /// idle session repeats its last numbers. So it only counts where it is provably newer: a later
  /// window, or more used in the same window.
  public func merging(local: UsageSnapshot) -> UsageSnapshot {
    var result = self
    var changed = false
    func merge(_ path: WritableKeyPath<UsageSnapshot, UsageWindow?>) {
      guard let theirs = local[keyPath: path] else { return }
      if Self.isNewer(theirs, than: self[keyPath: path], theirDate: local.updatedAt, ourDate: updatedAt) {
        result[keyPath: path] = theirs
        changed = true
      }
    }
    merge(\.fiveHour)
    merge(\.weekly)
    if changed {
      result.updatedAt = max(updatedAt, local.updatedAt)
      result.fromLog = local.fromLog
    }
    return result
  }

  private static func isNewer(_ theirs: UsageWindow, than ours: UsageWindow?, theirDate: Date, ourDate: Date) -> Bool {
    guard let ours else { return theirDate > ourDate }
    guard let theirReset = theirs.resetsAt else { return false }
    // No reset time means nothing was used yet when we asked.
    guard let ourReset = ours.resetsAt else { return theirDate > ourDate && theirReset > theirDate }
    // Sources round the reset time differently.
    let sameWindow = abs(theirReset.timeIntervalSince(ourReset)) <= 600
    return sameWindow ? theirs.usedPercent > ours.usedPercent : theirReset > ourReset
  }
}

/// Reads the text Claude Code prints for `/usage`:
///
///     Current session: 1% used · 9m of 5h · resets Dec 23 at 3pm (Europe/Athens)
///     Current week (all models): 12% used · day 2 of 7 · resets Dec 28 at 6:30pm (Europe/Athens)
///
/// The format is not documented, so anything unexpected gives nil rather than a guess.
public enum ClaudeUsageText {
  public static func parse(_ text: String, now: Date) -> UsageSnapshot? {
    var fiveHour: UsageWindow?
    var weekly: UsageWindow?
    for line in text.split(whereSeparator: \.isNewline) {
      if fiveHour == nil, line.hasPrefix("Current session:") {
        fiveHour = window(String(line), now: now)
      } else if weekly == nil, line.hasPrefix("Current week (all models):") || line.hasPrefix("Current week:") {
        weekly = window(String(line), now: now)
      }
    }
    guard fiveHour != nil || weekly != nil else { return nil }
    return UsageSnapshot(fiveHour: fiveHour, weekly: weekly, updatedAt: now)
  }

  private static func window(_ line: String, now: Date) -> UsageWindow? {
    guard let match = line.firstMatch(of: #/:\s*(\d+(?:\.\d+)?)% used/#), let used = Double(match.1) else { return nil }
    // A reset time that is there but can't be read means the format changed.
    guard line.contains("resets ") else { return UsageWindow(usedPercent: used, resetsAt: nil) }
    guard let resets = resetDate(line, now: now) else { return nil }
    return UsageWindow(usedPercent: used, resetsAt: resets)
  }

  private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

  private static func resetDate(_ line: String, now: Date) -> Date? {
    let pattern = #/resets (?:([A-Za-z]{3}) (\d{1,2})(?: at|,) )?(\d{1,2})(?::(\d{2}))?\s?([ap]m)(?: \(([^)]+)\))?/#
    guard let m = line.firstMatch(of: pattern), let hour12 = Int(m.3), (1 ... 12).contains(hour12) else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    if let name = m.6 {
      guard let zone = TimeZone(identifier: String(name)) else { return nil }
      calendar.timeZone = zone
    }
    var parts = DateComponents()
    parts.hour = hour12 % 12 + (m.5 == "pm" ? 12 : 0)
    parts.minute = m.4.flatMap { Int($0) } ?? 0

    guard let monthName = m.1, let day = m.2.flatMap({ Int($0) }) else {
      // Only a time: the next time the clock shows it.
      return calendar.nextDate(after: now, matching: parts, matchingPolicy: .nextTime)
    }
    guard let month = months.firstIndex(of: monthName.lowercased()) else { return nil }
    parts.month = month + 1
    parts.day = day
    // The year isn't printed; take the one that puts the reset closest to now.
    let year = calendar.component(.year, from: now)
    return (year - 1 ... year + 1)
      .compactMap { y -> Date? in
        parts.year = y
        return calendar.date(from: parts)
      }
      .min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }
  }
}
