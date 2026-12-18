import AppKit

final class Client: @unchecked Sendable {
  let process = Process(), input = Pipe(), output = Pipe()
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  static func path(_ b: Brand) -> String? {
    let name = b == .agy ? "agy" : "codex"
    let homes = Array(
      Set([
        FileManager.default.homeDirectoryForCurrentUser.path,
        NSHomeDirectory(),
        NSString(string: "~").expandingTildeInPath,
      ]).filter { !$0.isEmpty })
    var dirs: [String] = []
    for home in homes {
      dirs.append("\(home)/.local/bin")
    }
    dirs.append(contentsOf: ["/opt/homebrew/bin", "/usr/local/bin"])
    for home in homes {
      dirs.append("\(home)/.antigravity/bin")
      dirs.append("\(home)/.antigravity/antigravity/bin")
    }
    if let envPath = ProcessInfo.processInfo.environment["PATH"] {
      dirs.append(contentsOf: envPath.split(separator: ":").map(String.init))
    }
    var seen = Set<String>()
    var paths = dirs.filter { seen.insert($0).inserted }.map { $0 + "/" + name }
    if b == .codex {
      paths.append("/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex")
    }
    return paths.first { FileManager.default.isExecutableFile(atPath: $0) }
  }
  init(_ b: Brand, _ args: [String]) throws {
    guard let path = Self.path(b) else { throw Issue.message("Install the official CLI") }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    process.currentDirectoryURL = dir
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    var env = ProcessInfo.processInfo.environment
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    if env["HOME"]?.isEmpty != false { env["HOME"] = home }
    let extraPaths = [
      "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin",
      "/sbin",
    ]
    let currentPaths = (env["PATH"] ?? "").split(separator: ":").map(String.init)
    var seenPath = Set<String>()
    env["PATH"] = (extraPaths + currentPaths).filter { !$0.isEmpty && seenPath.insert($0).inserted }
      .joined(separator: ":")
    for k in ["OPENAI_API_KEY", "CODEX_API_KEY", "GEMINI_API_KEY", "GOOGLE_API_KEY"] {
      env[k] = nil
    }
    process.environment = env
    try process.run()
  }
  func stop() { if process.isRunning { process.terminate() } }
  deinit {
    stop()
    try? FileManager.default.removeItem(at: dir)
  }
  func write(_ value: JSON) throws {
    try input.fileHandleForWriting.write(
      contentsOf: JSONSerialization.data(withJSONObject: value) + Data([10]))
  }
  func rpc(_ id: Int, _ method: String, _ params: JSON = [:]) throws {
    try write(["id": id, "method": method, "params": params])
  }
  func read(_ handler: (String) async throws -> Bool) async throws {
    try await withTaskCancellationHandler(
      operation: {
        for try await line in output.fileHandleForReading.bytes.lines {
          try Task.checkCancellation()
          if try await handler(line) { return }
        }
        try Task.checkCancellation()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
          throw Issue.message("Check CLI sign-in and permissions")
        }
      }, onCancel: { self.stop() })
  }
}
struct Agent: Adapter {
  // Keep the advertised variants in display order; never synthesize a model ID.
  private static let effortOrder = ["none", "low", "medium", "high", "xhigh", "extra", "max"]
  private static let effortSuffixes: [(suffix: String, value: String)] = [
    ("x-high", "xhigh"), ("xhigh", "xhigh"), ("extra", "extra"), ("medium", "medium"),
    ("high", "high"), ("low", "low"), ("max", "max"), ("none", "none"),
  ]
  private static let labelledEffortPattern =
    "\\s*\\((None|Low|Medium|High|X-?High|Extra|Max)\\)\\s*$"

