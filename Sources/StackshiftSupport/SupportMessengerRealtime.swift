import Foundation

extension SupportMessengerStore {
  public func poll(conversationID: String? = nil) async {
    let token = UUID()
    liveTargets[token] = SupportLiveTarget(conversationID: conversationID)
    if realtimeTask == nil {
      realtimeTask = Task { [weak self] in await self?.runRealtime() }
    }
    await refreshTarget(conversationID)
    while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
    liveTargets.removeValue(forKey: token)
    guard liveTargets.isEmpty else { return }
    realtimeTask?.cancel()
    realtimeTask = nil
    connected = false
  }
  func refreshTarget(_ id: String?) async {
    if let id {
      await refresh(conversationID: id)
      await readVisible(id)
    } else {
      await refreshConversations()
    }
  }
  func runRealtime() async {
    var attempt = 0
    var fallback: Task<Void, Never>?
    defer { fallback?.cancel() }
    while !Task.isCancelled {
      guard await awaitSession() else { return }
      let end = await stream {
        fallback?.cancel()
        fallback = nil
        attempt = 0
      }
      connected = false
      guard !Task.isCancelled else { return }
      switch end {
      case .reconnect: continue
      case .resync:
        await resync()
        continue
      case .unauthorized(let access):
        guard await client.recoverStream(access) else {
          fallback?.cancel()
          fallback = nil
          continue
        }
      case .failed: break
      }
      if fallback == nil { fallback = Task { [weak self] in await self?.fallbackPoll() } }
      attempt += 1
      try? await Task.sleep(for: realtime.backoff(attempt))
    }
  }
  private func awaitSession() async -> Bool {
    if await client.currentSession() != nil { return true }
    for await _ in await client.sessionChanges() {
      if await client.currentSession() != nil { return true }
    }
    return false
  }
  private func stream(onOpen: () -> Void) async -> SupportStreamEnd {
    guard let start = await client.eventRequest() else { return .failed }
    do {
      let connection = try await realtime.connector(start.request)
      if [401, 403].contains(connection.status) { return .unauthorized(start.access) }
      guard (200..<300).contains(connection.status) else { return .failed }
      onOpen()
      connected = true
      Task { [weak self] in await self?.calls.refreshActive() }
      var parser = SupportEventParser()
      for try await chunk in connection.chunks {
        for frame in parser.feed(chunk) {
          guard await client.sessionGeneration() == start.generation else { return .reconnect }
          let action = SupportRealtimeAction(frame)
          await client.advanceCursor(frame.id, action: action, generation: start.generation)
          switch action {
          case .reconnect: return .reconnect
          case .resync: return .resync
          case .revoked: return .unauthorized(start.access)
          default: await apply(action)
          }
        }
      }
    } catch {}
    return .failed
  }
  private func fallbackPoll() async {
    while !Task.isCancelled {
      do { try await Task.sleep(for: realtime.fallbackInterval) } catch { return }
      for target in Set(liveTargets.values) { await refreshTarget(target.conversationID) }
    }
  }
  var listShown: Bool {
    liveTargets.values.contains { $0.conversationID == nil } || !conversations.isEmpty
  }
  func apply(_ action: SupportRealtimeAction) async {
    switch action {
    case .messages(let id, let redacted):
      if rooms[id]?.available == true {
        if redacted { await refreshLatest(id) } else { await refreshNewer(id) }
        await readVisible(id)
      }
      if listShown { await refreshConversations() }
    case .conversation(let id):
      if rooms[id]?.available == true { await refreshDetail(id) }
      if listShown { await refreshConversations() }
    case .caseUpdated(let id):
      if rooms[id]?.available == true { await refreshCase(id) }
    case .tickets: ticketRevision += 1
    case .call(let event, let payload): calls.receive(event, payload)
    case .cursor, .reconnect, .resync, .revoked: break
    }
  }
  func resync() async {
    if listShown { await refreshConversations() }
    for id in rooms.keys.sorted() where rooms[id]?.available == true {
      await refreshLatest(id)
      await refreshCase(id)
    }
    ticketRevision += 1
    await calls.refreshActive()
  }
}
