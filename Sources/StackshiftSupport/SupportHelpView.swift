import SwiftUI

@available(iOS 16.0, macOS 13.0, *)
struct SupportHelpView: View {
  @ObservedObject var store: SupportMessengerStore
  @Environment(\.supportPalette) private var palette
  let locale: SupportLocale
  let close: (() -> Void)?
  let push: (SupportRoute) -> Void
  @State private var query = ""
  @State private var results: [SupportKnowledgeResult] = []
  @State private var searching = false
  @State private var failed = false
  var body: some View {
    let copy = SupportCopy(locale: locale)
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    List {
      if trimmed.isEmpty {
        Text(copy(.helpPrompt)).font(SupportFont.body).foregroundStyle(palette.muted)
          .listRowBackground(palette.bg).listRowSeparator(.hidden)
      } else if searching && results.isEmpty {
        ProgressView(copy(.loading)).frame(maxWidth: .infinity)
          .listRowBackground(palette.bg).listRowSeparator(.hidden)
      } else if failed {
        Text(copy(.loadErrorDetail)).font(SupportFont.body).foregroundStyle(palette.muted)
          .listRowBackground(palette.bg).listRowSeparator(.hidden)
      } else if results.isEmpty {
        Text(copy(.noResults)).font(SupportFont.body).foregroundStyle(palette.muted)
          .listRowBackground(palette.bg).listRowSeparator(.hidden)
      }
      ForEach(results) { result in
        Button {
          push(.article(result))
        } label: {
          HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
              Text(result.title).font(SupportFont.body.weight(.semibold)).foregroundStyle(palette.fg)
              if !result.summary.isEmpty {
                Text(result.summary).font(SupportFont.label).foregroundStyle(palette.muted).lineLimit(2)
              }
            }
            Spacer(minLength: 0)
            SupportIconView(.chevronRight, size: 16, stroke: 1.8).foregroundStyle(palette.muted)
          }
          .frame(minHeight: SupportStyle.control)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(palette.bg)
        .listRowSeparatorTint(palette.line)
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background(palette.bg.ignoresSafeArea())
    .navigationTitle(copy(.help))
    .supportLargeTitle(palette)
    .searchable(text: $query, prompt: copy(.searchHelp))
    .toolbar {
      if let close {
        SupportPlainItem(placement: .cancellationAction) {
          Button(action: close) {
            Text(copy(.close)).font(.system(size: 17)).foregroundStyle(palette.accentText)
              .lineLimit(1)
              .fixedSize()
              .frame(minHeight: 44)
          }
          .buttonStyle(.plain)
        }
      }
    }
    .task(id: trimmed) {
      guard !trimmed.isEmpty, !store.expired else {
        results = []
        return
      }
      try? await Task.sleep(for: .milliseconds(300))
      guard !Task.isCancelled else { return }
      searching = true
      defer { searching = false }
      do {
        let found = try await store.client.searchKnowledge(query: trimmed, locale: locale)
        guard !Task.isCancelled else { return }
        results = found
        failed = false
      } catch {
        guard !Task.isCancelled else { return }
        results = []
        failed = true
      }
    }
  }
}

@available(iOS 16.0, macOS 13.0, *)
struct SupportArticleView: View {
  @ObservedObject var store: SupportMessengerStore
  @Environment(\.supportPalette) private var palette
  let result: SupportKnowledgeResult
  let locale: SupportLocale
  @State private var article: SupportKnowledgeArticle?
  @State private var failed = false
  var body: some View {
    let copy = SupportCopy(locale: locale)
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Text(article?.title ?? result.title).font(SupportFont.greeting).foregroundStyle(palette.fg)
        if let article {
          ForEach(Array(article.paragraphs.enumerated()), id: \.offset) { _, paragraph in
            Text(paragraph).font(SupportFont.body).foregroundStyle(palette.fg2).textSelection(.enabled)
          }
          if let link = article.canonicalURL.flatMap(URL.init(string:)), link.scheme == "https" {
            Link(copy(.openArticle), destination: link)
              .font(SupportFont.body.weight(.medium))
              .foregroundStyle(palette.accentText)
              .frame(minHeight: SupportStyle.control)
          }
        } else if failed {
          Text(copy(.articleError)).font(SupportFont.body).foregroundStyle(palette.muted)
          SupportOutlineButton(title: copy(.retry)) { Task { await load() } }.fixedSize()
        } else {
          ProgressView(copy(.loading))
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(16)
    }
    .background(palette.bg.ignoresSafeArea())
    .navigationTitle(result.title)
    .supportInlineTitle(palette)
    .task { await load() }
  }
  private func load() async {
    failed = false
    do {
      article = try await store.client.knowledgeArticle(locale: result.locale, slug: result.slug)
    } catch {
      if !Task.isCancelled { failed = true }
    }
  }
}
