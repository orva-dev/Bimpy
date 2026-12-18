import Foundation

final class Replay: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let url = request.url!
    let r = HTTPURLResponse(
      url: url, statusCode: 200, httpVersion: "HTTP/1.1",
      headerFields: ["Content-Type": "text/event-stream"])!
    client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
    if url.lastPathComponent == "models" {
      client?.urlProtocol(
        self, didLoad: Data(#"{"data":[{"id":"fixture"},{"id":"fixture"}]}"#.utf8))
    } else {
      for token in ["Привет", ", ", "мир"] {
        let event: JSON = ["choices": [["delta": ["content": token]]]]
        let d = try! JSONSerialization.data(withJSONObject: event)
        client?.urlProtocol(self, didLoad: Data("data: ".utf8) + d + Data("\n\n".utf8))
      }
      client?.urlProtocol(self, didLoad: Data("data: [DONE]\n\n".utf8))
    }
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}
@main struct Core {
  @MainActor static func main() async throws {
    let five = quotaHoverLabel("Five Hour Limit Remaining", russian: true)
    let weekly = quotaHoverLabel("7 days", minutes: 10080, russian: true)
    precondition(five.order == 0 && weekly.order == 1)
    precondition(
      quotaHoverLine(five.title, percentage: "62%", russian: true)
        == "5-часовой лимит · осталось 62 %")
    precondition(
      quotaHoverLine(weekly.title, percentage: "73", russian: true)
        == "Недельный лимит · осталось 73 %")
    precondition(
      quotaHoverLine(five.title, percentage: nil, russian: true) == "5-часовой лимит · нет данных")
    print("PASS quota hover labels and formatting")
    let observed = parseAgyUsage(
      #"{"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.0015550500247627497,"reset_time":"2026-12-19T21:56:40Z"},{"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1,"reset_time":"2026-12-19T00:17:58Z"}]},{"name":"Claude and GPT models","buckets":[{"id":"3p-weekly","remaining_fraction":0.45907}]}]}}}"#
    )
    precondition(
      observed.count == 3 && observed[0].group == "Gemini Models"
        && observed[0].percentLabel == "0.16%" && observed[1].percentLabel == "100%")
    precondition(
      Media.isImageRequest("Нарисуй песика") && Media.isImageRequest("Draw a puppy")
        && !Media.isImageRequest("Объясни как нарисовать песика"))
    print("PASS actual Antigravity quota schema and image intent")
    let limits = parseAgyUsage(
      #"{"models":[{"displayName":"Gemini","quotaInfo":{"remainingFraction":0.76}},{"name":"Other","used_percent":20}]}"#
    )
    precondition(limits.map(\.remaining) == [76, 80] && limits.first?.group == "Gemini")
    precondition(parseAgyUsage("Gemini  Weekly limit  19% used").first?.remaining == 81)
    precondition(parseAgyUsage("Gemini  Five hour  0%").first?.remaining == 0)
    precondition(parseAgyUsage("offline").isEmpty)
    let still = try Media.decode(
      ["candidates": [["content": ["parts": [["inlineData": ["data": "YWJj"]]]]]]], video: false)
    let clip = try Media.decode(
      ["steps": [["type": "model_output", "content": [["type": "video", "data": "YWJj"]]]]],
      video: true)
    precondition(still == Data("abc".utf8) && still == clip)
    precondition((try? Media.decode([:], video: true)) == nil)
    print("PASS usage JSON, text, unknown, Gemini image and video responses")
    let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let p = Project(name: "Проект", instructions: "Кратко")
    let art = Chat(
      title: "Artwork",
      messages: [
        Message(
          user: false, text: "", files: [Attachment(name: "Bimpy.png", body: "YWJj", image: true)])
      ], mediaMode: "image")
    try Database(url.path).save(Archive(chats: [art]))
    let loadedArt = try Database(url.path).load().chats.first
    precondition(
      loadedArt?.mediaMode == "image" && loadedArt?.messages.first?.files.first?.body == "YWJj")
    print("PASS media thread and image persistence")
    let c = Chat(title: "Тест", project: p.id, messages: [Message(user: true, text: "Hello")])
    let a = Archive(chats: [c, Chat(temporary: true, draft: "temporary")], projects: [p])
    try Database(url.path).save(a)
    let saved = try Database(url.path).load()
    precondition(
      saved.chats.count == 1 && saved.chats.first?.project == p.id
        && saved.chats.first?.messages.first?.text == "Hello")
    print("PASS SQLite restart, project link, temporary exclusion")
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [Replay.self]
    let api = API(session: URLSession(configuration: config))
    let account = Connection(brand: .ollama, name: "Test", url: Brand.ollama.url)
    let found = try await api.discover(account, "")
    precondition(found.models == ["fixture"])
    var before = Archive(accounts: [found])
    let previous = try JSONEncoder().encode(before)
    let migrated = try JSONDecoder().decode(Archive.self, from: previous)
    precondition(migrated.visible.count == 1 && migrated.hidden == nil)
    before.hidden = [found.options[0].id]
    try Database(url.path).save(before)
    let after = try Database(url.path).load()
    precondition(after.visible.isEmpty && after.all.count == 1)
    let now = Date()
    before.record(now, tokens: 40)
    before.record(now, tokens: 10)
    before.record(Calendar.current.date(byAdding: .day, value: -1, to: now)!, tokens: nil)
    let stats = Streak(days: before.activity!)
    precondition(
      stats.longest == 2 && stats.current == 2
        && before.activity!.values.compactMap { $0.tokens }.reduce(0, +) == 50)
    let counter = UsageCounter()
    counter.accept(["input_tokens": 11])
    counter.accept(["output_tokens": 5])
    precondition(counter.total == 16)
    precondition(Quota("primary", ["usedPercent": 110]) == nil)
    precondition(Quota("primary", ["usedPercent": 30, "windowDurationMins": 300])?.used == 30)
    print("PASS visibility after reopen, migration, activity, token reporting, quota checks")
    let reference = Attachment(name: "Scoped.txt", body: "project-only source")
    let excluded = Attachment(name: "Ignore.txt", body: "do-not-send")
    let oldImage = Attachment(name: "Old.png", body: "base64", image: true)
    var contextChat = c
    contextChat.messages[0].files = [oldImage]
    contextChat.draft = "Continue with another model"
    contextChat.summary = "An editable local summary"
    let scoped = Project(
      id: p.id, name: p.name, instructions: p.instructions, files: [reference, excluded])
    let plan = ContextPlan.make(
      chat: contextChat, project: scoped,
      excluding: ["project-file-" + excluded.id.uuidString], textOnly: true)
    precondition(
      plan.instructions.contains(p.instructions) && !plan.instructions.contains(reference.body))
    precondition(plan.history.first?.files.map(\.id) == [reference.id])
    precondition(plan.history.contains { $0.id == c.messages[0].id && $0.files.isEmpty })
    precondition(plan.history.last?.text == contextChat.draft && plan.imageCount == 0)
    precondition(contextChat.messages[0].files.count == 1)
    let other = ContextPlan.make(
      chat: contextChat, project: Project(name: "Other", instructions: "private"), textOnly: false)
    precondition(
      !other.instructions.contains("private") && other.history.first?.id == c.messages[0].id)
    let thin = ContextPlan.make(
      chat: contextChat, project: scoped, textOnly: false, earlierTextBudget: 0)
    precondition(thin.history.count == 1 && thin.history.first?.text == contextChat.draft)
    print("PASS context selection, attachment omission, project isolation, text budget")
    let global = MemoryRecord(text: "Keep it concise", pinned: true, shareWithModels: true)
    let unrelated = MemoryRecord(
      text: "Private other project", projectID: UUID(),
      pinned: true, shareWithModels: true)
    let localOnly = MemoryRecord(text: "Local confidential note", pinned: true)
    let relevant = MemoryRecord(
      text: "Use another model for review", projectID: scoped.id,
      shareWithModels: true)
    let memoryPlan = ContextPlan.make(
      chat: contextChat, project: scoped, textOnly: false,
      memories: [global, unrelated, localOnly, relevant])
    let memoryFiles = memoryPlan.history.flatMap(\.files).map(\.body)
    precondition(memoryFiles.contains(global.text) && memoryFiles.contains(relevant.text))
    precondition(!memoryFiles.contains(unrelated.text) && !memoryFiles.contains(localOnly.text))
    let overflowLocal = (0..<15).map {
      MemoryRecord(text: "Local private " + String($0), pinned: true)
    }
    let overflowPlan = ContextPlan.make(
      chat: contextChat, project: scoped, textOnly: false,
      memories: overflowLocal + [global, relevant])
    precondition(overflowPlan.history.flatMap(\.files).contains { $0.body == relevant.text })
    precondition(
      !overflowPlan.history.flatMap(\.files).contains { $0.body.hasPrefix("Local private ") })
    let shared = (0..<16).map {
      MemoryRecord(text: "Shared " + String($0), pinned: true, shareWithModels: true)
    }
    let limitedPlan = ContextPlan.make(
      chat: contextChat, project: scoped, textOnly: false, memories: shared)
    precondition(
      limitedPlan.entries.filter { $0.id.hasPrefix("saved-memory-") && $0.included }.count == 12)
    print("PASS local memories never occupy shared limit")
    var temporary = contextChat
    temporary.temporary = true
    let privatePlan = ContextPlan.make(
      chat: temporary, project: scoped, textOnly: false, memories: [global])
    precondition(!privatePlan.history.flatMap(\.files).map(\.body).contains(global.text))
    var disabledProject = scoped
    disabledProject.memoryEnabled = false
    let disabled = ContextPlan.make(
      chat: contextChat, project: disabledProject, textOnly: false,
      memories: [relevant])
    precondition(!disabled.history.flatMap(\.files).map(\.body).contains(relevant.text))
    var memoryArchive = a
    memoryArchive.memories = [global, relevant]
    try Database(url.path).save(memoryArchive)
    let memoryReload = try Database(url.path).load()
    precondition(memoryReload.memories?.map(\.id) == [global.id, relevant.id])
    let legacyArchive =
      try JSONSerialization.jsonObject(with: JSONEncoder().encode(a)) as? [String: Any]
    precondition(legacyArchive?["memories"] == nil)
    print(
      "PASS local memories, explicit sharing, project and temporary isolation, archive reopening")

    let sourceMessages = (0..<21).map { Message(user: $0 % 2 == 0, text: "Turn \($0)") }
    let digest = ConversationDigest.extract(from: sourceMessages, previous: nil)
    precondition(digest?.version == 1 && digest?.sourceIDs.contains(sourceMessages[0].id) == true)
    precondition(ConversationDigest.extract(from: sourceMessages, previous: digest) == digest)
    var digestChat = contextChat
    digestChat.messages = sourceMessages
    let mask = ["message-" + sourceMessages[0].id.uuidString]
    let masked = ContextPlan.make(
      chat: digestChat, project: scoped, excluding: Set(mask), textOnly: false)
    precondition(!masked.history.contains { $0.content.contains("Turn 0") })
    let requestToRemember = Message(user: true, text: "Запомни: интерфейс на русском")
    precondition(
      MemoryCapture.candidate(from: requestToRemember, chat: contextChat)?.shareWithModels == false)
    precondition(MemoryCapture.candidate(from: requestToRemember, chat: temporary) == nil)
    precondition(
      MemoryCapture.candidate(
        from: Message(user: true, text: "Remember: password is private"), chat: contextChat) == nil)
    let handoff = HandoffPackage.branch(
      from: contextChat, choice: found.options[0],
      text: HandoffPackage.draft(from: contextChat, project: scoped),
      keepProject: false)
    precondition(handoff.id != contextChat.id && handoff.handoffSource == contextChat.id)
    precondition(handoff.project == nil && handoff.messages.isEmpty && !handoff.draft.isEmpty)
    var skill = BimpySkill(
      name: "Write", markdown: "Use short sentences.",
      files: [BimpySkillFile(name: "sample.md", text: "reference only")])
    let foreignSkill = BimpySkill(name: "Private", markdown: "Never send.", projectID: UUID())
    var skillChat = contextChat
    skillChat.activeSkillIDs = [skill.id, foreignSkill.id]
    precondition(
      BimpySkill.active(in: skillChat, from: [skill, foreignSkill]).map(\.id) == [skill.id])
    let skillPlan = ContextPlan.make(
      chat: skillChat, project: scoped, textOnly: false, skills: [skill, foreignSkill])
    precondition(
      skillPlan.history.contains { $0.files.contains { $0.body == "Use short sentences." } })
    precondition(!skillPlan.instructions.contains("Use short sentences."))
    skill.enabled = false
    precondition(BimpySkill.active(in: skillChat, from: [skill]).isEmpty)
    let council = CouncilSnapshot(skillPlan)
    precondition(council.omittedImageCount == 1 && !council.prompt.images && council.canRun)
    precondition(council.history.last?.text == skillChat.draft)
    print(
      "PASS digest source filtering, memory capture, handoff, skill scope, Council image stripping")
    verifyCouncilSnapshot()
    let announced = Agent.parseAgyModels([
      "gemini-fixture-none\tGemini Fixture (None)",
      "gemini-fixture-extra\tGemini Fixture (Extra)",
      "gemini-fixture-max\tGemini Fixture (Max)",
      "gemini-fixture-x-high\tGemini Fixture (X-High)",
      "specialized-model-max\tStandalone Max",
      "carbon-fixture-high\tCarbon Fixture (High)",
    ])
    precondition(announced.efforts["gemini-fixture"] == ["none", "xhigh", "extra", "max"])
    precondition(announced.variants["gemini-fixture"]?["xhigh"] == "gemini-fixture-x-high")
    precondition(announced.models.contains("specialized-model-max"))
    precondition(!announced.models.contains(where: { $0.contains("carbon") }))
    print("PASS advertised effort IDs, standalone model, Carbon filtering")
    let prompt = Prompt(history: c.messages, instructions: p.instructions)
    let claude = Choice(
      account: Connection(brand: .claude, name: "Test", url: Brand.claude.url), model: "fixture")
    let body = api.body(claude, prompt)
    precondition(body["system"] as? String == p.instructions && body["max_tokens"] as? Int == 4096)
    let part = try api.delta(["delta": ["text": "abc"]])
    precondition(part == "abc")
    do {
      _ = try api.request(
        Connection(brand: .custom, name: "", url: "http://example.org"), "", "models")
      fatalError("plaintext accepted")
    } catch {}
    print("PASS model discovery, Claude schema, plaintext rejection")
    var stream = ""
    try await api.send(found.options[0], prompt, "") { stream += $0 }
    precondition(stream == "Привет, мир")
    let task = Task {
      try await api.send(found.options[0], prompt, "") { _ in
        fatalError("cancelled stream delivered")
      }
    }
    task.cancel()
    do {
      try await task.value
      fatalError("cancel did not throw")
    } catch {}
    print("PASS UTF-8 SSE, cancellation")
  }
}
