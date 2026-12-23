import EdgeCore
import Foundation

/// Claude's account-wide limits through the Claude Code CLI: `claude -p "/usage"`. Claude Code
/// makes the authenticated request itself, so this app never sees its token. The command runs
/// locally without calling a model, so it doesn't use up any of the limits.
///
/// Running `/usage` this way isn't documented and its text may change. When it can't be read, the
/// widget falls back to what the status line stored (see `ClaudeStatusLine`).
enum ClaudeUsage {
  enum FetchError: Error {
    case notFound
    case failed
    /// The CLI didn't treat `/usage` as a local command. Asking again could use up tokens.
    case unsupported
  }

  static func findBinary() -> String? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let candidates = [
      "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.local/bin/claude",
      "\(home)/.claude/local/claude", "\(home)/.npm-global/bin/claude",
    ]
    return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  /// Blocks for a second or two; call it off the main thread.
  static func fetch() -> Result<UsageSnapshot, FetchError> {
    guard let binary = findBinary() else { return .failure(.notFound) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: binary)
    // Safe mode skips the user's hooks, plugins and MCP servers.
    process.arguments = ["-p", "/usage", "--output-format", "json", "--no-session-persistence", "--safe-mode"]
    process.currentDirectoryURL = FileManager.default.temporaryDirectory
    var environment = ProcessInfo.processInfo.environment
    // Apps get a minimal PATH; an npm-installed CLI needs to find node.
    environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
    process.environment = environment
    let output = Pipe()
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return .failure(.failed) }
    let timeout = DispatchWorkItem {
      if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 20, execute: timeout)
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    timeout.cancel()

    guard process.terminationStatus == 0,
          let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let text = reply["result"] as? String else { return .failure(.failed) }
    guard reply["local_command"] as? String == "usage" else { return .failure(.unsupported) }
    guard let snapshot = ClaudeUsageText.parse(text, now: Date()) else { return .failure(.failed) }
    return .success(snapshot)
  }
}
