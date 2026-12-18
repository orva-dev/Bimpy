import SwiftUI
import UserNotifications

@MainActor final class Store: ObservableObject {
  @Published var data = Archive() { didSet { schedule() } }
  @Published var error = ""
  @Published var running: [UUID: Task<Void, Never>] = [:]
  @Published var checking: Set<UUID> = []
  func refreshQuota(_ c: Connection, quiet: Bool = false) {
    guard c.brand.agent, checking.insert(c.id).inserted else { return }
    Task {
      defer { checking.remove(c.id) }
      do {
        if c.brand == .codex {
          let result = try await Agent().codex(c, nil, "", { _ in }, quotaOnly: true)
          guard let index = data.accounts.firstIndex(where: { $0.id == c.id }),
            let quotas = result.quotas, !quotas.isEmpty
          else {
            if !quiet { error = tr("No quota reported. Refresh to check.") }
            return
          }
          data.accounts[index].quotas = quotas
          data.accounts[index].measured = result.measured
        } else {
          let report = try await Agent().agyUsage(c)
          guard let index = data.accounts.firstIndex(where: { $0.id == c.id }),
            let report, !report.isEmpty
          else {
            if !quiet { error = tr("No quota reported. Refresh to check.") }
            return
          }
          data.accounts[index].agentUsage = report
          data.accounts[index].measured = Date()
        }
      } catch { if !quiet { report(error) } }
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
    let chat = Chat(
      project: project, temporary: temporary,
      choice: choice(model)?.id ?? preferred?.id ?? data.recent.first(where: { choice($0) != nil })
        ?? choices.first?.id ?? "")
    data.chats.insert(chat, at: 0)
    return chat.id
  }
  func stop(_ id: UUID) { running.removeValue(forKey: id)?.cancel() }
  func send(_ id: UUID, _ selected: Choice, _ effort: String) {
    guard let i = data.chats.firstIndex(where: { $0.id == id }), running[id] == nil,
      choices.contains(selected)
    else { return }
    var chat = data.chats[i]
    guard !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !chat.files.isEmpty
    else { return }
    let project = data.projects.first { $0.id == chat.project }
    let user = Message(user: true, text: chat.draft, files: chat.files)
    if chat.title.isEmpty {
      chat.title = String(
        (chat.draft.isEmpty ? chat.files.first?.name ?? "" : chat.draft).prefix(52)
      ).replacingOccurrences(of: "\n", with: " ")
    }
    chat.messages.append(user)
    let instructions =
      ([project?.instructions ?? "", chat.summary]
      + (project?.files ?? []).map { $0.name + "\n" + $0.body }).filter { !$0.isEmpty }.joined(
        separator: "\n")
    let count = UsageCounter()
    let prompt = Prompt(
      history: chat.messages.filter { $0.user || !$0.text.isEmpty }, instructions: instructions,
      counter: count, mode: chat.agentMode ?? "")
    let answer = Message(
      user: false, text: "", brand: selected.account.brand, model: selected.model,
      source: selected.account.id)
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
        try await selected.account.brand.adapter.send(selected, prompt, effort) { part in
          guard !Task.isCancelled, let i = self.data.chats.firstIndex(where: { $0.id == id }),
            self.data.chats[i].messages.last?.id == answer.id
          else { return }
          self.data.chats[i].messages[self.data.chats[i].messages.count - 1].text += part
        }
        try Task.checkCancellation()
        if data.chats.first(where: { $0.id == id })?.messages.last?.text.isEmpty == true {
          throw Issue.message("Empty response")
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
      } catch { if !Task.isCancelled { report(error) } }
    }
  }
}
