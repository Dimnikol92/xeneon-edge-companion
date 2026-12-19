/// Three sections, with the first pinned when two cells are available.
public enum ThreeSectionLayout: Equatable {
  case single, horizontalPair, verticalPair, row, expanded

  public init(size: WidgetSize) {
    switch (size.columns, size.rows) {
    case (1, 1): self = .single
    case (2, 1): self = .horizontalPair
    case (1, 2): self = .verticalPair
    case (_, 1): self = .row
    default: self = .expanded
    }
  }

  public var pageCount: Int {
    switch self {
    case .single: return 3
    case .horizontalPair, .verticalPair: return 2
    case .row, .expanded: return 1
    }
  }
}

/// Physical groups tested on the M2 Max Studio. See docs/mac-studio-power-sensors.md.
public enum StudioRail: String, CaseIterable, Sendable {
  case inner = "PU1C", outer = "PU2C", front = "PU3C", usbA = "PUAC"

  /// A single pair would understate the total when the other sensor is unavailable.
  public static func rearThunderbolt(_ readings: [StudioRail: Double]) -> Double? {
    guard let inner = readings[.inner], let outer = readings[.outer],
          inner.isFinite, outer.isFinite, inner >= 0, outer >= 0 else { return nil }
    return inner + outer
  }

  public static func remainder(total: Double?, readings: [StudioRail: Double]) -> Double? {
    guard let total, total.isFinite, readings.count == allCases.count,
          readings.values.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
    let rest = total - readings.values.reduce(0, +)
    return rest >= 0 ? rest : nil
  }
}

/// Session totals survive page switches. Never integrate over a gap in monitoring.
public struct PowerSession: Equatable, Sendable {
  public private(set) var seconds = 0.0
  public private(set) var wattHours = 0.0
  public private(set) var minimum: Double?
  public private(set) var peak: Double?
  public var average: Double? { seconds > 0 ? wattHours * 3600 / seconds : minimum }
  private var previousTime: Double?
  private var previousWatts: Double?

  public init() {}

  public mutating func pause() {
    previousTime = nil
    previousWatts = nil
  }

  public mutating func record(_ watts: Double?, at time: Double) {
    guard let watts, watts.isFinite, watts >= 0 else { pause(); return }
    minimum = min(minimum ?? watts, watts)
    peak = max(peak ?? watts, watts)
    if let previousTime, let previousWatts {
      let dt = time - previousTime
      if dt > 0 && dt <= 10 {
        seconds += dt
        wattHours += (previousWatts + watts) * 0.5 * dt / 3600
      }
    }
    previousTime = time
    previousWatts = watts
  }
}
