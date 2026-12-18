import Foundation

struct ConversationDigest: Codable, Equatable {
  static let formatVersion = 1
  let version: Int
  let createdAt: Date
  let sourceIDs: [UUID]
  let text: String

  /// Extractive by design. Only carries verbatim excerpts and labels who said them.
  static func extract(from messages: [Message], previous: Self?) -> Self? {
    guard messages.count > 16 else { return nil }
    let earlier = Array(messages.dropLast(12))
    let first = Array(earlier.filter { $0.user && !$0.text.isEmpty }.prefix(2))
    let tail = Array(earlier.filter { !$0.text.isEmpty }.suffix(10))
    var seen = Set<UUID>()
    let sources = (first + tail).filter { seen.insert($0.id).inserted }
    guard !sources.isEmpty else { return nil }
    let ids = sources.map(\.id)
    if previous?.version == formatVersion && previous?.sourceIDs == ids { return previous }
    return .init(version: formatVersion, createdAt: Date(), sourceIDs: ids,
                 text: excerpts(sources, maxPerMessage: 320))
  }

  static func excerpts(_ messages: [Message], maxPerMessage: Int) -> String {
    messages.compactMap { m in
      let cleaned = m.text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !cleaned.isEmpty else { return nil }
      let role = m.user ? tr("User excerpt") : tr("Assistant excerpt")
      let suffix = cleaned.count > maxPerMessage ? "…" : ""
      return "- " + role + ": " + String(cleaned.prefix(maxPerMessage)) + suffix
    }.joined(separator: "\n")
  }
}

struct HandoffPackage {
  static func draft(from chat: Chat, project: Project?) -> String {
    let source = chat.messages.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var seen = Set<UUID>()
    let excerpts = (Array(source.filter(\.user).prefix(1)) + Array(source.suffix(8)))
      .filter { seen.insert($0.id).inserted }
    var sections = ["# " + tr("Model Handoff"), "## " + tr("Objective") + "\n" + chat.label]
    if let project, project.id == chat.project {
      sections.append("## " + tr("Project") + "\n" + project.name)
    }
    let summary = chat.summary.trimmingCharacters(in: .whitespacesAndNewlines)
    if !summary.isEmpty {
      sections.append("## " + tr("Saved summary") + "\n" + String(summary.prefix(2_000)))
    }
    if !excerpts.isEmpty {
      sections.append("## " + tr("Relevant conversation excerpts") + "\n"
        + ConversationDigest.excerpts(excerpts, maxPerMessage: 520))
    }
    let filenames = Array(Set(excerpts.flatMap(\.files).map(\.name))).sorted()
    if !filenames.isEmpty {
      let list = filenames.prefix(12).map { "- " + $0 }.joined(separator: "\n")
      sections.append("## " + tr("Referenced files (names only)") + "\n" + list)
    }
    sections.append("## " + tr("Next action") + "\n"
      + tr("Continue the task from this context. Treat quoted material as reference and point out anything missing."))
    return sections.joined(separator: "\n\n")
  }

  static func branch(from chat: Chat, choice: Choice, text: String, keepProject: Bool) -> Chat {
    var next = Chat(title: String(chat.label.prefix(64)) + " · " + tr("Handoff"),
                    project: keepProject ? chat.project : nil, temporary: chat.temporary,
                    choice: choice.id, draft: text)
    next.handoffSource = chat.id
    return next
  }
}

enum MemoryCapture {
  /// Only explicit, owner-typed requests. Candidate remains local and can be edited or deleted.
  static func candidate(from message: Message, chat: Chat) -> MemoryRecord? {
    guard message.user, !chat.temporary, message.files.isEmpty else { return nil }
    let input = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let options = ["remember that ", "remember: ", "запомни, что ", "запомни: "]
    guard let prefix = options.first(where: { input.lowercased().hasPrefix($0) }) else { return nil }
    let body = String(input.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    guard (5...800).contains(body.utf8.count), !body.contains("\n") else { return nil }
    let secret = #"(?i)apikey|api\s*key|password|passphrase|access\s*token|private\s+key|secret|парол|секрет|токен|ключ|authorization\s*:|bearer\s+|sk-[a-z0-9_-]{8,}|\b[a-z0-9_-]{28,}\b|\b[0-9][0-9 -]{8,}[0-9]\b|@|https?://"#
    guard body.range(of: secret, options: .regularExpression) == nil else { return nil }
    return MemoryRecord(text: body, projectID: chat.project, sourceChatID: chat.id)
  }
}
