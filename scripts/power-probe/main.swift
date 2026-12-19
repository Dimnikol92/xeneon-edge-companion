import Foundation

// Compare raw SMC values. Names and units vary by machine, so never sum channels.
func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(1)
}

let mode = CommandLine.arguments.dropFirst().first ?? "display"
guard ["display", "cpu", "snapshot"].contains(mode) else {
  fail("Usage: scripts/power-probe.sh [display|cpu|snapshot]")
}
guard let smc = SMCConnection() else { fail("Cannot open AppleSMC.") }
let keys = smc.allKeys().filter {
  let name = SMCConnection.string($0)
  return name.hasPrefix("P") || name.hasPrefix("IU") || name.hasPrefix("VU")
}.sorted()
guard !keys.isEmpty else { fail("No matching SMC sensors.") }

func sample(_ label: String) -> [UInt32: Double] {
  print("Sampling \(label) for 5 seconds…")
  var values = [UInt32: [Double]]()
  for _ in 0..<10 {
    Thread.sleep(forTimeInterval: 0.5)
    for key in keys {
      if let value = smc.readFloat(key), value.isFinite {
        values[key, default: []].append(Double(value))
      }
    }
  }
  return values.compactMapValues { readings in
    guard readings.count >= 6 else { return nil }
    let sorted = readings.sorted()
    return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
  }
}

func prompt(_ message: String) {
  print(message + " Press Return when ready.")
  guard readLine() != nil else { fail("Interactive terminal required.") }
}

func cpuSample() throws -> [UInt32: Double] {
  let job = Process()
  job.executableURL = URL(fileURLWithPath: "/usr/bin/yes")
  job.standardOutput = FileHandle.nullDevice
  try job.run()
  defer { job.terminate(); job.waitUntilExit() }
  return sample("one busy CPU core")
}

if mode == "display" {
  prompt("Note the original XENEON brightness. Set it low and leave other devices unchanged.")
}
let first = sample("baseline")
guard !first.isEmpty else { fail("No readable floating-point sensors.") }
if mode == "snapshot" {
  for key in keys {
    if let value = first[key], value != 0 {
      print(SMCConnection.string(key), String(format: "%.4f", value))
    }
  }
  exit(0)
}

let middle: [UInt32: Double]
if mode == "cpu" {
  middle = try cpuSample()
} else {
  prompt("Raise only the XENEON brightness substantially.")
  middle = sample("higher brightness")
  prompt("Return to the same low brightness.")
}
let last = sample("baseline again")
if mode == "display" { print("Restore your original brightness now.") }
print("Raw medians (PSTR is system watts). A repeatable change suggests a candidate only.")
print("Key      Before     During      After      Delta")
for key in keys {
  guard let a = first[key], let b = middle[key], let c = last[key] else { continue }
  let name = SMCConnection.string(key)
  let delta = b - (a + c) / 2
  guard abs(delta) >= 0.01 || name.hasPrefix("PU") || name == "PSTR" else { continue }
  print(name, String(format: "%10.4f %10.4f %10.4f %+10.4f", a, b, c, delta))
}
