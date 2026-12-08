import Foundation

struct CallStatsDigest: Equatable {
  var bytesSent: Int64 = 0
  var bytesReceived: Int64 = 0
  var rttMs: Double?
  var jitterMs: Double?
  var lossPct: Double?
  var inputLevel: Double?
  var levelsByMID: [String: Double] = [:]

  static func from(_ reports: [(type: String, values: [String: Any])]) -> CallStatsDigest {
    var digest = CallStatsDigest()
    var transportBytes: (Int64, Int64)?
    var pairBytes: (Int64, Int64) = (0, 0)
    var lost: Double = 0
    var received: Double = 0
    for report in reports {
      let values = report.values
      switch report.type {
      case "transport":
        transportBytes = (
          (transportBytes?.0 ?? 0) + int(values["bytesSent"]),
          (transportBytes?.1 ?? 0) + int(values["bytesReceived"])
        )
      case "candidate-pair":
        let selected = (values["nominated"] as? Bool ?? bool(values["nominated"]))
          && (values["state"] as? String) == "succeeded"
        guard selected else { continue }
        pairBytes.0 += int(values["bytesSent"])
        pairBytes.1 += int(values["bytesReceived"])
        if let rtt = double(values["currentRoundTripTime"]) { digest.rttMs = rtt * 1000 }
      case "inbound-rtp":
        guard (values["kind"] as? String ?? values["mediaType"] as? String) == "audio" else { continue }
        if let jitter = double(values["jitter"]) {
          digest.jitterMs = max(digest.jitterMs ?? 0, jitter * 1000)
        }
        lost += max(0, double(values["packetsLost"]) ?? 0)
        received += max(0, double(values["packetsReceived"]) ?? 0)
        if let mid = values["mid"] as? String, let level = double(values["audioLevel"]) {
          digest.levelsByMID[mid] = clamp(level)
        }
      case "media-source":
        guard (values["kind"] as? String) == "audio", let level = double(values["audioLevel"]) else {
          continue
        }
        digest.inputLevel = clamp(level)
      default: continue
      }
    }
    let bytes = transportBytes ?? pairBytes
    digest.bytesSent = bytes.0
    digest.bytesReceived = bytes.1
    if lost + received > 0 { digest.lossPct = lost / (lost + received) * 100 }
    return digest
  }

  static func clamp(_ value: Double) -> Double { min(1, max(0, value)) }

  static func double(_ value: Any?) -> Double? {
    switch value {
    case let number as NSNumber: return number.doubleValue
    case let number as Double: return number
    case let number as Int: return Double(number)
    case let text as String: return Double(text)
    default: return nil
    }
  }

  static func int(_ value: Any?) -> Int64 { Int64(double(value) ?? 0) }

  static func bool(_ value: Any?) -> Bool {
    (value as? NSNumber)?.boolValue ?? (value as? String == "true")
  }
}

struct CallStatsUpload {
  static func body(
    sessionID: String?, digest: CallStatsDigest, network: String, audioOnly: Bool, final: Bool,
    networkChanged: Bool = false
  ) -> [String: Any] {
    var body: [String: Any] = [
      "bytes_sent": digest.bytesSent, "bytes_received": digest.bytesReceived, "network": network,
      "audio_only": audioOnly, "final": final,
    ]
    if let sessionID { body["session_id"] = sessionID }
    if networkChanged { body["network_changed"] = true }
    if let rtt = digest.rttMs { body["rtt_ms"] = rtt }
    if let jitter = digest.jitterMs { body["jitter_ms"] = jitter }
    if let loss = digest.lossPct { body["loss_pct"] = loss }
    return body
  }
}
