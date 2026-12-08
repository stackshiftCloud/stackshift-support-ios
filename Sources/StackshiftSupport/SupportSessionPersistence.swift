import Foundation

extension StackshiftSupportClient {
  nonisolated var storageKey: String {
    var base = "\(origin.scheme ?? "https")://\(origin.host ?? "")"
    if let port = origin.port { base += ":\(port)" }
    return "stackshift.support.session:\(base):\(publishableKey)"
  }
  public func restoreStoredSession() -> SupportSession? {
    guard !destroyed, let value = storedSession() else { return nil }
    adopt(value)
    return value
  }
  func reuseStoredSession(subject: String?) throws -> SupportSession? {
    guard !destroyed else { throw SupportError.destroyed }
    guard let value = storedSession(), value.identified == (subject != nil),
      value.subject == subject
    else { return nil }
    adopt(value)
    return value
  }
  func storedSession() -> SupportSession? {
    guard let text = sessionStorage.read(storageKey) else { return nil }
    guard let value = try? JSONDecoder().decode(SupportSession.self, from: Data(text.utf8)),
      value.usable()
    else {
      forgetStoredSession()
      return nil
    }
    return value
  }
  func persist(_ value: SupportSession) {
    guard let data = try? JSONEncoder().encode(value) else { return }
    sessionStorage.write(storageKey, String(decoding: data, as: UTF8.self))
  }
  func forgetStoredSession() { sessionStorage.delete(storageKey) }
  func expireSession() {
    invalidate()
    forgetStoredSession()
  }
  private func adopt(_ value: SupportSession) {
    invalidate()
    session = value
    managed = true
    for observer in observers.values { observer.yield(generation) }
  }
}
