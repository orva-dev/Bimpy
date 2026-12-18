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
