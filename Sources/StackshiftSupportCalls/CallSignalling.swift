import Foundation

struct CallConnectionMachine: Equatable {
  enum Phase: Equatable {
    case connecting(since: TimeInterval)
    case connected
    case reconnecting(since: TimeInterval)
    case failed
  }

  enum Action: Equatable {
    case rebuildNow
    case rebuildAfter(TimeInterval)
    case giveUp
  }

  let window: TimeInterval
  let disconnectGrace: TimeInterval
  private(set) var phase: Phase
  private(set) var attempt = 0
  private(set) var networkAvailable = true

  init(window: TimeInterval = 20, disconnectGrace: TimeInterval = 2, startedAt: TimeInterval) {
    self.window = window
    self.disconnectGrace = disconnectGrace
    self.phase = .connecting(since: startedAt)
  }

  var state: CallConnectionState {
    switch phase {
    case .connecting: return .connecting
    case .connected: return .connected
    case .reconnecting: return .reconnecting
    case .failed: return .failed
    }
  }

  var since: TimeInterval? {
    switch phase {
    case .connecting(let since), .reconnecting(let since): return since
    default: return nil
    }
  }

  mutating func connected() -> [Action] {
    guard phase != .failed else { return [] }
    phase = .connected
    attempt = 0
    return []
  }

  mutating func disconnected(at now: TimeInterval) -> [Action] {
    switch phase {
    case .connected:
      phase = .reconnecting(since: now)
      return [.rebuildAfter(disconnectGrace)]
    default:
      return []
    }
  }

  mutating func iceFailed(at now: TimeInterval) -> [Action] {
    switch phase {
    case .failed: return []
    case .connected:
      phase = .reconnecting(since: now)
    default: break
    }
    return networkAvailable ? [.rebuildNow] : []
  }

  mutating func networkChanged(at now: TimeInterval, available: Bool) -> [Action] {
    networkAvailable = available
    switch phase {
    case .failed: return []
    case .connected: phase = .reconnecting(since: now)
    default: break
    }
    return available ? [.rebuildNow] : []
  }

  mutating func graceElapsed() -> [Action] {
    if case .reconnecting = phase, networkAvailable { return [.rebuildNow] }
    return []
  }

  mutating func rebuildFailed(at now: TimeInterval) -> [Action] {
    guard let since else { return [] }
    attempt += 1
    let delay = min(0.5 * pow(2, Double(attempt - 1)), 4)
    let remaining = since + window - now
    if remaining <= 0 { return tick(at: now) }
    return networkAvailable ? [.rebuildAfter(min(delay, remaining))] : []
  }

  mutating func tick(at now: TimeInterval) -> [Action] {
    guard let since, now - since >= window else { return [] }
    phase = .failed
    return [.giveUp]
  }

  mutating func left() { phase = .failed }

  static func deadline(window: TimeInterval, since: TimeInterval, now: TimeInterval, wall: Date) -> Date {
    wall.addingTimeInterval(window - (now - since))
  }

  static func reportedNetwork(_ kind: String) -> String {
    ["wifi", "cellular", "ethernet"].contains(kind) ? kind : "unknown"
  }
}
