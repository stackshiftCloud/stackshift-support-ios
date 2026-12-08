import SwiftUI
import UniformTypeIdentifiers

@available(iOS 16.0, macOS 13.0, *)
struct SupportComposer: View {
  @ObservedObject var store: SupportMessengerStore
  let conversationID: String?
  let locale: SupportLocale
  var created: (String) -> Void = { _ in }
  @State private var importing = false
  @State private var importEpoch = -1
  @State private var active = false
  @StateObject private var voice = SupportVoiceRecorder()
  @Environment(\.supportPalette) private var palette
  var key: String { conversationID ?? "new" }
  var body: some View {
    let copy = SupportCopy(locale: locale)
    let draft = store.draft(conversationID: key)
    let failure = store.rooms[key]?.error
    VStack(alignment: .leading, spacing: 6) {
      if let failure, failure != .offline {
        Text(copy.failure(failure)).font(SupportFont.label).foregroundStyle(palette.danger)
          .padding(.horizontal, 6)
      }
      ForEach(draft.files) { file in
        HStack(spacing: SupportStyle.compact) {
          SupportIconView(file.declaredContentType.hasPrefix("image/") ? .image : .file, size: 16, stroke: 1.8)
            .foregroundStyle(palette.muted)
          Text(file.filename).font(SupportFont.label).foregroundStyle(palette.fg).lineLimit(1)
            .truncationMode(.middle)
          Spacer(minLength: 0)
          Button {
            store.removeAttachment(conversationID: key, id: file.id)
          } label: {
            SupportIconView(.close, size: 16, stroke: 1.8).foregroundStyle(palette.muted)
              .frame(width: SupportStyle.control, height: SupportStyle.control)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(copy(.remove))
          .disabled(draft.sending)
        }
        .padding(.leading, 12)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: SupportStyle.radius, style: .continuous))
        .overlay(
          RoundedRectangle(cornerRadius: SupportStyle.radius, style: .continuous).strokeBorder(palette.line))
      }
      if !draft.files.isEmpty || store.rooms[key]?.uploading == true {
        Text(copy(.fileLimit)).font(SupportFont.meta).foregroundStyle(palette.muted)
          .padding(.horizontal, 6)
      }
      if store.rooms[key]?.uploading == true {
        ProgressView(copy(.checking)).font(SupportFont.meta).padding(.horizontal, 6)
      }
      SupportVoicePanel(voice: voice, locale: locale)
      HStack(alignment: .bottom, spacing: 4) {
        attachButton(copy, draft)
        TextField(
          copy(.message),
          text: Binding(
            get: { store.draft(conversationID: key).body },
            set: { store.edit(conversationID: key, body: $0) }),
          prompt: Text(copy(.message)).foregroundColor(palette.muted), axis: .vertical
        )
        .lineLimit(1...6)
        .textFieldStyle(.plain)
        .font(SupportFont.body)
        .foregroundStyle(palette.fg)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(minHeight: 40)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: SupportStyle.field, style: .continuous))
        .overlay(
          RoundedRectangle(cornerRadius: SupportStyle.field, style: .continuous).strokeBorder(palette.line))
        .disabled(store.expired)
        if draft.intent == nil && !draft.sending && draft.files.isEmpty
          && draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
          micButton(copy)
        } else {
          sendButton(copy, draft)
        }
      }
    }
    .padding(.horizontal, 10)
    .padding(.top, 5)
    .padding(.bottom, 8)
    .disabled(conversationID != nil && store.rooms[key]?.available != true)
    .onAppear { active = true }
    .onDisappear {
      active = false
      voice.cancel()
    }
    .fileImporter(
      isPresented: $importing,
      allowedContentTypes: SupportAttachmentPolicy.contentTypes.compactMap { UTType(mimeType: $0) }
        + [UTType(importedAs: "org.webmproject.webm")]
    ) { result in
      Task {
        guard active, importEpoch == store.epoch else { return }
        do {
          let url = try result.get()
          let scoped = url.startAccessingSecurityScopedResource()
          defer { if scoped { url.stopAccessingSecurityScopedResource() } }
          let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
          guard size > 0, size <= SupportAttachmentPolicy.maximumBytes else {
            throw SupportError.attachmentNotReady
          }
          let data = try Data(contentsOf: url)
          let type =
            url.pathExtension.lowercased() == "webm"
            ? "video/webm"
            : UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
              ?? "application/octet-stream"
          await store.attach(
            conversationID: key, data: data, filename: url.lastPathComponent, contentType: type,
            expectedGeneration: importEpoch)
        } catch { store.rooms[key, default: SupportRoom()].error = .attachment }
      }
    }
  }
  private func attachButton(_ copy: SupportCopy, _ draft: SupportDraft) -> some View {
    Button {
      importEpoch = store.epoch
      importing = true
    } label: {
      SupportIconView(.attach, size: 21, stroke: 1.8)
        .foregroundStyle(palette.muted)
        .frame(width: 40, height: SupportStyle.control)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(copy(.attach))
    .disabled(
      store.expired || draft.sending || draft.files.count >= 5
        || store.rooms[key]?.uploading == true)
  }
  private func micButton(_ copy: SupportCopy) -> some View {
    Button {
      voice.start { url in
        guard let data = try? Data(contentsOf: url) else { return false }
        let result = await store.sendVoice(
          conversationID: conversationID, data: data, filename: url.lastPathComponent,
          expectedGeneration: store.epoch)
        if let id = result.destination, conversationID == nil, active { created(id) }
        return result.uploaded
      }
    } label: {
      SupportIconView(.mic, size: 21, stroke: 1.8)
        .foregroundStyle(palette.muted)
        .frame(width: 40, height: SupportStyle.control)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(copy(.recordVoice))
    .disabled(store.expired || voice.phase != .idle || store.rooms[key]?.uploading == true)
  }
  private func sendButton(_ copy: SupportCopy, _ draft: SupportDraft) -> some View {
    let disabled =
      store.expired || draft.sending || store.rooms[key]?.uploading == true
      || (draft.intent == nil
        && draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && draft.files.isEmpty)
    return Button {
      let stamp = store.epoch
      Task {
        guard active, stamp == store.epoch else { return }
        if let id = await store.send(conversationID: conversationID, expectedGeneration: stamp),
          conversationID == nil, active
        {
          created(id)
        }
      }
    } label: {
      ZStack {
        Circle().fill(disabled ? palette.raised : palette.accent)
        if draft.sending {
          ProgressView().controlSize(.small).tint(palette.onAccent)
        } else {
          SupportIconView(draft.intent != nil ? .refresh : .send, size: 18, stroke: 2.2)
            .foregroundStyle(disabled ? palette.muted : palette.onAccent)
        }
      }
      .frame(width: SupportStyle.send, height: SupportStyle.send)
      .frame(width: SupportStyle.control, height: SupportStyle.control)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .frame(width: SupportStyle.send, height: SupportStyle.control)
    .accessibilityLabel(
      draft.sending ? copy(.sending) : draft.intent != nil ? copy(.retryOriginal) : copy(.send))
    .disabled(disabled)
  }
}
