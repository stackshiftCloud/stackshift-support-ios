import Combine
import Foundation

@MainActor public final class SupportMessengerStore: ObservableObject {
  public let client: StackshiftSupportClient
  @Published public private(set) var conversations: [SupportConversation] = []
  @Published public private(set) var totalUnread = 0
  @Published public private(set) var nextCursor: String?
  @Published public private(set) var loading = false
  @Published public private(set) var failure: SupportFailure?
  @Published var rooms: [String: SupportRoom] = [:]
  @Published public private(set) var expired = true
  @Published public internal(set) var connected = false
  @Published public internal(set) var ticketRevision = 0
  @Published public internal(set) var branding: SupportBootstrap?
  @Published public internal(set) var availability: SupportAvailability?
  @Published public internal(set) var profile: SupportVisitorProfile?
  var epoch = -1
  public var locale: SupportLocale = .en
  var observation: Task<Void, Never>?
  var realtime: SupportRealtimeSettings
  var liveTargets: [UUID: SupportLiveTarget] = [:]
  var realtimeTask: Task<Void, Never>?
  public init(client: StackshiftSupportClient) {
    self.client = client
    realtime = SupportRealtimeSettings(connector: SupportRealtimeSettings.connector(client.transport))
    observation = Task { [weak self, client] in
      for await _ in await client.sessionChanges() {
        guard !Task.isCancelled else { break }
        await self?.synchronizeSession()
      }
    }
  }
  deinit {
    observation?.cancel()
    realtimeTask?.cancel()
  }
  func synchronizeSession() async {
    let stamp = await client.sessionGeneration()
    if epoch != stamp {
      epoch = stamp
      conversations = []
      rooms = [:]
      nextCursor = nil
      totalUnread = 0
      loading = false
      failure = nil
      availability = nil
      profile = nil
    }
    expired = await client.currentSession() == nil
  }
  func valid(_ stamp: Int) async -> Bool {
    let current = await client.sessionGeneration()
    return stamp == epoch && stamp == current
  }
  func classify(_ error: Error) -> SupportFailure {
    if let error = error as? SupportError {
      if error.sessionExpired { return .expired }
      if case .http(let status, _) = error, [403, 404].contains(status) { return .denied }
      if error.definitivelyRejected { return .invalid }
      if error == .attachmentNotReady { return .attachment }
    }
    return .offline
  }
  public func refreshConversations(older: Bool = false) async {
    await synchronizeSession()
    guard !expired, !loading, !older || nextCursor != nil else { return }
    let stamp = epoch
    loading = true
    defer { if epoch == stamp { loading = false } }
    do {
      let page = try await client.conversationPage(cursor: older ? nextCursor : nil)
      var values = older ? conversations + page.items : page.items
      var cursor = page.nextCursor
      if !older, let last = conversations.last {
        while !values.contains(where: { $0.id == last.id }), let next = cursor {
          let more = try await client.conversationPage(cursor: next)
          values += more.items
          cursor = more.nextCursor
        }
      }
      guard await valid(stamp) else { return }
      conversations = values.reduce(into: [SupportConversation]()) { result, item in
        if !result.contains(where: { $0.id == item.id }) { result.append(item) }
      }
      totalUnread = page.totalUnreadCount
      nextCursor = cursor
      failure = nil
    } catch {
      guard await valid(stamp), !Task.isCancelled else { return }
      failure = classify(error)
    }
    if await valid(stamp) { loading = false }
  }
  public func refresh(conversationID id: String, older: Bool = false, latest: Bool = false) async {
    await synchronizeSession()
    guard !expired, !(rooms[id]?.loading ?? false) else { return }
    let stamp = epoch
    let current = rooms[id] ?? SupportRoom()
    if older && current.previous == nil { return }
    rooms[id, default: SupportRoom()].loading = true
    defer { if epoch == stamp { rooms[id]?.loading = false } }
    do {
      let detail = try await client.conversation(id: id)
      let page = try await client.messagePage(
        conversationID: id, before: older ? current.previous : nil, locale: locale)
      var items = page.items
      if !older, let first = current.messages.first,
        first.sequence < (items.first?.sequence ?? Int.max)
      {
        var cursor = page.previousSequence
        while let before = cursor, before > first.sequence {
          let earlier = try await client.messagePage(conversationID: id, before: before, locale: locale)
          items = earlier.items + items
          cursor = earlier.previousSequence
        }
        items.removeAll { $0.sequence < first.sequence }
      }
      guard await valid(stamp) else { return }
      let merged = older ? items + current.messages : items
      rooms[id, default: SupportRoom()].messages = Dictionary(
        merged.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new }
      ).values.sorted { $0.sequence < $1.sequence }
      rooms[id, default: SupportRoom()].previous =
        older || current.messages.isEmpty ? page.previousSequence : current.previous
      rooms[id, default: SupportRoom()].state = detail.state
      rooms[id, default: SupportRoom()].detail = detail
      rooms[id, default: SupportRoom()].available = true
      rooms[id, default: SupportRoom()].error = nil
      if latest { rooms[id, default: SupportRoom()].latestRevision += 1 }
      if !older { await refreshCase(id) }
    } catch {
      guard await valid(stamp), !Task.isCancelled else { return }
      rooms[id, default: SupportRoom()].error = classify(error)
      if classify(error) == .denied { rooms[id, default: SupportRoom()].available = false }
    }
    if await valid(stamp) { rooms[id, default: SupportRoom()].loading = false }
  }
  public func notificationReceived(conversationID: String? = nil) async {
    if let conversationID { await refresh(conversationID: conversationID) }
    await refreshConversations()
  }
  func setVisible(_ id: String, sequence: Int?) {
    guard rooms[id]?.visibleSequence != sequence else { return }
    rooms[id, default: SupportRoom()].visibleSequence = sequence
    if sequence != nil { Task { await readVisible(id) } }
  }
  func readVisible(_ id: String) async {
    guard let room = rooms[id], let sequence = room.visibleSequence, sequence > room.readSequence,
      !room.readPending, !expired
    else { return }
    let stamp = epoch
    rooms[id]?.readPending = true
    do {
      try await client.markRead(conversationID: id, sequence: sequence, expectedGeneration: stamp)
      guard await valid(stamp) else { return }
      rooms[id]?.readSequence = sequence
    } catch {}
    if await valid(stamp) { rooms[id]?.readPending = false }
  }
  public func draft(conversationID: String) -> SupportDraft {
    rooms[conversationID]?.draft ?? SupportDraft()
  }
  public func edit(conversationID: String, body: String) {
    rooms[conversationID, default: SupportRoom()].draft.body = body
  }
  public func send(conversationID id: String?, expectedGeneration: Int? = nil) async -> String? {
    await synchronizeSession()
    guard expectedGeneration == nil || expectedGeneration == epoch,
      id == nil || rooms[id!]?.available == true
    else { return nil }
    guard !expired else { return nil }
    let key = id ?? "new"
    let stamp = epoch
    guard let intent = rooms[key, default: SupportRoom()].draft.begin() else { return nil }
    do {
      let destination: String
      if let id {
        _ = try await client.send(
          conversationID: id, body: intent.body, idempotencyKey: intent.key,
          attachmentIDs: intent.attachmentIDs, expectedGeneration: stamp)
        destination = id
      } else {
        destination = try await client.createConversation(
          body: intent.body, idempotencyKey: intent.key, attachmentIDs: intent.attachmentIDs,
          expectedGeneration: stamp
        ).conversation.id
      }
      guard await valid(stamp) else { return nil }
      rooms[key]?.draft.succeeded(intent)
      rooms[key]?.error = nil
      if id == nil {
        rooms[destination, default: SupportRoom()].draft = rooms[key]?.draft ?? SupportDraft()
        rooms[key]?.draft = SupportDraft()
      }
      await refresh(conversationID: destination, latest: true)
      await refreshConversations()
      return destination
    } catch {
      guard await valid(stamp) else { return nil }
      rooms[key]?.draft.rejected(
        intent, definite: (error as? SupportError)?.definitivelyRejected == true)
      rooms[key]?.error = classify(error)
      return nil
    }
  }
  public func attach(
    conversationID: String, data: Data, filename: String, contentType: String,
    expectedGeneration: Int? = nil
  )
    async
  {
    await synchronizeSession()
    guard expectedGeneration == nil || expectedGeneration == epoch else { return }
    guard !expired, !(rooms[conversationID]?.uploading ?? false),
      draft(conversationID: conversationID).files.count < 5
    else { return }
    let stamp = epoch
    rooms[conversationID, default: SupportRoom()].uploading = true
    do {
      let file = try await client.attach(
        data: data, filename: filename, contentType: contentType, expectedGeneration: stamp)
      guard await valid(stamp) else { return }
      rooms[conversationID]?.draft.files.append(file)
      rooms[conversationID]?.error = nil
    } catch {
      if await valid(stamp) { rooms[conversationID]?.error = classify(error) }
    }
    if await valid(stamp) { rooms[conversationID]?.uploading = false }
  }
  func sendVoice(conversationID id: String?, data: Data, filename: String, expectedGeneration stamp: Int)
    async -> (uploaded: Bool, destination: String?)
  {
    await synchronizeSession()
    let key = id ?? "new"
    guard stamp == epoch, !expired, id == nil || rooms[key]?.available == true else { return (false, nil) }
    do {
      let file = try await client.attach(
        data: data, filename: filename, contentType: "audio/mp4", voice: true, expectedGeneration: stamp)
      guard await valid(stamp) else { return (false, nil) }
      rooms[key, default: SupportRoom()].draft.files.append(file)
    } catch {
      return (false, nil)
    }
    return (true, await send(conversationID: id, expectedGeneration: stamp))
  }
  public func removeAttachment(conversationID: String, id: String) {
    rooms[conversationID]?.draft.files.removeAll { $0.id == id }
  }
}
