import Foundation

extension SupportMessengerStore {
  func refreshNewer(_ id: String) async {
    guard var after = rooms[id]?.messages.last?.sequence else { return await refreshLatest(id) }
    let stamp = epoch
    var fetched: [SupportMessage] = []
    do {
      for _ in 0..<20 {
        let page = try await client.messagePage(conversationID: id, after: after, locale: locale)
        fetched += page.items
        guard let next = page.nextSequence, next > after else { break }
        after = next
      }
    } catch {
      guard await valid(stamp), !Task.isCancelled else { return }
      rooms[id]?.error = classify(error)
    }
    guard await valid(stamp) else { return }
    merge(id, fetched)
  }
  func refreshLatest(_ id: String) async {
    let stamp = epoch
    do {
      let page = try await client.messagePage(conversationID: id, locale: locale)
      guard await valid(stamp) else { return }
      merge(id, page.items)
    } catch {
      guard await valid(stamp), !Task.isCancelled else { return }
      rooms[id]?.error = classify(error)
    }
  }
  func refreshDetail(_ id: String) async {
    let stamp = epoch
    do {
      let detail = try await client.conversation(id: id)
      guard await valid(stamp) else { return }
      rooms[id]?.state = detail.state
      rooms[id]?.detail = detail
    } catch {
      guard await valid(stamp), !Task.isCancelled else { return }
      rooms[id]?.error = classify(error)
      if classify(error) == .denied { rooms[id]?.available = false }
    }
  }
  private func merge(_ id: String, _ items: [SupportMessage]) {
    guard var room = rooms[id] else { return }
    if !items.isEmpty {
      room.messages = Dictionary(
        (room.messages + items).map { ($0.id, $0) }, uniquingKeysWith: { _, new in new }
      ).values.sorted { $0.sequence < $1.sequence }
    }
    room.error = nil
    rooms[id] = room
  }
}
