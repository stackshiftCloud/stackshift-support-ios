import Foundation

public struct SupportMessengerConfig: Decodable, Sendable {
  public let primaryColor: String?
  public let theme: String?
  public let logoURL: String?
  public let logoAssetPath: String?
  public let greeting: String?
  public let greetings: [String: String]
  public let locale: String?
  public let quickQuestions: [String: [String]]
  public let launcherLabels: [String: String]
  public init(
    primaryColor: String? = nil, theme: String? = nil, logoURL: String? = nil,
    logoAssetPath: String? = nil, greeting: String? = nil, greetings: [String: String] = [:],
    locale: String? = nil, quickQuestions: [String: [String]] = [:],
    launcherLabels: [String: String] = [:]
  ) {
    self.primaryColor = primaryColor
    self.theme = theme
    self.logoURL = logoURL
    self.logoAssetPath = logoAssetPath
    self.greeting = greeting
    self.greetings = greetings
    self.locale = locale
    self.quickQuestions = quickQuestions
    self.launcherLabels = launcherLabels
  }
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    primaryColor = try? values.decodeIfPresent(String.self, forKey: .primaryColor)
    theme = try? values.decodeIfPresent(String.self, forKey: .theme)
    logoURL = try? values.decodeIfPresent(String.self, forKey: .logoURL)
    logoAssetPath = try? values.decodeIfPresent(String.self, forKey: .logoAssetPath)
    greeting = try? values.decodeIfPresent(String.self, forKey: .greeting)
    greetings = (try? values.decodeIfPresent([String: String].self, forKey: .greetings)) ?? [:]
    locale = try? values.decodeIfPresent(String.self, forKey: .locale)
    quickQuestions =
      (try? values.decodeIfPresent([String: [String]].self, forKey: .quickQuestions)) ?? [:]
    launcherLabels =
      (try? values.decodeIfPresent([String: String].self, forKey: .launcherLabels)) ?? [:]
  }
  enum CodingKeys: String, CodingKey {
    case theme, greeting, greetings, locale
    case primaryColor = "primary_color"
    case logoURL = "logo_url"
    case logoAssetPath = "logo_asset_path"
    case quickQuestions = "quick_questions"
    case launcherLabels = "launcher_labels"
  }
  func quickQuestions(for locale: SupportLocale) -> [String] {
    if let own = quickQuestions[locale.rawValue], !own.isEmpty { return own }
    if let fallback = self.locale, let brand = quickQuestions[fallback] { return brand }
    return []
  }
  func greeting(for locale: SupportLocale) -> String? {
    let value = greetings[locale.rawValue] ?? greeting
    return value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? value : nil
  }
}
public struct SupportBootstrap: Decodable, Sendable {
  public let brandName: String
  public let messenger: SupportMessengerConfig
  public let showAttribution: Bool
  public let calls: SupportCallsConfig
  public init(
    brandName: String, messenger: SupportMessengerConfig, showAttribution: Bool,
    calls: SupportCallsConfig = SupportCallsConfig(enabled: false)
  ) {
    self.brandName = brandName
    self.messenger = messenger
    self.showAttribution = showAttribution
    self.calls = calls
  }
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    brandName = try values.decodeIfPresent(String.self, forKey: .brandName) ?? ""
    messenger =
      (try? values.decodeIfPresent(SupportMessengerConfig.self, forKey: .messenger))
      ?? SupportMessengerConfig()
    showAttribution = try values.decodeIfPresent(Bool.self, forKey: .showAttribution) ?? true
    calls =
      (try? values.decodeIfPresent(SupportCallsConfig.self, forKey: .calls))
      ?? SupportCallsConfig(enabled: false)
  }
  enum CodingKeys: String, CodingKey {
    case messenger, calls
    case brandName = "brand_name"
    case showAttribution = "show_attribution"
  }
}
public struct SupportTeamMember: Decodable, Sendable, Hashable {
  public let displayName: String
  public let avatarURL: String?
  enum CodingKeys: String, CodingKey {
    case displayName = "display_name"
    case avatarURL = "avatar_url"
  }
}
public struct SupportTeamPresence: Decodable, Sendable {
  public let members: [SupportTeamMember]
  public let replyTimeLabel: String?
  public let replyMinutes: Int?
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    members = try values.decodeIfPresent([SupportTeamMember].self, forKey: .members) ?? []
    replyTimeLabel = try values.decodeIfPresent(String.self, forKey: .replyTimeLabel)
    replyMinutes = try? values.decodeIfPresent(Int.self, forKey: .replyMinutes)
  }
  enum CodingKeys: String, CodingKey {
    case members
    case replyTimeLabel = "reply_time_label"
    case replyMinutes = "reply_minutes"
  }
}
public struct SupportAIPresence: Decodable, Sendable {
  public let answersNow: Bool
  enum CodingKeys: String, CodingKey { case answersNow = "answers_now" }
}
public struct SupportAvailability: Decodable, Sendable {
  public let open: Bool
  public let awayMessage: String?
  public let expectedResponse: String?
  public let team: SupportTeamPresence?
  public let ai: SupportAIPresence?
  enum CodingKeys: String, CodingKey {
    case open, team, ai
    case awayMessage = "away_message"
    case expectedResponse = "expected_response"
  }
}
public struct SupportAICheck: Decodable, Sendable, Hashable {
  public let label: String
  public let detail: String
}
public struct SupportHandover: Decodable, Sendable {
  public let handedOverAt: String
  public let checks: [SupportAICheck]
  public let expectedWaitLabel: String?
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    handedOverAt = try values.decode(String.self, forKey: .handedOverAt)
    checks = try values.decodeIfPresent([SupportAICheck].self, forKey: .checks) ?? []
    expectedWaitLabel = try values.decodeIfPresent(String.self, forKey: .expectedWaitLabel)
  }
  enum CodingKeys: String, CodingKey {
    case checks
    case handedOverAt = "handed_over_at"
    case expectedWaitLabel = "expected_wait_label"
  }
}
public struct SupportKnowledgeResult: Decodable, Identifiable, Sendable, Hashable {
  public let articleID: String
  public let locale: String
  public let slug: String
  public let title: String
  public let summary: String
  public var id: String { "\(locale)/\(slug)" }
  enum CodingKeys: String, CodingKey {
    case locale, slug, title, summary
    case articleID = "article_id"
  }
}
public struct SupportKnowledgeArticle: Decodable, Sendable {
  public let title: String
  public let summary: String
  public let canonicalURL: String?
  public let renderedHTML: String?
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    title = try values.decode(String.self, forKey: .title)
    summary = try values.decodeIfPresent(String.self, forKey: .summary) ?? ""
    canonicalURL = try values.decodeIfPresent(String.self, forKey: .canonicalURL)
    renderedHTML =
      (try? values.nestedContainer(keyedBy: ContentKeys.self, forKey: .content))
      .flatMap { try? $0.decodeIfPresent(String.self, forKey: .renderedHTML) }
  }
  enum CodingKeys: String, CodingKey {
    case title, summary, content
    case canonicalURL = "canonical_url"
  }
  enum ContentKeys: String, CodingKey { case renderedHTML = "rendered_html" }
  public var paragraphs: [String] {
    guard let html = renderedHTML else { return summary.isEmpty ? [] : [summary] }
    var text = html
    for tag in ["</p>", "<br>", "<br/>", "<br />", "</li>", "</h1>", "</h2>", "</h3>", "</h4>", "</pre>"] {
      text = text.replacingOccurrences(of: tag, with: "\n", options: .caseInsensitive)
    }
    text = text.replacingOccurrences(of: "<li[^>]*>", with: "• ", options: .regularExpression)
    text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    for (entity, value) in [
      ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"),
      ("&rsquo;", "’"), ("&amp;", "&"),
    ] {
      text = text.replacingOccurrences(of: entity, with: value)
    }
    return text.components(separatedBy: "\n")
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
  }
}

