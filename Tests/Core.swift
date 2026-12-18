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
    let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let p = Project(name: "Проект", instructions: "Кратко")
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
