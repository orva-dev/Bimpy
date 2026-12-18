import SwiftUI
import UserNotifications

@MainActor final class Store: ObservableObject {
  @Published var data = Archive() { didSet { schedule() } }
  @Published var error = ""
  @Published var running: [UUID: Task<Void, Never>] = [:]
  @Published var checking: Set<UUID> = []
  @Published var quotaErrors: [UUID: String] = [:]
  func refreshQuota(_ c: Connection, quiet: Bool = false) {
    guard c.brand.agent, checking.insert(c.id).inserted else { return }
    Task {
      quotaErrors[c.id] = nil
      defer { checking.remove(c.id) }
      do {
        if c.brand == .codex {
          let result = try await Agent().codex(c, nil, "", { _ in }, quotaOnly: true)
          guard let index = data.accounts.firstIndex(where: { $0.id == c.id }),
            let quotas = result.quotas, !quotas.isEmpty
          else {
            quotaErrors[c.id] = tr("No quota reported. Refresh to check.")
            if !quiet { error = tr("No quota reported. Refresh to check.") }
            return
          }
          data.accounts[index].quotas = quotas
          data.accounts[index].measured = result.measured
        } else {
          let report = try await Agent().agyUsage(c)
          guard let index = data.accounts.firstIndex(where: { $0.id == c.id }),
            let report, !parseAgyUsage(report).isEmpty
          else {
            quotaErrors[c.id] = tr("No quota reported. Refresh to check.")
            if !quiet { error = tr("No quota reported. Refresh to check.") }
            return
          }
          data.accounts[index].agentUsage = report
          data.accounts[index].measured = Date()
        }
      } catch {
        quotaErrors[c.id] =
          (isRussian
            ? "Не удалось обновить лимиты CLI. Проверьте подключение."
            : "CLI quota refresh failed. Check connection.")
        if !quiet { report(error) }
      }
    }
  }
  var retry: UUID?
  private var db: Database?
  private var pending: Task<Void, Never>?
  init() {
    do {
      let dir = URL.applicationSupportDirectory.appendingPathComponent("studio.orva.Bimpy")
      try FileManager.default.createDirectory(
        at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      let database = try Database(dir.appendingPathComponent("history.sqlite").path)
      data = try database.load()
      db = database
    } catch { report(error) }
    if data.chats.isEmpty { data.chats = [Chat()] }
  }
  func schedule() {
    pending?.cancel()
    pending = Task { [weak self] in
      do {
        try await Task.sleep(for: .milliseconds(350))
        self?.flush()
      } catch {}
    }
  }
  func flush() { do { try db?.save(data) } catch { report(error) } }
  func report(_ e: Error) {
    if case Issue.message(let key) = e {
      error = tr(key)
    } else if let url = e as? URLError {
      error = tr("Connection failed") + " (\(url.errorCode))"
    } else {
      error = tr("Operation failed") + " (\((e as NSError).code))"
    }
  }
  var choices: [Choice] { data.visible }
  func visibility(_ models: [Choice], _ visible: Bool) {
    var hidden = data.hidden ?? []
    let ids = models.map(\.id)
    if visible { hidden.subtract(ids) } else { hidden.formUnion(ids) }
    data.hidden = hidden
    flush()
  }
  func choice(_ id: String) -> Choice? { choices.first { $0.id == id } }
  func new(_ project: UUID? = nil, temporary: Bool = false) -> UUID {
    let pref = UserDefaults.standard.string(forKey: "prefer")
    let preferred = choices.first {
      pref == "local"
        ? $0.account.brand.local : pref == "subscription" && $0.account.brand.agent
    }
    let model = data.projects.first { $0.id == project }?.model ?? ""
    let fixed = choice(UserDefaults.standard.string(forKey: "defaultModel") ?? "")
    let chat = Chat(
      project: project, temporary: temporary,
      choice: choice(model)?.id ?? fixed?.id ?? preferred?.id ?? data.recent.first(where: {
        choice($0) != nil
      })
        ?? choices.first?.id ?? "")
    data.chats.insert(chat, at: 0)
    return chat.id
  }
  func stop(_ id: UUID) { running.removeValue(forKey: id)?.cancel() }
  func contextPlan(_ chat: Chat, for selected: Choice?, excluding: Set<String>) -> ContextPlan {
    let project = data.projects.first { $0.id == chat.project }
    let brand = selected?.account.brand
    return ContextPlan.make(
      chat: chat, project: project, excluding: excluding,
      textOnly: brand?.agent == true || brand == .apple,
      earlierTextBudget: UserDefaults.standard.object(forKey: "historyBytes") as? Int ?? 24000,
      memories: data.memories ?? [],
      skills: data.skills ?? [], siblings: data.chats)
  }
  var imageChoices: [Choice] {
    data.accounts.flatMap { c -> [Choice] in
      if c.brand == .google {
        return ["gemini-3.1-flash-image", "gemini-3-pro-image"].map {
          Choice(account: c, model: $0)
        }
      }
      if c.brand == .open { return [Choice(account: c, model: "gpt-image-1.5")] }
      if c.brand.agent { return c.options.filter { data.hidden?.contains($0.id) != true } }
      return []
    }
  }
  func send(
    _ id: UUID, _ selected: Choice, _ effort: String, excluding: Set<String>, image: Bool = false, snapshot: CouncilSnapshot? = nil
  ) {
    guard let i = data.chats.firstIndex(where: { $0.id == id }), running[id] == nil,
      image ? imageChoices.contains(selected) : choices.contains(selected)
    else { return }
    var chat = data.chats[i]
    guard !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !chat.files.isEmpty
    else { return }
    let plan = snapshot == nil ? contextPlan(chat, for: selected, excluding: excluding) : nil
    let history = snapshot?.history ?? plan?.history ?? []
    let instructions = snapshot?.instructions ?? plan?.instructions ?? ""
    if (selected.account.brand.agent || selected.account.brand == .apple
      || (image && selected.account.brand == .open))
      && chat.files.contains(where: \.image)
    {
      error = tr("Text only")
      return
    }
    if chat.title.isEmpty {
      chat.title = String(
        (chat.draft.isEmpty ? chat.files.first?.name ?? "" : chat.draft).prefix(52)
      ).replacingOccurrences(of: "\n", with: " ")
    }
    chat.digest = ConversationDigest.extract(from: chat.messages, previous: chat.digest)
    if let user = history.last {
      chat.messages.append(user)
      let project = data.projects.first { $0.id == chat.project }
      if data.explicitMemoryCapture == true, project?.memoryEnabled != false,
        let record = MemoryCapture.candidate(from: user, chat: chat)
      {
        let memories = data.memories ?? []
        if !memories.contains(where: {
          $0.projectID == record.projectID
            && MemoryRecord.normalized($0.text) == MemoryRecord.normalized(record.text)
        }) {
          data.memories = memories + [record]
        }
      }
    }
    let count = UsageCounter()
    let prompt = Prompt(
      history: history, instructions: instructions,
      counter: count, mode: chat.agentMode ?? "")
    let answer = Message(
      user: false, text: "", brand: selected.account.brand, model: selected.model,
      source: selected.account.id, incomplete: true)
    chat.messages.append(answer)
    chat.draft = ""
    chat.files = []
    chat.date = Date()
    data.chats[i] = chat
    if !chat.temporary {
      data.recent = Array(([selected.id] + data.recent.filter { $0 != selected.id }).prefix(6))
    }
    running[id] = Task {
      defer {
        if !Task.isCancelled { running[id] = nil }
        flush()
      }
      do {
        if image {
          let bytes = try await Media.generateImage(selected, prompt: prompt)
          try Task.checkCancellation()
          guard bytes.count <= 30_000_000, let nsImage = NSImage(data: bytes),
            let tiff = nsImage.tiffRepresentation,
            let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]),
            png.count <= 40_000_000
          else { throw Issue.message("Invalid image") }
          guard let i = data.chats.firstIndex(where: { $0.id == id }),
            data.chats[i].messages.last?.id == answer.id
          else { return }
          data.chats[i].messages[data.chats[i].messages.count - 1].files = [
            Attachment(name: "Bimpy.png", body: png.base64EncodedString(), image: true)
          ]
        } else {
          try await selected.account.brand.adapter.send(selected, prompt, effort) { part in
            guard !Task.isCancelled, let i = self.data.chats.firstIndex(where: { $0.id == id }),
              self.data.chats[i].messages.last?.id == answer.id
            else { return }
            self.data.chats[i].messages[self.data.chats[i].messages.count - 1].text += part
          }
        }
        try Task.checkCancellation()
        if let result = data.chats.first(where: { $0.id == id })?.messages.last,
          result.text.isEmpty && result.files.isEmpty
        {
          throw Issue.message("Empty response")
        }
        if let index = data.chats.firstIndex(where: { $0.id == id }),
          let turn = data.chats[index].messages.firstIndex(where: { $0.id == answer.id }) {
          data.chats[index].messages[turn].incomplete = false
          data.chats[index].date = Date()
        }
        if selected.account.brand.agent { refreshQuota(selected.account, quiet: true) }
        if !chat.temporary { data.record(Date(), tokens: count.total) }
        if !NSApp.isActive && UserDefaults.standard.bool(forKey: "notify") {
          let n = UNMutableNotificationContent()
          n.title = "bimpy"
          n.body = tr("Reply ready")
          try? await UNUserNotificationCenter.current().add(
            .init(identifier: answer.id.uuidString, content: n, trigger: nil))
        }
      } catch {
        if !Task.isCancelled, let i = data.chats.firstIndex(where: { $0.id == id }),
          data.chats[i].messages.last?.id == answer.id
        {
          let message: String
          if case Issue.message(let key) = error {
            message = tr(key)
          } else {
            message = tr("Connection failed")
          }
          data.chats[i].messages[data.chats[i].messages.count - 1].text = message
        }
      }
    }
  }
}
