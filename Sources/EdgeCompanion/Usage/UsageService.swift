import Combine
import EdgeCore
import Foundation

enum UsageState: Equatable {
  case unavailable(String)
  case waiting
  case ready(UsageSnapshot)
}

/// Claude Code and Codex usage limits for the dashboard, without handling any credentials:
/// - Claude: the Claude Code CLI's `/usage` gives account-wide numbers, including use on other
///   machines (see `ClaudeUsage`). Between those, Claude Code hands `rate_limits` to its status line
///   command; ours stores just those numbers in a file this service watches (see `ClaudeStatusLine`).
/// - Codex: the Codex CLI's own `app-server` answers `account/rateLimits/read`; it does the
///   authenticated request itself. See `CodexUsage`.
@MainActor
final class UsageService: ObservableObject {
  static let shared = UsageService()

  @Published private(set) var claude: UsageState = .waiting
  @Published private(set) var codex: UsageState = .waiting
  /// Ticks once a minute so reset countdowns and expired windows refresh.
  @Published private(set) var now = Date()

  private var users = 0
  private var claudeWatcher: DispatchSourceFileSystemObject?
  private var claudeTimer: Timer?
  private var claudeQuerying = false
  private var claudeUnsupported = false
  private var lastClaudeQuery = Date.distantPast
  /// The last account-wide readings, without what this Mac's own files added.
  private var liveClaude: UsageSnapshot?
  private var liveCodex: UsageSnapshot?
  private var minuteTimer: Timer?
  private var codexTimer: Timer?
  private var codexQuerying = false
  private var lastCodexQuery = Date.distantPast
  private var lastCodexActivity: Date?

  /// The usage widget calls this on appear/disappear; watchers run only while it is shown.
  func retain(_ kind: WidgetKind) {
    guard kind == .aiUsage else { return }
    users += 1
    guard users == 1 else { return }
    startClaude()
    startCodex()
    startMinuteTimer()
  }

  func release(_ kind: WidgetKind) {
    guard kind == .aiUsage else { return }
    users = max(0, users - 1)
    guard users == 0 else { return }
    claudeWatcher?.cancel()
    claudeWatcher = nil
    claudeTimer?.invalidate()
    claudeTimer = nil
    codexTimer?.invalidate()
    codexTimer = nil
    minuteTimer?.invalidate()
    minuteTimer = nil
  }

  private func startMinuteTimer() {
    guard minuteTimer == nil else { return }
    let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.now = Date() }
    }
    t.tolerance = 10
    RunLoop.main.add(t, forMode: .common)
    minuteTimer = t
  }

  // MARK: Claude

  private func startClaude() {
    if Date().timeIntervalSince(lastClaudeQuery) >= 60 { queryClaude() }
    reloadClaude()
    let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.claudeTick() }
    }
    t.tolerance = 5
    RunLoop.main.add(t, forMode: .common)
    claudeTimer = t

    let dir = ClaudeStatusLine.storeURL.deletingLastPathComponent()
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    // The file is replaced atomically, so watch the folder rather than the file itself.
    let fd = open(dir.path, O_EVTONLY)
    guard fd >= 0 else { return }
    let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
    source.setEventHandler { [weak self] in
      MainActor.assumeIsolated { self?.reloadClaude() }
    }
    source.setCancelHandler { close(fd) }
    source.resume()
    claudeWatcher = source
  }

  /// Every 5 minutes, or sooner once a window has reset and its new value is unknown.
  private func claudeTick() {
    var expired = false
    if case let .ready(snapshot) = claude { expired = snapshot.hasExpiredWindow(at: Date()) }
    if Date().timeIntervalSince(lastClaudeQuery) >= (expired ? 120 : 300) { queryClaude() }
  }

  private func queryClaude() {
    guard !claudeQuerying, !claudeUnsupported else { return }
    claudeQuerying = true
    lastClaudeQuery = Date()
    Task.detached(priority: .utility) {
      let result = ClaudeUsage.fetch()
      await MainActor.run {
        self.claudeQuerying = false
        switch result {
        case let .success(snapshot):
          if self.liveClaude == nil { Log.info(.usage, "reading Claude limits through claude /usage") }
          self.liveClaude = snapshot
        case .failure(.unsupported):
          self.claudeUnsupported = true
          Log.info(.usage, "claude /usage isn't supported by this CLI; using the status line only")
        case .failure(.failed): Log.info(.usage, "claude /usage couldn't be read")
        case .failure(.notFound): break
        }
        self.reloadClaude()
      }
    }
  }

  func reloadClaude() {
    let stored = ClaudeStatusLine.readStore()
    if let snapshot = liveClaude.map({ live in stored.map { live.merging(local: $0) } ?? live }) ?? stored {
      now = Date()
      claude = .ready(snapshot)
    } else if claudeQuerying {
      claude = .waiting
    } else if ClaudeUsage.findBinary() != nil, !claudeUnsupported {
      claude = .unavailable(tr("Claude 사용량을 읽지 못했어요", "Couldn't read Claude usage"))
    } else if ClaudeStatusLine.isConnected {
      claude = .unavailable(tr("Claude Code를 한 번 사용하면 표시돼요", "Shows after your next Claude Code reply"))
    } else {
      claude = .unavailable(tr("설정 → AI 사용량에서 Claude Code를 연결하세요", "Connect Claude Code in Settings → AI usage"))
    }
  }

  // MARK: Codex

  private func startCodex() {
    queryCodex()
    let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.codexTick() }
    }
    t.tolerance = 5
    RunLoop.main.add(t, forMode: .common)
    codexTimer = t
  }

  /// Every 30 s: re-query after fresh Codex activity (a session log changed), or every 2 minutes.
  private func codexTick() {
    let activity = CodexUsage.latestActivity()
    let sinceQuery = Date().timeIntervalSince(lastCodexQuery)
    if let activity, activity > lastCodexQuery, activity != lastCodexActivity, sinceQuery > 20 {
      lastCodexActivity = activity
      queryCodex()
    } else if sinceQuery >= 120 {
      queryCodex()
    }
  }

  func queryCodex() {
    guard !codexQuerying else { return }
    codexQuerying = true
    lastCodexQuery = Date()
    Task.detached(priority: .utility) {
      let result = CodexUsage.fetch()
      await MainActor.run {
        self.codexQuerying = false
        switch result {
        case let .success(snapshot):
          if !snapshot.fromLog { self.liveCodex = snapshot }
          // A log only knows this Mac, so it never replaces a newer live reading.
          self.now = Date()
          self.codex = .ready(snapshot.fromLog ? self.liveCodex?.merging(local: snapshot) ?? snapshot : snapshot)
        case let .failure(error):
          if case .ready = self.codex { return } // keep the last good value through a hiccup
          self.codex = .unavailable(error.message)
        }
      }
    }
  }
}