extension StackshiftSupportClient {
  public func bootstrap() async throws -> SupportBootstrap {
    try await request(
      "POST", "/bootstrap", body: ["publishable_key": publishableKey], authenticated: false)
  }
  public func availability(locale: SupportLocale) async throws -> SupportAvailability {
    try await request("GET", "/availability?locale=\(locale.rawValue)")
  }
  public func searchKnowledge(query: String, locale: SupportLocale, limit: Int = 10) async throws
    -> [SupportKnowledgeResult]
  {
    let result: SupportItems<SupportKnowledgeResult> = try await request(
      "GET",
      "/knowledge/search?locale=\(locale.rawValue)&q=\(escape(query))&limit=\(min(25, max(1, limit)))"
    )
    return result.items
  }
  public func knowledgeArticle(locale: String, slug: String) async throws -> SupportKnowledgeArticle {
    try await request("GET", "/knowledge/articles/\(segment(locale))/\(segment(slug))")
  }
  private func segment(_ value: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-_.")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
  }
  func asset(_ reference: String) async throws -> Data {
    let prefix = "/support/native/v1"
    if reference.hasPrefix(prefix + "/") {
      return try await response("GET", String(reference.dropFirst(prefix.count)))
    }
    guard let url = URL(string: reference), url.scheme == "https" else {
      throw SupportError.invalidResponse
    }
    let (data, http) = try await execute(URLRequest(url: url, timeoutInterval: 30), generation: generation)
    guard (200..<300).contains(http.statusCode) else {
      throw SupportError.http(http.statusCode, "asset_failed")
    }
    return data
  }
}
