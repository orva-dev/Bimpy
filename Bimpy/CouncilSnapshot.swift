import Foundation

/// A read-only, text-only snapshot. Everyone on the council receives identical
/// instructions and history. Each call gets its own usage counter.
struct CouncilSnapshot {
  let history: [Message]
  let instructions: String
  let omittedImageCount: Int

  init(_ plan: ContextPlan) {
    instructions = plan.instructions
    omittedImageCount = plan.imageCount
    history = plan.history.compactMap { original in
      var copy = original
      copy.files.removeAll(where: \.image)
      return copy.text.isEmpty && copy.files.isEmpty ? nil : copy
    }
  }

  var prompt: Prompt { Prompt(history: history, instructions: instructions) }
  var canRun: Bool { history.last != nil }
}

extension CouncilSnapshot {
  func assigned(_ role: String) -> CouncilSnapshot {
    var copy = history
    if !copy.isEmpty {
      copy[copy.count - 1].id = UUID()
      copy[copy.count - 1].text += "\n\n" + role
    }
    return CouncilSnapshot(history: copy, instructions: instructions, omittedImageCount: omittedImageCount)
  }

  private init(history: [Message], instructions: String, omittedImageCount: Int) {
    self.history = history
    self.instructions = instructions
    self.omittedImageCount = omittedImageCount
  }
}
