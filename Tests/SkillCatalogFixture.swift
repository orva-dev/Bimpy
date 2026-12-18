import Foundation

@main
struct SkillCatalogFixture {
  static func main() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(
      "bimpy-catalog-test-" + UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    func skill(_ directory: String, _ text: String) throws -> URL {
      let url = root.appendingPathComponent(directory)
      try fm.createDirectory(at: url, withIntermediateDirectories: true)
      try Data(text.utf8).write(to: url.appendingPathComponent("SKILL.md"))
      return url
    }
    let markdown = """
      ---
      name: accessibility-review
      description: >-
        Identify focus problems
        and suggest accessible alternatives.
      ---
      # Accessibility review

      Review keyboard navigation.
      """
    let valid = try skill("review", markdown)
    let heading = try skill("writing", "# Editor\n\nClean prose.")
    _ = try skill("oversized", String(repeating: "A", count: 32_001))
    _ = try skill("blank", "  \n")
    try fm.createSymbolicLink(at: root.appendingPathComponent("alias"), withDestinationURL: valid)
    let linked = root.appendingPathComponent("linked")
    try fm.createDirectory(at: linked, withIntermediateDirectories: true)
    try fm.createSymbolicLink(
      at: linked.appendingPathComponent("SKILL.md"),
      withDestinationURL: heading.appendingPathComponent("SKILL.md"))
    let imported = try LocalSkillCatalog.candidate(at: valid, source: "Fixture", maxBytes: 32_000)
    precondition(imported.name == "accessibility-review")
    precondition(
      imported.description == "Identify focus problems and suggest accessible alternatives.")
    precondition(imported.markdown == markdown)
    let found = LocalSkillCatalog.scan(
      roots: [(root, "Fixture"), (root, "Duplicate")], maxBytes: 32_000)
    precondition(found.count == 2 && found.contains { $0.name == "Editor" })
    do {
      _ = try LocalSkillCatalog.candidate(at: linked, source: "Fixture", maxBytes: 32_000)
      preconditionFailure("Symbolic link import must not succeed")
    } catch {}
    print(
      "PASS SkillCatalog metadata, verbatim Markdown, size limits, blank input, symlink rejection and deduplication"
    )
  }
}
