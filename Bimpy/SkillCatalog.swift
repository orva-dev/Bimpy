import Foundation

/// A discovered local instruction file. Discovery has no effect on a conversation.
struct SkillCandidate: Identifiable {
  let url: URL
  let source: String
  let name: String
  let description: String
  let markdown: String
  var id: String { url.path }
}

enum SkillTextImport {
  static func read(_ url: URL, maxBytes: Int, extensions: Set<String>) throws -> String {
    guard extensions.contains(url.pathExtension.lowercased()) else {
      throw CocoaError(.fileReadUnsupportedScheme)
    }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
    guard values.isRegularFile == true, values.isSymbolicLink != true else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    guard let bytes = try handle.read(upToCount: maxBytes + 1), !bytes.isEmpty,
      bytes.count <= maxBytes, let text = String(data: bytes, encoding: .utf8),
      !text.unicodeScalars.contains(where: { $0.value == 0 }),
      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { throw CocoaError(.fileReadCorruptFile) }
    return text
  }
}

struct SkillMetadata {
  let name: String
  let description: String

  /// Understand ordinary Agent Skills frontmatter without executing anything or depending on YAML.
  /// Preserve the underlying Markdown verbatim for context, including metadata the reader does not interpret.
  init(markdown: String, fallback: String) {
    let lines = markdown.components(separatedBy: .newlines)
    var parsedName = ""
    var parsedDescription = ""
    var contentStart = 0

    func unquote(_ raw: String) -> String {
      let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if value.count >= 2, let first = value.first, first == value.last,
        first == "'" || first == "\""
      {
        return String(value.dropFirst().dropLast())
      }
      return value
    }

    if lines.first?.trimmingCharacters(in: .whitespacesAndNewlines) == "---",
      let end = lines.dropFirst().firstIndex(where: {
        $0.trimmingCharacters(in: .whitespaces) == "---"
      })
    {
      contentStart = end + 1
      var index = 1
      while index < end {
        let line = lines[index]
        if line.hasPrefix("name:") { parsedName = unquote(String(line.dropFirst(5))) }
        if line.hasPrefix("description:") {
          let raw = unquote(String(line.dropFirst(12)))
          if raw.hasPrefix(">") || raw.hasPrefix("|") {
            var block: [String] = []
            while index + 1 < end, let first = lines[index + 1].first, first.isWhitespace {
              index += 1
              block.append(lines[index].trimmingCharacters(in: .whitespaces))
            }
            parsedDescription = block.joined(separator: " ")
          } else {
            parsedDescription = raw
          }
        }
        index += 1
      }
    }
    let heading = lines.dropFirst(contentStart).first(where: { $0.hasPrefix("# ") }).map {
      String($0.dropFirst(2)).trimmingCharacters(in: .whitespaces)
    }
    let preferredName = !parsedName.isEmpty ? parsedName : (heading ?? fallback)
    name = String((preferredName.isEmpty ? fallback : preferredName).prefix(100))
    if parsedDescription.isEmpty {
      parsedDescription =
        lines.dropFirst(contentStart).first(where: { line in
          let value = line.trimmingCharacters(in: .whitespaces)
          return !value.isEmpty && !value.hasPrefix("#") && !value.hasPrefix("```")
            && !value.hasPrefix("---")
        })?.trimmingCharacters(in: .whitespaces) ?? ""
    }
    description = parsedDescription
  }
}

enum LocalSkillCatalog {
  // Only inspect standard, user-owned skill directories in the skill library.
  static func roots(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [(URL, String)]
  {
    [
      (home.appendingPathComponent(".agents/skills"), "Agents"),
      (home.appendingPathComponent(".codex/skills"), "Codex"),
      (home.appendingPathComponent(".claude/skills"), "Claude"),
      (home.appendingPathComponent(".config/opencode/skills"), "OpenCode"),
      (home.appendingPathComponent(".gemini/antigravity/skills"), "Antigravity"),
      (home.appendingPathComponent(".gemini/antigravity-cli/skills"), "Antigravity CLI"),
    ]
  }

  static func candidate(at selected: URL, source: String, maxBytes: Int) throws -> SkillCandidate {
    let scoped = selected.startAccessingSecurityScopedResource()
    defer { if scoped { selected.stopAccessingSecurityScopedResource() } }
    let values = try selected.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
    guard values.isSymbolicLink != true else { throw CocoaError(.fileReadCorruptFile) }
    let url = values.isDirectory == true ? selected.appendingPathComponent("SKILL.md") : selected
    let text = try SkillTextImport.read(url, maxBytes: maxBytes, extensions: ["md", "markdown"])
    let fallback =
      url.lastPathComponent.caseInsensitiveCompare("SKILL.md") == .orderedSame
      ? url.deletingLastPathComponent().lastPathComponent
      : url.deletingPathExtension().lastPathComponent
    let metadata = SkillMetadata(markdown: text, fallback: fallback)
    return SkillCandidate(
      url: url, source: source, name: metadata.name,
      description: metadata.description, markdown: text)
  }

  static func scan(roots: [(URL, String)] = roots(), maxBytes: Int) -> [SkillCandidate] {
    var candidates: [SkillCandidate] = []
    var visited = Set<String>()
    for (root, source) in roots {
      let rootValues = try? root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
      guard rootValues?.isDirectory == true, rootValues?.isSymbolicLink != true,
        let children = try? FileManager.default.contentsOfDirectory(
          at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
          options: [.skipsHiddenFiles, .skipsPackageDescendants])
      else { continue }
      for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
        guard candidates.count < 250 else { break }
        let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values?.isDirectory == true, values?.isSymbolicLink != true,
          let candidate = try? candidate(at: child, source: source, maxBytes: maxBytes),
          visited.insert(candidate.url.standardizedFileURL.path).inserted
        else { continue }
        candidates.append(candidate)
      }
    }
    return candidates.sorted {
      let nameOrder = $0.name.localizedStandardCompare($1.name)
      return nameOrder == .orderedSame ? $0.source < $1.source : nameOrder == .orderedAscending
    }
  }
}
