import Foundation
import Security

public protocol SupportSessionStorage: Sendable {
  func read(_ key: String) -> String?
  func write(_ key: String, _ value: String)
  func delete(_ key: String)
}

public final class SupportMemorySessionStorage: SupportSessionStorage, @unchecked Sendable {
  private let lock = NSLock()
  private var values: [String: String] = [:]
  public init() {}
  public func read(_ key: String) -> String? { lock.withLock { values[key] } }
  public func write(_ key: String, _ value: String) { lock.withLock { values[key] = value } }
  public func delete(_ key: String) { _ = lock.withLock { values.removeValue(forKey: key) } }
}

public struct SupportKeychainSessionStorage: SupportSessionStorage {
  public let service: String
  public init(service: String = "com.stackshift.support.session") { self.service = service }
  private func query(_ key: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key,
    ]
  }
  public func read(_ key: String) -> String? {
    var request = query(key)
    request[kSecReturnData as String] = true
    request[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: AnyObject?
    guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data
    else { return nil }
    return String(data: data, encoding: .utf8)
  }
  public func write(_ key: String, _ value: String) {
    let data = Data(value.utf8)
    let attributes: [String: Any] = [
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    let status = SecItemUpdate(query(key) as CFDictionary, attributes as CFDictionary)
    guard status == errSecItemNotFound else { return }
    let insert = query(key).merging(attributes) { _, new in new }
    _ = SecItemAdd(insert as CFDictionary, nil)
  }
  public func delete(_ key: String) { _ = SecItemDelete(query(key) as CFDictionary) }
}
