import LocalAuthentication
import SQLite3
import Security
import SwiftUI

var isRussian: Bool {
  let language = UserDefaults.standard.string(forKey: "lang") ?? ""
  return language.isEmpty
    ? (Locale.preferredLanguages.first?.hasPrefix("ru") == true) : language == "ru"
}

func tr(_ key: String) -> String {
  let language = UserDefaults.standard.string(forKey: "lang") ?? ""
  let code =
    language.isEmpty
    ? (Locale.preferredLanguages.first?.hasPrefix("ru") == true ? "ru" : "en") : language
  let bundle =
    Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
  return bundle.localizedString(forKey: key, value: key, table: nil)
}

enum Brand: String, Codable, CaseIterable, Identifiable {
  case codex = "ChatGPT · Codex"
  case agy = "Antigravity"
  case apple = "Apple Intelligence"
  case open = "OpenAI"
  case google = "Gemini"
  case claude = "Claude"
  case router = "OpenRouter"
  case deep = "DeepSeek"
  case mistral = "Mistral"
  case x = "Grok"
  case ollama = "Ollama"
  case lm = "LM Studio"
  case custom = "Custom"
  var id: String { rawValue }
  var agent: Bool { self == .codex || self == .agy }
  var local: Bool { [.apple, .ollama, .lm].contains(self) }
  var paid: Bool { !local && !agent }
  var symbol: String {
    agent ? (self == .codex ? "person.crop.circle" : "terminal") : local ? "desktopcomputer" : "key"
  }
  var url: String {
    switch self {
    case .open: return "https://api.openai.com/v1"
    case .google: return "https://generativelanguage.googleapis.com/v1beta/openai"
    case .claude: return "https://api.anthropic.com/v1"
    case .router: return "https://openrouter.ai/api/v1"
    case .deep: return "https://api.deepseek.com"
    case .mistral: return "https://api.mistral.ai/v1"
    case .x: return "https://api.x.ai/v1"
    case .ollama: return "http://127.0.0.1:11434/v1"
    case .lm: return "http://127.0.0.1:1234/v1"
    default: return ""
    }
  }
}
struct Connection: Codable, Identifiable, Equatable {
  var id = UUID()
  var brand: Brand
  var name: String
  var url: String, models: [String] = [], info = "", efforts: [String: [String]] = [:]
  var labels: [String: String]? = nil
  var variants: [String: [String: String]]? = nil
  var quotas: [Quota]?
  var measured: Date?
  var agentUsage: String?
  var options: [Choice] { models.map { Choice(account: self, model: $0) } }
}
struct Choice: Identifiable, Equatable {
  let account: Connection, model: String
  var id: String { account.id.uuidString + "/" + model }
  var levels: [String] { account.efforts[model] ?? [] }
  func effectiveEffort(_ requested: String) -> String {
    guard !levels.isEmpty else { return "" }
    if !requested.isEmpty && levels.contains(requested) { return requested }
    if account.brand == .agy {
      return levels.contains("medium") ? "medium" : (levels.first ?? "")
    }
    return ""
  }
  func resolvedModel(effort requested: String) -> String {
    guard account.brand == .agy else { return model }
    if let map = account.variants?[model], !map.isEmpty {
      let eff = effectiveEffort(requested)
      if let exact = map[eff] { return exact }
      for fallback in ["medium", "high", "low", "xhigh", ""] {
        if let exact = map[fallback] { return exact }
      }
      return map.values.first ?? model
    }
    let eff = effectiveEffort(requested)
    return eff.isEmpty ? model : "\(model)-\(eff)"
  }
}
struct Attachment: Codable, Identifiable {
  var id = UUID()
  var name: String
  var body: String, image = false
}
struct Message: Codable, Identifiable {
  var id = UUID()
  var user: Bool
  var text: String, files: [Attachment] = []
  var brand: Brand? = nil, model = "", source: UUID? = nil
  var createdAt: Date? = Date()
  var incomplete: Bool?
}
struct Project: Codable, Identifiable {
  var id = UUID()
  var name: String, instructions = "", model = "", files: [Attachment] = []
  var memoryEnabled: Bool?
  var sharedContext: Bool? = true
  var sharedSkills: Set<UUID>?
}
struct Chat: Codable, Identifiable {
  var id = UUID(), title = "", date = Date(), project: UUID? = nil, pinned = false,
    temporary = false, messages: [Message] = [], choice = "", summary = "", draft = "",
    files: [Attachment] = []
  var mediaMode: String?
  var reasoning: String?
  var digest: ConversationDigest?
  var handoffSource: UUID?
  var activeSkillIDs: Set<UUID>?
  var agentMode: String?
  var label: String { title.isEmpty ? tr("New chat") : title }
}
struct Quota: Codable, Equatable, Identifiable {
  let id: String
  let used: Int
  let minutes: Int?
  let reset: Date?
  init?(_ slot: String, _ window: [String: Any]) {
    guard let amount = window["usedPercent"] as? Int, (0...100).contains(amount) else { return nil }
    id = slot
    used = amount
    minutes = window["windowDurationMins"] as? Int
    reset = (window["resetsAt"] as? Double).map { Date(timeIntervalSince1970: $0) }
  }
}
struct DayUsage: Codable {
  var messages = 0
  var tokens: Int?
}
struct MemoryRecord: Codable, Identifiable {
  var id = UUID()
  var text = ""
  var projectID: UUID?
  var sourceChatID: UUID?
  var pinned = false
  var shareWithModels = false
  var updatedAt = Date()

