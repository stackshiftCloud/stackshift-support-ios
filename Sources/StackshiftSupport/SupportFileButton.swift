import SwiftUI

@available(iOS 16.0, macOS 13.0, *)
struct SupportFileButton: View {
  let client: StackshiftSupportClient
  let file: SupportAttachment
  let locale: SupportLocale
  @State private var result: URL?
  @State private var task: Task<Void, Never>?
  @State private var failed = false
  private var icon: SupportIcon { file.declaredContentType.hasPrefix("image/") ? .image : .file }
  var body: some View {
    let copy = SupportCopy(locale: locale)
    VStack(alignment: .leading, spacing: SupportStyle.compact) {
      if let result {
        ShareLink(item: result) {
          HStack(spacing: 8) {
            SupportIconView(icon, size: 16, stroke: 1.8)
            Text(file.filename)
          }
        }
      } else {
        Button {
          task = Task {
            do {
              let stamp = await client.sessionGeneration()
              let data = try await client.downloadAttachment(id: file.id)
              try Task.checkCancellation()
              guard stamp == (await client.sessionGeneration()) else { return }
              let name = URL(fileURLWithPath: file.filename).lastPathComponent
              let url = FileManager.default.temporaryDirectory.appendingPathComponent(
                "\(UUID().uuidString)-\(name)")
              try data.write(to: url, options: .atomic)
              result = url
              failed = false
            } catch { if !Task.isCancelled { failed = true } }
            task = nil
          }
        } label: {
          HStack(spacing: 8) {
            SupportIconView(icon, size: 16, stroke: 1.8)
            Text("\(copy(.download)): \(file.filename)")
          }
        }
        .disabled(file.state != "ready" || task != nil)
      }
      if failed { Text(copy(.fileError)).font(.caption) }
    }.frame(minHeight: SupportStyle.control)
      .onDisappear {
        task?.cancel()
        if let result { try? FileManager.default.removeItem(at: result) }
        result = nil
      }
  }
}
