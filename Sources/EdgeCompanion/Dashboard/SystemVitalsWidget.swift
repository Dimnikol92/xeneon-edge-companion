import EdgeCore
import SwiftUI

/// The first section stays in place while the other two share a detail pane.
struct ThreeSectionCard<Overview: View, Power: View, Statistics: View>: View {
  let id: UUID
  let size: WidgetSize
  @ViewBuilder var overview: () -> Overview
  @ViewBuilder var power: () -> Power
  @ViewBuilder var statistics: () -> Statistics

  private var divider: some View { Divider().overlay(Theme.track) }

  var body: some View {
    let layout = ThreeSectionLayout(size: size)
    PagedCard(id: id, count: layout.pageCount, slideWholeCard: layout == .single) { page in
      switch layout {
      case .single:
        if page == 0 { overview() }
        else if page == 1 { power() }
        else { statistics() }
      case .horizontalPair, .verticalPair:
        let stack = layout == .horizontalPair
          ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
        stack {
          overview()
          divider
          ZStack {
            if page == 0 { power() } else { statistics() }
          }
          .clipped()
        }
      case .row:
        HStack(spacing: 16) {
          overview()
          divider
          power()
          divider
          statistics()
        }
      case .expanded:
        VStack(spacing: 16) {
          HStack(spacing: 16) {
            overview()
            divider
            power()
          }
          divider
          statistics()
        }
      }
    }
  }
}

struct SystemVitalsWidget: View {
  let id: UUID
  let size: WidgetSize
  let sensors: SensorsModel
  let battery: BatteryModel

  var body: some View {
    ThreeSectionCard(id: id, size: size) {
      overview
    } power: {
      power
    } statistics: {
      statistics
    }
    .lineLimit(1)
    .minimumScaleFactor(0.65)
  }

  private func watts(_ value: Double?) -> String {
    value.map { String(format: "%.2f W", $0) } ?? "—"
  }

  private func heading(_ title: String, _ symbol: String, _ tint: Color) -> some View {
    HStack(spacing: 7) {
      Image(systemName: symbol).foregroundStyle(tint)
      Text(title).foregroundStyle(Theme.textSecondary)
    }
    .font(Theme.text(15, weight: .semibold))
    .frame(height: 26)
  }

  private var overview: some View {
    GeometryReader { geo in
      let diameter = max(1, min((geo.size.width - 16) / 2, geo.size.height * 0.46, 190))
      VStack(spacing: 8) {
        HStack {
          heading(tr("시스템 모니터", "System Vitals"), "waveform.path.ecg", Theme.cpu)
          Spacer()
          Text(watts(sensors.systemPowerWatts)).font(Theme.number(21)).foregroundStyle(Theme.warning)
        }
        chart.frame(height: geo.size.height * 0.19)
        Spacer(minLength: 0)
        HStack(spacing: 16) {
          TemperatureDial(label: "CPU", value: sensors.cpuTemperature, diameter: diameter)
          TemperatureDial(label: "GPU", value: sensors.gpuTemperature, diameter: diameter)
        }
        if !sensors.fanRPMs.isEmpty {
          Label(sensors.fanRPMs.map(String.init).joined(separator: " / ") + " rpm", systemImage: "fanblades.fill")
            .font(Theme.number(15)).foregroundStyle(Theme.textSecondary)
        }
      }
      .frame(width: geo.size.width, height: geo.size.height)
    }
  }

  private var chart: some View {
    Sparkline(values: sensors.powerHistory, tint: Theme.warning, guides: [0.25, 0.5, 0.75])
  }

  private func reading(_ label: String, _ value: String, _ color: Color) -> some View {
    HStack(spacing: 9) {
      Circle().fill(color).frame(width: 8, height: 8)
      Text(label).font(Theme.text(15, weight: .medium)).foregroundStyle(Theme.textSecondary)
      Spacer(minLength: 4)
      Text(value).font(Theme.number(17)).foregroundStyle(Theme.textPrimary)
    }
  }

  private var power: some View {
    let rails = sensors.usbWatts
    let rest = StudioRail.remainder(total: sensors.systemPowerWatts, readings: rails)
    return VStack(alignment: .leading, spacing: 9) {
      heading(tr("시스템 전력", "System power"), "bolt.fill", Theme.warning)
      Text(watts(sensors.systemPowerWatts)).font(Theme.number(36, weight: .bold)).foregroundStyle(Theme.textPrimary)
      Divider().overlay(Theme.track)
      if battery.hasBattery {
        reading(tr("배터리", "Battery"), battery.percent.map { "\($0)%" } ?? "—", Theme.battery)
        if let h = battery.healthPercent { reading(tr("성능 상태", "Health"), "\(h)%", Theme.cpu) }
        if let c = battery.cycleCount { reading(tr("사이클", "Cycles"), String(c), Theme.gpu) }
        if battery.isPluggedIn, let w = battery.adapterWatts {
          reading(tr("어댑터 정격", "Adapter rating"), "\(w) W", Theme.warning)
        }
        if battery.isCharging { Text(tr("충전 중", "Charging")).foregroundStyle(Theme.battery) }
      } else if !rails.isEmpty {
        reading(tr("Mac 및 기타 (추정)", "Mac & other (est.)"), watts(rest), Theme.warning)
        reading(tr("후면 TB", "Rear TB"), watts(StudioRail.rearThunderbolt(rails)), Theme.cpu)
        reading(tr("후면 USB-A", "Rear USB-A"), watts(rails[.usbA]), Theme.disk)
        reading(tr("전면 USB-C", "Front USB-C"), watts(rails[.front]), Theme.gpu)
      } else {
        Text(tr("최근 전력", "Recent system power")).foregroundStyle(Theme.textSecondary)
        chart
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var statistics: some View {
    let session = sensors.powerSession
    let minutes = Int(session.seconds) / 60
    return GeometryReader { geo in
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          heading(tr("통계", "Statistics"), "chart.xyaxis.line", Theme.warning)
          Spacer()
          Text(tr("최근 측정값", "Recent samples")).font(Theme.text(13)).foregroundStyle(Theme.textTertiary)
        }
        chart
        HStack(spacing: 6) {
          Stat(label: tr("최소", "Min"), value: watts(session.minimum), tint: Theme.cpu, size: 17)
          Spacer(minLength: 0)
          Stat(label: tr("평균", "Average"), value: watts(session.average), size: 17)
          Spacer(minLength: 0)
          Stat(label: tr("최대", "Peak"), value: watts(session.peak), tint: Theme.heat, size: 17)
        }
        Divider().overlay(Theme.track)
        reading(tr("측정 시간", "Sampled") + " · " + String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, Int(session.seconds) % 60),
                session.seconds > 0 ? String(format: "%.3f Wh", session.wattHours) : "—", Theme.warning)
      }
      .frame(width: geo.size.width, height: geo.size.height)
    }
  }
}
