import Foundation

enum OpusSDP {
  static func tune(_ sdp: String, maxAverageBitrate: Int) -> String {
    let separator = sdp.contains("\r\n") ? "\r\n" : "\n"
    var lines = sdp.components(separatedBy: separator)
    let types: [String] = lines.compactMap { line in
      guard line.lowercased().hasPrefix("a=rtpmap:"), line.lowercased().contains(" opus/48000") else {
        return nil
      }
      return line.dropFirst("a=rtpmap:".count).split(separator: " ").first.map(String.init)
    }
    let wanted: [(String, String)] = [
      ("useinbandfec", "1"), ("usedtx", "1"), ("stereo", "0"),
      ("maxaveragebitrate", String(maxAverageBitrate)),
    ]
    for type in types {
      let prefix = "a=fmtp:\(type) "
      if let index = lines.firstIndex(where: { $0.hasPrefix(prefix) }) {
        var params: [(String, String)] = lines[index].dropFirst(prefix.count)
          .split(separator: ";").map { part in
            let pair = part.trimmingCharacters(in: .whitespaces).split(
              separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            return (String(pair[0]), pair.count > 1 ? String(pair[1]) : "")
          }
        for (key, value) in wanted {
          if let at = params.firstIndex(where: { $0.0.lowercased() == key }) {
            params[at].1 = value
          } else {
            params.append((key, value))
          }
        }
        lines[index] = prefix + params.map { "\($0.0)=\($0.1)" }.joined(separator: ";")
      } else if let index = lines.firstIndex(where: { $0.hasPrefix("a=rtpmap:\(type) ") }) {
        lines.insert(prefix + wanted.map { "\($0.0)=\($0.1)" }.joined(separator: ";"), at: index + 1)
      }
    }
    return lines.joined(separator: separator)
  }
}