  static func normalized(_ text: String) -> String {
    text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
  }

  static func terms(_ text: String) -> Set<String> {
    Set(
      text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        .filter { $0.count >= 3 }.map(String.init))
  }

  func relevance(to terms: Set<String>) -> Int {
    Self.terms(text).intersection(terms).count
  }
}
struct Archive: Codable {
  var memories: [MemoryRecord]?
  var explicitMemoryCapture: Bool?
  var skills: [BimpySkill]?

  var hidden: Set<String>?
  var activity: [Date: DayUsage]?
  var all: [Choice] { accounts.flatMap(\.options) }
  var visible: [Choice] { all.filter { hidden?.contains($0.id) != true } }
  mutating func record(_ day: Date, tokens: Int?) {
    var days = activity ?? [:]
    let key = Calendar.current.startOfDay(for: day)
    var row = days[key] ?? DayUsage()
    row.messages += 1
    if let tokens, tokens >= 0 { row.tokens = (row.tokens ?? 0) + tokens }
    days[key] = row
    activity = days
  }

  var chats: [Chat] = [], projects: [Project] = [], accounts: [Connection] = [],
    stars: [String] = [], recent: [String] = []
}
enum Issue: Error { case message(String) }
final class Database {
  private var db: OpaquePointer?
  init(_ path: String) throws {
    guard sqlite3_open(path, &db) == SQLITE_OK,
      sqlite3_exec(
        db, "CREATE TABLE IF NOT EXISTS workspace(id INTEGER PRIMARY KEY, content BLOB NOT NULL)",
        nil, nil, nil) == SQLITE_OK
    else { throw Issue.message("Cannot open history") }
  }
  deinit { sqlite3_close(db) }
  func load() throws -> Archive {
    var s: OpaquePointer?
    defer { sqlite3_finalize(s) }
    guard
      sqlite3_prepare_v2(db, "SELECT content FROM workspace WHERE id=1", -1, &s, nil) == SQLITE_OK
    else { throw Issue.message("Cannot open history") }
    let code = sqlite3_step(s)
    if code == SQLITE_DONE { return Archive() }
    guard code == SQLITE_ROW, let bytes = sqlite3_column_blob(s, 0) else {
      throw Issue.message("Cannot open history")
    }
    return try JSONDecoder().decode(
      Archive.self, from: Data(bytes: bytes, count: Int(sqlite3_column_bytes(s, 0))))
  }
  func save(_ value: Archive) throws {
    var value = value
    value.chats.removeAll { $0.temporary }
    let data = try JSONEncoder().encode(value)
    var s: OpaquePointer?
    defer { sqlite3_finalize(s) }
    guard
      sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO workspace VALUES(1,?)", -1, &s, nil)
        == SQLITE_OK
    else { throw Issue.message("Cannot save history") }
    try data.withUnsafeBytes { bytes in
      guard
        sqlite3_bind_blob(
          s, 1, bytes.baseAddress, Int32(bytes.count),
          unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK,
        sqlite3_step(s) == SQLITE_DONE
      else { throw Issue.message("Cannot save history") }
    }
  }
}
enum Vault {
  static func query(_ id: UUID) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "studio.orva.Bimpy",
      kSecAttrAccount as String: id.uuidString,
    ]
  }
  static func read(_ id: UUID, allowInteraction: Bool = false) throws -> String {
    var q = query(id)
    // Only an explicit connection refresh may ask for Keychain authorization.
    if !allowInteraction {
      let context = LAContext()
      context.interactionNotAllowed = true
      q[kSecUseAuthenticationContext as String] = context
    }
    var item: CFTypeRef?
    q[kSecReturnData as String] = true
    let code = SecItemCopyMatching(q as CFDictionary, &item)
    if code == errSecInteractionNotAllowed {
      throw Issue.message(isRussian
        ? "Нет доступа к ключу API. В настройках подключения нажмите «Обновить» и разрешите доступ."
        : "API key access is blocked. Click Refresh in connection settings to authorize access.")
    }
    if code == errSecItemNotFound { return "" }
    guard code == errSecSuccess, let d = item as? Data, let key = String(data: d, encoding: .utf8)
    else { throw Issue.message("Keychain unavailable") }
    return key
  }
  static func write(_ key: String, _ id: UUID) throws {
    var q = query(id)
    if key.isEmpty {
      let code = SecItemDelete(q as CFDictionary)
      guard code == errSecSuccess || code == errSecItemNotFound else {
        throw Issue.message("Keychain unavailable")
      }
    } else {
      q[kSecValueData as String] = Data(key.utf8)
      q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else {
        throw Issue.message("Keychain unavailable")
      }
    }
  }
}

struct Streak {
  var longest = 0, current = 0
  init(days: [Date: DayUsage], now: Date = Date(), calendar: Calendar = .current) {
    let sorted = Set(days.keys.map { calendar.startOfDay(for: $0) }).sorted()
    var last: Date?
    var count = 0
    for d in sorted {
      count =
        last.flatMap { calendar.dateComponents([.day], from: $0, to: d).day } == 1 ? count + 1 : 1
      longest = max(longest, count)
      last = d
    }
    if let last,
      let gap = calendar.dateComponents([.day], from: last, to: calendar.startOfDay(for: now)).day,
      (0...1).contains(gap)
    {
      current = count
    }
  }
}
