import Testing
@testable import EdgeCore

@Suite struct SystemVitalsTests {
  @Test func allFootprints() {
    for columns in 1...7 {
      for rows in 1...2 {
        let size = WidgetSize(columns: columns, rows: rows)
        let layout = ThreeSectionLayout(size: size)
        #expect(layout.pageCount == max(1, 4 - size.cells))
        if size.cells >= 3 { #expect(layout == (rows == 1 ? .row : .expanded)) }
      }
    }
    #expect(ThreeSectionLayout(size: .wide) == .horizontalPair)
    #expect(ThreeSectionLayout(size: .tall) == .verticalPair)
  }

  @Test func rearThunderboltCombinesBothPairsBeforeRounding() {
    let combined = StudioRail.rearThunderbolt([.inner: 3.1208, .outer: 0.0478, .front: 11])
    #expect(abs((combined ?? 0) - 3.1686) < 0.00001)
    #expect(StudioRail.rearThunderbolt([.inner: 3]) == nil)
    #expect(StudioRail.rearThunderbolt([.outer: 0]) == nil)
    #expect(StudioRail.rearThunderbolt([.inner: 0, .outer: 0]) == 0)
  }

  @Test func studioReadings() {
    var rails: [StudioRail: Double] = [.inner: 3.1208, .outer: 0.0478, .front: 0.0462, .usbA: 0.1235]
    let estimate = StudioRail.remainder(total: 9.716, readings: rails)
    #expect(abs((estimate ?? 0) - 6.3777) < 0.00001)
    #expect(StudioRail.remainder(total: 2, readings: rails) == nil)
    #expect(StudioRail.remainder(total: nil, readings: rails) == nil)
    rails[.front] = nil
    #expect(StudioRail.remainder(total: 10, readings: rails) == nil)
  }

  @Test func timeWeightedEnergy() {
    var session = PowerSession()
    session.record(10, at: 0)
    session.record(20, at: 4)
    session.record(20, at: 10)
    #expect(session.minimum == 10)
    #expect(session.peak == 20)
    #expect(abs((session.average ?? 0) - 18) < 0.00001)
    #expect(abs(session.wattHours - 0.05) < 0.00001)
  }

  @Test func skippedSamplesAndPauses() {
    var session = PowerSession()
    session.record(10, at: 0)
    session.pause()
    session.record(10, at: 5)
    session.record(nil, at: 7)
    session.record(10, at: 10)
    session.record(10, at: 100)
    #expect(session.seconds == 0)
    #expect(session.wattHours == 0)
    session.record(10, at: 105)
    #expect(session.seconds == 5)
  }
}
