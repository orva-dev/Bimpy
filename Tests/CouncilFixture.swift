import Foundation

func verifyCouncilSnapshot() {
  verifyProjectContinuity()
  let picture = Attachment(name: "not-shared.png", body: "fake-picture", image: true)
  let note = Attachment(name: "included.txt", body: "safe fixture text")
  let request = Message(user: true, text: "Compare this idea", files: [picture, note])
  let earlier = Message(user: false, text: "Earlier decision")
  let plan = ContextPlan(entries: [], history: [earlier, request], instructions: "Be concise",
                         approximateTextTokens: 10, imageCount: 1)
  let snapshot = CouncilSnapshot(plan)
  precondition(snapshot.omittedImageCount == 1)
  precondition(snapshot.history.count == 2)
  precondition(snapshot.history.last?.files.map(\.id) == [note.id])
  precondition(plan.history.last?.files.count == 2) // Preview does not mutate the original.
  let a = snapshot.prompt
  let b = snapshot.prompt
  precondition(a.transcript == b.transcript && !a.images && !b.images)
  precondition(a.counter !== b.counter)
  a.counter.accept(["input_tokens": 13, "output_tokens": 4])
  precondition(a.counter.total == 17 && b.counter.total == nil)
  print("PASS Council identical text payload, image omission, and independent usage counters")
}

func verifyProjectContinuity() {
  let skill = BimpySkill(name: "Design", markdown: "GRID_RULE")
  var project = Project(name: "App", sharedSkills: [skill.id])
  let original = Chat(project: project.id, messages: [
    Message(user: true, text: "Choose database"),
    Message(user: false, text: "SQLite", files: [Attachment(name: "file", body: "PRIVATE_FILE")]),
    Message(user: true, text: "Try again"),
    Message(user: false, text: "FAILED_REQUEST", incomplete: true)
  ])
  var privateChat = original
  privateChat.id = UUID()
  privateChat.temporary = true
  privateChat.messages[1].text = "TEMPORARY_DATA"
  var foreign = privateChat
  foreign.temporary = false
  foreign.project = UUID()
  foreign.messages[1].text = "FOREIGN_DATA"
  var target = Chat(project: project.id, draft: "Continue")
  func make(_ excluding: Set<String> = [], budget: Int = 24000) -> CouncilSnapshot {
    CouncilSnapshot(ContextPlan.make(chat: target, project: project, excluding: excluding,
      textOnly: true, earlierTextBudget: budget, skills: [skill],
      siblings: [original, privateChat, foreign, target]))
  }
  let snap = make()
  let text = snap.prompt.transcript
  precondition(text.contains("SQLite") && text.contains("GRID_RULE"))
  for secret in ["TEMPORARY_DATA", "FOREIGN_DATA", "PRIVATE_FILE", "FAILED_REQUEST"] {
    precondition(!text.contains(secret))
  }
  precondition(!make(["peer-" + original.id.uuidString]).prompt.transcript.contains("SQLite"))
  precondition(!make(budget: 0).prompt.transcript.contains("SQLite"))
  let design = snap.assigned("DESIGN_TASK")
  let backend = snap.assigned("BACKEND_TASK")
  precondition(design.prompt.transcript.contains("DESIGN_TASK"))
  precondition(!backend.prompt.transcript.contains("DESIGN_TASK"))
  precondition(design.history.last?.id != backend.history.last?.id && snap.history.last?.text == "Continue")
  target.temporary = true
  precondition(!make().prompt.transcript.contains("SQLite") && !make().prompt.transcript.contains("GRID_RULE"))
  target.temporary = false
  project.memoryEnabled = false
  precondition(!make().prompt.transcript.contains("SQLite"))
  project.memoryEnabled = true
  project.sharedContext = nil
  let old = try! JSONEncoder().encode(project)
  project = try! JSONDecoder().decode(Project.self, from: old)
  precondition(!make().prompt.transcript.contains("SQLite"))
  print("PASS project continuity, failed turns, skill inheritance, team isolation, legacy privacy and limits")
}
