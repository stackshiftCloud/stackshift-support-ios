import Foundation

public enum CallAudioRoute: String, Sendable, Equatable, CaseIterable {
  case receiver, speaker, bluetooth, wired
}

enum CallAudioRoutes {
  static let bluetoothPorts: Set<String> = ["BluetoothHFP", "BluetoothA2DPOutput", "BluetoothLE"]
  static let wiredPorts: Set<String> = ["Headphones", "MicrophoneWired", "USBAudio"]

  static func route(forOutput port: String) -> CallAudioRoute {
    if port == "Speaker" { return .speaker }
    if bluetoothPorts.contains(port) { return .bluetooth }
    if wiredPorts.contains(port) { return .wired }
    return .receiver
  }

  static func available(inputs: [String], outputs: [String], hasReceiver: Bool) -> [CallAudioRoute] {
    let ports = Set(inputs + outputs)
    let wired = !ports.isDisjoint(with: wiredPorts)
    var routes: [CallAudioRoute] = []
    if hasReceiver && !wired { routes.append(.receiver) }
    routes.append(.speaker)
    if !ports.isDisjoint(with: bluetoothPorts) { routes.append(.bluetooth) }
    if wired { routes.append(.wired) }
    return routes
  }
}
