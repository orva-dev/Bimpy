import Foundation
import FoundationModels

typealias JSON = [String: Any]
typealias Emit = @MainActor (String) -> Void
func object(_ data: Data) throws -> JSON {
  guard let value = try JSONSerialization.jsonObject(with: data) as? JSON else {
    throw Issue.message("Unexpected response")
  }
  return value
}
extension Message {
  var content: String {
    ([text] + files.filter { !$0.image }.map { "\n[\($0.name)]\n\($0.body)" }).joined(
      separator: "\n")
  }
}
final class UsageCounter {
  var input: Int?
  var output: Int?
  var reported: Int?
  var total: Int? {
    if let reported { return reported }
    if let input, let output { return input + output }
    return nil
  }
  func accept(_ usage: JSON) {
    if let count = (usage["total_tokens"] ?? usage["totalTokens"]) as? Int { reported = count }
    if let n = usage["input_tokens"] as? Int { input = n }
    if let n = usage["output_tokens"] as? Int { output = n }
  }
}
struct Prompt {
  var counter: UsageCounter = UsageCounter()
  init(
    history: [Message], instructions: String, counter: UsageCounter = UsageCounter(),
    mode: String = ""
  ) {
    self.history = history
    self.instructions = instructions
    self.counter = counter
    self.mode = mode
  }

  let history: [Message], instructions: String, mode: String
  var transcript: String {
    ([instructions] + history.map { ($0.user ? "User: " : "Assistant: ") + $0.content }).joined(
      separator: "\n\n")
  }
  var images: Bool { history.contains { $0.files.contains { $0.image } } }
}
protocol Adapter {
  func discover(_ c: Connection, _ key: String) async throws -> Connection
  func send(_ choice: Choice, _ prompt: Prompt, _ effort: String, _ emit: @escaping Emit)
    async throws
}
extension Brand {
  var adapter: any Adapter {
    if agent { return Agent() }
    if self == .apple { return Device() }
    return API()
  }
}
struct Device: Adapter {
  func discover(_ c: Connection, _ key: String) async throws -> Connection {
    guard #available(macOS 26, *), SystemLanguageModel.default.isAvailable else {
      throw Issue.message("Enable Apple Intelligence on macOS 26 or later")
    }
    var c = c
    c.models = ["Apple Intelligence"]
    return c
  }
  func send(_ choice: Choice, _ p: Prompt, _ effort: String, _ emit: @escaping Emit) async throws {
    guard #available(macOS 26, *), !p.images else { throw Issue.message("Text only") }
    let session = LanguageModelSession()
    var last = ""
    for try await part in session.streamResponse(to: p.transcript) {
      try Task.checkCancellation()
      await emit(String(part.content.dropFirst(last.count)))
      last = part.content
    }
  }
}
final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}
struct API: Adapter {
  static let shared = URLSession(
    configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
  var session = API.shared
  func request(_ c: Connection, _ key: String, _ path: String) throws -> URLRequest {
    guard let base = URL(string: c.url), let host = base.host, base.user == nil,
      base.password == nil, base.query == nil, base.fragment == nil,
      base.scheme == "https"
        || (base.scheme == "http" && ["127.0.0.1", "localhost", "[::1]"].contains(host))
    else { throw Issue.message("Use HTTPS or localhost") }
    var r = URLRequest(url: base.appendingPathComponent(path), timeoutInterval: 120)
    if c.brand == .claude {
      r.setValue(key, forHTTPHeaderField: "x-api-key")
      r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
    } else if !key.isEmpty {
      r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
    }
    return r
  }
  func check(_ response: URLResponse) throws {
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200...299).contains(status) else {
      throw Issue.message(
        status == 401 || status == 403
          ? "Check your API key" : status == 429 ? "Rate limit reached" : "HTTP \(status)")
    }
  }
  func discover(_ c: Connection, _ key: String) async throws -> Connection {
    var c = c
    let (data, response) = try await session.data(for: request(c, key, "models"))
    try check(response)
    let list = try object(data)["data"] as? [JSON] ?? []
    c.models = Array(Set(list.compactMap { $0["id"] as? String })).sorted()
    if c.models.isEmpty { throw Issue.message("No models returned") }
    return c
  }
  func body(_ choice: Choice, _ p: Prompt) -> JSON {
    let claude = choice.account.brand == .claude
    var messages = p.history.map { m -> JSON in
      var row: JSON = ["role": m.user ? "user" : "assistant", "content": m.content]
      let images = m.files.filter { $0.image }
      if !images.isEmpty {
        var parts: [JSON] = m.content.isEmpty ? [] : [["type": "text", "text": m.content]]
        for f in images {
          if claude {
            parts.append([
              "type": "image",
              "source": ["type": "base64", "media_type": "image/png", "data": f.body],
            ])
          } else {
            parts.append([
              "type": "image_url", "image_url": ["url": "data:image/png;base64," + f.body],
            ])
          }
        }
        row["content"] = parts
      }
      return row
    }
    var payload: JSON = ["model": choice.model, "stream": true]
    if [.open, .router, .deep, .x].contains(choice.account.brand) {
      payload["stream_options"] = ["include_usage": true]
    }
    if claude { payload["max_tokens"] = 4096 }
    if !p.instructions.isEmpty {
      if claude {
        payload["system"] = p.instructions
      } else {
        messages.insert(["role": "system", "content": p.instructions], at: 0)
      }
    }
    payload["messages"] = messages
    return payload
  }
  func delta(_ event: JSON) throws -> String {
    if event["error"] != nil { throw Issue.message("Provider rejected the request") }
    if let part = event["delta"] as? JSON { return part["text"] as? String ?? "" }
    let first = (event["choices"] as? [JSON])?.first
    return ((first?["delta"] ?? first?["message"]) as? JSON)?["content"] as? String ?? ""
  }
  func send(_ choice: Choice, _ p: Prompt, _ effort: String, _ emit: @escaping Emit) async throws {
    let c = choice.account
    var r = try request(
      c, c.brand.local ? "" : Vault.read(c.id), c.brand == .claude ? "messages" : "chat/completions"
    )
    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    r.httpMethod = "POST"
    r.httpBody = try JSONSerialization.data(withJSONObject: body(choice, p))
    let (stream, response) = try await session.bytes(for: r)
    try check(response)
    var ended = false
    for try await line in stream.lines {
      try Task.checkCancellation()
      if line.hasPrefix("data:") || line.hasPrefix("{") {
        let raw =
          line.hasPrefix("data:")
          ? String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces) : line
        if raw == "[DONE]" {
          ended = true
          break
        }
        let event = try object(Data(raw.utf8))
        if let u = (event["usage"] ?? (event["message"] as? JSON)?["usage"]) as? JSON {
          p.counter.accept(u)
        }
        if event["type"] as? String == "message_stop" {
          ended = true
          break
        }
        if let first = (event["choices"] as? [JSON])?.first, first["finish_reason"] is String {
          ended = true
        }
        let piece = try delta(event)
        if !piece.isEmpty { await emit(piece) }
      }
    }
    if !ended { throw Issue.message("Stream interrupted") }
  }
}
