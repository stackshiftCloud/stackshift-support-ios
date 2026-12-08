import SwiftUI

public enum SupportLocale: String, CaseIterable, Sendable {
  case en, fr, pcm
  public init(identifier: String) {
    let primary = identifier.trimmingCharacters(in: .whitespaces).lowercased()
      .split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init)
    self = primary.flatMap(SupportLocale.init(rawValue:)) ?? .en
  }
  func pick(_ text: SupportText) -> String {
    switch self {
    case .en: text.en
    case .fr: text.fr
    case .pcm: text.pcm
    }
  }
}
typealias SupportText = (en: String, fr: String, pcm: String)
struct SupportStyle {
  static let spacing: CGFloat = 16
  static let compact: CGFloat = 8
  static let control: CGFloat = 44
  static let radius: CGFloat = 12
  static let card: CGFloat = 14
  static let bubble: CGFloat = 18
  static let tail: CGFloat = 6
  static let field: CGFloat = 20
  static let send: CGFloat = 36
  static let launcher: CGFloat = 52
}
struct SupportCopy {
  let locale: SupportLocale
  func callAsFunction(_ key: Key) -> String { locale.pick(key.text) }
  func callAsFunction(_ key: Key, _ value: String) -> String {
    locale.pick(key.text).replacingOccurrences(of: "%@", with: value)
  }
  func callAsFunction(_ key: Key, _ first: String, _ second: String) -> String {
    let parts = locale.pick(key.text).components(separatedBy: "%@")
    guard parts.count == 3 else { return locale.pick(key.text) }
    return parts[0] + first + parts[1] + second + parts[2]
  }
  static func clock(_ seconds: TimeInterval) -> String {
    let whole = max(0, Int(seconds.rounded(.down)))
    return "\(whole / 60):" + String(format: "%02d", whole % 60)
  }
  func checks(_ count: Int) -> String { count == 1 ? self(.oneCheck) : "\(count) \(self(.checks))" }
  func time(_ value: String) -> String {
    guard let date = Self.date(value) else { return value }
    return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(formatLocale))
  }
  func day(_ date: Date, now: Date = Date()) -> String {
    let calendar = Calendar.current
    if calendar.isDate(date, inSameDayAs: now) { return self(.today) }
    if let previous = calendar.date(byAdding: .day, value: -1, to: now),
      calendar.isDate(date, inSameDayAs: previous)
    {
      return self(.yesterday)
    }
    return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(formatLocale))
  }
  func listTime(_ value: String, now: Date = Date()) -> String {
    guard let date = Self.date(value) else { return value }
    let calendar = Calendar.current
    let seconds = now.timeIntervalSince(date)
    if calendar.isDate(date, inSameDayAs: now) {
      if seconds < 60 { return self(.now) }
      if seconds < 3600 { return self(.minutesShort, "\(Int(seconds / 60))") }
      return time(value)
    }
    if let previous = calendar.date(byAdding: .day, value: -1, to: now),
      calendar.isDate(date, inSameDayAs: previous)
    {
      return self(.yesterday)
    }
    if seconds < 6 * 86400 {
      return date.formatted(Date.FormatStyle().weekday(.abbreviated).locale(formatLocale))
    }
    let formatter = DateFormatter()
    formatter.locale = formatLocale
    formatter.dateFormat = "d MMM"
    return formatter.string(from: date)
  }
  var formatLocale: Locale { Locale(identifier: locale == .pcm ? "en_NG" : locale.rawValue) }
  static func date(_ value: String) -> Date? {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = formatter.date(from: value) { return date }
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: value)
  }
  func timestamp(_ value: String) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let fractional = formatter.date(from: value)
    formatter.formatOptions = [.withInternetDateTime]
    guard let date = fractional ?? formatter.date(from: value) else { return value }
    return date.formatted(
      Date.FormatStyle(date: .abbreviated, time: .shortened).locale(
        Locale(identifier: locale == .pcm ? "en_NG" : locale.rawValue)))
  }
  func failure(_ value: SupportFailure) -> String {
    switch value {
    case .offline: self(.offline)
    case .expired: self(.expired)
    case .denied: self(.unavailable)
    case .invalid: self(.invalid)
    case .attachment: self(.fileError)
    }
  }
}
extension Notification.Name {
  public static let stackshiftSupportRefresh = Notification.Name("stackshiftSupportRefresh")
}
