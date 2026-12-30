import Combine
import Foundation

@MainActor final class MusicReactive: ObservableObject {
  private struct Levels: Equatable {
    var level = 0.0
    var bass = 0.0
    var kick = 0.0
    var bands = SIMD8<Double>.zero
  }

  @Published private var levels = Levels()
  var level: Double { levels.level }
  var bass: Double { levels.bass }
  var kick: Double { levels.kick }
  var bands: SIMD8<Double> { levels.bands }

  private let meter = PillAudioMeter()
  private var detector = BassKickDetector()
  private var timer: Timer?
  private var retryAfter = Date.distantPast
  private var rawBands = [Float](repeating: 0, count: 6)

  func sync(effect: PlayingEffect) {
    guard effect.needsMeter else {
      stop()
      return
    }
    if !meter.running && Date() >= retryAfter {
      let sources = AudioMonitor.spotifySources()
      if sources.isEmpty || !meter.start(withProcesses: sources) {
        retryAfter = Date().addingTimeInterval(1.5)
        return
      }
      retryAfter = .distantPast
    }
    if meter.running && timer == nil {
      let t = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated { self?.sample() }
      }
      t.tolerance = 0.008
      timer = t
    }
  }

  private func stop() {
    guard timer != nil || meter.running || retryAfter != .distantPast else { return }
    timer?.invalidate()
    timer = nil
    if meter.running { meter.stop() }
    detector.reset()
    retryAfter = .distantPast
    if levels != Levels() { levels = Levels() }
  }

  private func sample() {
    guard meter.running else {
      stop()
      return
    }
    var lv: Float = 0
    var bs: Float = 0
    rawBands.withUnsafeMutableBufferPointer { buf in
      meter.readLevel(&lv, bass: &bs, bands: buf.baseAddress!)
    }
    var next = Levels(level: Double(lv), bass: Double(bs), kick: detector.step(bass: Double(bs)))
    for i in rawBands.indices { next.bands[i] = Double(rawBands[i]) }
    if levels != next { levels = next }
  }
}
