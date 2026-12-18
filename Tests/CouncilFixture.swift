import Foundation

func verifyCouncilSnapshot() {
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