  private static func cleanLine(_ raw: String) -> String {
    let noAnsi = raw.replacingOccurrences(
      of: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression)
    let segment =
      noAnsi.split(separator: "\r", omittingEmptySubsequences: true).last.map(String.init)
      ?? noAnsi
    return segment.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func parseModelLine(_ raw: String) -> (id: String, label: String)? {
    let line = cleanLine(raw)
    guard !line.isEmpty else { return nil }
    let id: String
    let label: String
    if let tab = line.firstIndex(of: "\t") {
      id = line[..<tab].trimmingCharacters(in: .whitespaces)
      label = line[line.index(after: tab)...].trimmingCharacters(in: .whitespaces)
    } else if let range = line.range(of: "\\s{2,}", options: .regularExpression) {
      id = line[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
      label = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
    } else {
      return nil
    }
    guard !id.isEmpty, !label.isEmpty, !id.contains(" "), id.contains("-"),
      id.first?.isLetter == true
    else { return nil }
    return (id, label)
  }

  private static func familyRank(_ id: String) -> Int {
    let lower = id.lowercased()
    if lower.contains("gemini") { return 0 }
    if lower.contains("claude") { return 1 }
    return 2
  }

  static func parseAgyModels(_ lines: [String]) -> (
    models: [String], efforts: [String: [String]], variants: [String: [String: String]],
    labels: [String: String]
  ) {
    var order: [String] = []
    var variants: [String: [String: String]] = [:]
    var labels: [String: String] = [:]

    for raw in lines {
      guard let parsed = parseModelLine(raw) else { continue }
      let lowerID = parsed.id.lowercased()
      let lowerLabel = parsed.label.lowercased()
      if lowerID.contains("carbon") || lowerLabel.contains("carbon") { continue }

      var baseID = parsed.id
      var effort = ""
      let range = parsed.label.range(
        of: labelledEffortPattern, options: [.regularExpression, .caseInsensitive])
      let markedEffort = range.map {
        parsed.label[$0].lowercased().filter { $0.isLetter }
      }
      for variant in effortSuffixes where lowerID.hasSuffix("-" + variant.suffix) {
        // A bare product named “… Max” or an ID ending in “-none” may be a distinct model.
        // For the newer suffixes, only group when its official display label also marks effort.
        if ["none", "extra", "max"].contains(variant.value), markedEffort != variant.value {
          continue
        }
        let candidate = String(parsed.id.dropLast(variant.suffix.count + 1))
        guard !candidate.isEmpty else { continue }
        baseID = candidate
        effort = variant.value
        break
      }

      var title = parsed.label
      if !effort.isEmpty, let range {
        title = String(parsed.label[..<range.lowerBound])
      }
      if title == "Orchestrator (Neon)" {
        title = "Orchestrator Neon"
      }

      if variants[baseID] == nil {
        order.append(baseID)
        variants[baseID] = [:]
      }
      variants[baseID]?[effort] = parsed.id
      if labels[baseID] == nil || !title.isEmpty {
        labels[baseID] = title
      }
    }

    let sortedModels = order.sorted { a, b in
      let ra = familyRank(a)
      let rb = familyRank(b)
      if ra != rb { return ra < rb }
      return (order.firstIndex(of: a) ?? 0) < (order.firstIndex(of: b) ?? 0)
    }

    var efforts: [String: [String]] = [:]
    for base in sortedModels {
      let keys = Set(variants[base]?.keys ?? [String: String]().keys)
      let supported = effortOrder.filter { keys.contains($0) }
      if !supported.isEmpty {
        efforts[base] = supported
      }
    }

    return (sortedModels, efforts, variants, labels)
  }

  private func agyLoginStatus() async throws -> String {
    let check = try Client(.agy, ["login", "--status"])
    var authLines = [String]()
    try await check.read { line in
      let cleaned = Self.cleanLine(line)
      if !cleaned.isEmpty { authLines.append(cleaned) }
      return false
    }
    var accountInfo = authLines.joined(separator: " ")
    if accountInfo.hasPrefix("Signed in as ") {
      accountInfo = String(accountInfo.dropFirst("Signed in as ".count))
    }
    if accountInfo.hasSuffix(".") {
      accountInfo.removeLast()
    }
    return accountInfo
  }

  func agyUsage(_ c: Connection) async throws -> String? {
    if let report = try? await usageText(["usage", "--json"]), !parseAgyUsage(report).isEmpty {
      return report
    }
    try Task.checkCancellation()
    return try await usageText(["usage"])
  }
  private func usageText(_ args: [String]) async throws -> String? {
    let usage = try Client(.agy, args)
    try usage.input.fileHandleForWriting.close()
    var report = [String]()
    try await usage.read { line in
      let cleaned = Self.cleanLine(line)
      if !cleaned.isEmpty && !cleaned.hasPrefix("Fetching usage") {
        report.append(cleaned)
      }
      return false
    }
    let text = report.joined(separator: "\n")
    return text.isEmpty ? nil : text
  }

  func discover(_ c: Connection, _ key: String) async throws -> Connection {
    if c.brand == .codex { return try await codex(c, nil, "", { _ in }) }
    var c = c
    do {
      c.info = try await agyLoginStatus()
    } catch {
      try Task.checkCancellation()
      let login = try Client(.agy, ["login"])
      do {
        try await login.read { _ in false }
      } catch {
        try Task.checkCancellation()
        throw Issue.message("Sign-in failed")
      }
      do {
        c.info = try await agyLoginStatus()
      } catch {
        try Task.checkCancellation()
        throw Issue.message("Sign-in failed")
      }
    }

    let list = try Client(.agy, ["models"])
    var lines = [String]()
    try await list.read { line in
      lines.append(line)
      return false
    }
    let parsed = Self.parseAgyModels(lines)
    guard !parsed.models.isEmpty else {
      throw Issue.message("No models returned")
    }
    c.models = parsed.models
    c.efforts = parsed.efforts
    c.variants = parsed.variants
    c.labels = parsed.labels

    c.agentUsage = nil
    do {
      if let report = try await agyUsage(c) {
        c.agentUsage = report
        c.measured = Date()
      }
    } catch { try Task.checkCancellation() }
    return c
  }
  func send(_ choice: Choice, _ p: Prompt, _ effort: String, _ emit: @escaping Emit) async throws {
    guard !p.images else { throw Issue.message("Text only") }
    if choice.account.brand == .codex {
      _ = try await codex(choice.account, (choice.model, p), effort, emit)
      return
    }
    try await agyRun(choice, p, effort, emit, nil)
  }
  static func generatedFile(_ url: URL) -> Data? {
    guard ["png", "jpg", "jpeg"].contains(url.pathExtension.lowercased()),
      let values = try? url.resourceValues(forKeys: [
        .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
      ]), values.isRegularFile == true, values.isSymbolicLink != true,
      (values.fileSize ?? 0) < 64_000_000
    else { return nil }
    return try? Data(contentsOf: url)
  }
  static func singleGeneratedImage(in directory: URL) -> Data? {
    guard
      let items = try? FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
        options: [.skipsHiddenFiles])
    else { return nil }
    let images = items.filter { url in
      ["png", "jpg", "jpeg"].contains(url.pathExtension.lowercased())
        && (try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])).map {
          $0.isRegularFile == true && $0.isSymbolicLink != true
        } == true
    }
    guard images.count == 1, let url = images.first else { return nil }
    return generatedFile(url)
  }
  func agyImage(_ choice: Choice, _ p: Prompt, _ image: @escaping (Data) -> Void) async throws {
    try await agyRun(choice, p, "", { _ in }, image)
  }
  private func agyRun(
    _ choice: Choice, _ p: Prompt, _ effort: String, _ emit: @escaping Emit,
    _ image: ((Data) -> Void)?
  ) async throws {
    let resolvedModel = choice.resolvedModel(effort: effort)
    var args = [
      "--model", resolvedModel, "--sandbox", "--disable-slash-commands", "--input-format",
      "stream-json", "--output-format", "stream-json", "--print-timeout", "5m",
    ]
    if ["auto", "plan", "accept-edits"].contains(p.mode) {
      args.append(contentsOf: ["--mode", p.mode])
    }
    let cli = try Client(.agy, args)
    let instruction =
      image == nil
      ? ""
      : "\nSave the generated file as Bimpy.png in the current working directory using the generation tool."
    try cli.write(["event": "user", "message": ["content": p.transcript + instruction]])
    var got = false
    var done = false
    try await cli.read { line in
      let e = try object(Data(line.utf8))
      if let step = e["step_update"] as? JSON, step["step_type"] as? String == "agent_response",
        let text = step["text_delta"] as? String, !text.isEmpty
      {
        got = true
        await emit(text)
      }
      if let r = e["result"] as? JSON {
        guard r["status"] as? String == "SUCCESS" else { throw Issue.message("Agent stopped") }
        if let u = r["usage"] as? JSON { p.counter.accept(u) }
        if !got, let text = r["response"] as? String { await emit(text) }
        done = true
        return true
      }
      return false
    }
    if !done { throw Issue.message("Stream interrupted") }
    if let image, let bytes = Self.generatedFile(cli.dir.appendingPathComponent("Bimpy.png")) {
      image(bytes)
    }
  }
  func codex(
    _ original: Connection, _ turn: (String, Prompt)?, _ effort: String, _ emit: @escaping Emit,
    quotaOnly: Bool = false, image: ((Data) -> Void)? = nil
  ) async throws -> Connection {
    var c = original
    var done = false
    var imageThread: UUID?
    var receivedImage = false
    let cli = try Client(
      .codex, image == nil ? ["app-server"] : ["app-server", "--enable", "image_generation"])
    try cli.rpc(
      1, "initialize", ["clientInfo": ["name": "bimpy", "title": "Bimpy", "version": "0.5.0"]])
    try await cli.read { line in
      let event = try object(Data(line.utf8))
      let method = event["method"] as? String ?? ""
      let params = event["params"] as? JSON ?? [:]
      let r = event["result"] as? JSON ?? [:]
      let id = event["id"] as? Int ?? -1
      if event["error"] != nil && id != 7 {
        throw Issue.message("Check CLI sign-in and permissions")
      }
      if !method.isEmpty && event["id"] != nil { throw Issue.message("Agent permission denied") }
      if method == "account/login/completed" {
        guard params["success"] as? Bool == true else { throw Issue.message("Sign-in failed") }
        try cli.rpc(2, "account/read", ["refreshToken": false])
      }
      if let image, method == "item/completed", let item = params["item"] as? JSON,
        item["type"] as? String == "imageGeneration"
      {
        if let value = item["result"] as? String, !value.isEmpty,
          let data = Data(
            base64Encoded: value.hasPrefix("data:image/")
              ? String(value.split(separator: ",", maxSplits: 1).last ?? "") : value)
        {
          image(data)
          receivedImage = true
        } else if let path = item["savedPath"] as? String,
          let bytes = Self.generatedFile(URL(fileURLWithPath: path))
        {
          image(bytes)
          receivedImage = true
        }
      }
      if method == "item/agentMessage/delta", let text = params["delta"] as? String {
        await emit(text)
      }
      if method == "thread/tokenUsage/updated",
        let u = (params["tokenUsage"] as? JSON)?["total"] as? JSON
      {
        turn?.1.counter.accept(u)
      }
      if method == "turn/completed" {
        guard (params["turn"] as? JSON)?["status"] as? String == "completed" else {
          throw Issue.message("Agent stopped")
        }
        if let image, !receivedImage, let imageThread {
          let home =
            ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
          let dir = home.appendingPathComponent("generated_images").appendingPathComponent(
            imageThread.uuidString.lowercased())
          if let bytes = Self.singleGeneratedImage(in: dir) { image(bytes) }
        }
        done = true
        return true
      }
      switch id {
      case 1:
        try cli.write(["method": "initialized"])
        try cli.rpc(2, "account/read", ["refreshToken": false])
      case 2:
        if let account = r["account"] as? JSON, account["type"] as? String == "chatgpt" {
          if turn != nil || quotaOnly, let email = account["email"] as? String,
            !original.info.hasPrefix(email + " ·") && original.info != email
          {
            throw Issue.message("Sign in to Codex with ChatGPT")
          }
          c.info = [account["email"], account["planType"]].compactMap { $0 as? String }.joined(
            separator: " · ")
          if quotaOnly {
            try cli.rpc(7, "account/rateLimits/read")
          } else if let turn {
            try cli.rpc(
              4, "thread/start",
              [
                "model": turn.0, "sandbox": "read-only", "approvalPolicy": "never",
                "ephemeral": true, "cwd": cli.dir.path,
                "developerInstructions":
                  image != nil
                  ? "Use only the image generation tool to generate an image. Do not execute commands or inspect files."
                  : "Answer in chat only. Do not use any tools or access files.",
              ])
          } else {
            try cli.rpc(3, "model/list")
          }
        } else if !quotaOnly && turn == nil && r["account"] as? JSON == nil {
          try cli.rpc(6, "account/login/start", ["type": "chatgpt"])
        } else {
          throw Issue.message("Sign in to Codex with ChatGPT")
        }
      case 6:
        guard let raw = r["authUrl"] as? String, let url = URL(string: raw), url.scheme == "https",
          url.host == "auth.openai.com"
        else { throw Issue.message("Sign-in failed") }
        _ = await MainActor.run { NSWorkspace.shared.open(url) }
      case 3:
        c.models = []
        c.efforts = [:]
        for item in r["data"] as? [JSON] ?? [] {
          if let model = item["model"] as? String, item["hidden"] as? Bool != true {
            c.models.append(model)
            c.efforts[model] = (item["supportedReasoningEfforts"] as? [JSON])?.compactMap {
              $0["reasoningEffort"] as? String
            }
          }
        }
        guard !c.models.isEmpty else { throw Issue.message("No models returned") }
        try cli.rpc(7, "account/rateLimits/read")
      case 7:
        c.quotas = nil
        if let limits = r["rateLimits"] as? JSON {
          c.quotas = ["primary", "secondary"].compactMap { slot in
            guard let window = limits[slot] as? JSON else { return nil }
            return Quota(slot, window)
          }
          c.measured = Date()
        }
        done = true
        return true
      case 4:
        guard let thread = (r["thread"] as? JSON)?["id"] as? String, let turn else {
          throw Issue.message("Agent stopped")
        }
        imageThread = UUID(uuidString: thread)
        var args: JSON = [
          "threadId": thread, "input": [["type": "text", "text": turn.1.transcript]],
        ]
        if !effort.isEmpty { args["effort"] = effort }
        try cli.rpc(5, "turn/start", args)
      default: break
      }
      return false
    }
    if !done { throw Issue.message("Stream interrupted") }
    return c
  }
}
