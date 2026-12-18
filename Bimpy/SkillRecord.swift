import Foundation

/// A manually selected text workflow. These records contain no executable actions.
struct BimpySkillFile: Codable, Identifiable {
  var id = UUID()
  var name: String
  var text: String
}

struct BimpySkill: Codable, Identifiable {
  static let maximumMarkdownBytes = 32_000
  static let maximumFileBytes = 24_000
  static let maximumFiles = 6

  var id = UUID()
  var name = ""
  var markdown = ""
  var projectID: UUID?
  var enabled = true
  var files: [BimpySkillFile] = []

  func isAvailable(in chat: Chat) -> Bool {
    enabled && (projectID == nil || projectID == chat.project)
  }

  static func active(in chat: Chat, from skills: [BimpySkill]) -> [BimpySkill] {
    guard let selection = chat.activeSkillIDs, !selection.isEmpty else { return [] }
    return skills.filter { selection.contains($0.id) && $0.isAvailable(in: chat) }
  }

  var valid: Bool {
    !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && name.count <= 100
      && !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && markdown.utf8.count <= Self.maximumMarkdownBytes
      && files.count <= Self.maximumFiles
      && files.allSatisfy {
        !$0.name.isEmpty && !$0.text.isEmpty && $0.text.utf8.count <= Self.maximumFileBytes
      }
  }
}
