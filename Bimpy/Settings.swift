import SwiftUI
import UserNotifications

struct Preferences: View {
  @ObservedObject var store: Store
  @AppStorage("lang") var lang = ""
  @AppStorage("prefer") var prefer = ""
  @AppStorage("confirm") var confirm = false
  @AppStorage("private") var privacy = true
  @AppStorage("notify") var notify = false
  @AppStorage("theme") var theme = ""
  @AppStorage("hotkey") var hotkey = 49
  @Environment(\.dismiss) var dismiss
  @Local var brand = Brand.codex
  @Local private var key = ""
  @Local private var name = ""
  @Local private var endpoint = ""
  @Local private var agyPath = Client.path(.agy)
  @Local private var copied = ""
  @Local private var problem = ""
  @Local private var job: Task<Void, Never>?
  @Local private var disconnecting: Connection?
  @Local private var addProvider = false
  @Local var page: Sheet = .settings
  @Local var filter = ""
  @Environment(\.colorScheme) var scheme
  @AppStorage("defaultModel") var defaultModel = ""
  @AppStorage("historyBytes") var historyBytes = 24000
  @AppStorage("tokenTarget") var tokenTarget = 32000
  @AppStorage("quotaAuto") var quotaAuto = true
  @AppStorage("sendCommand") var sendCommand = false
  var sections: [(Sheet, String, String)] {
    [
      (.settings, "General", "slider.horizontal.3"),
      (.connections, "Connections", "link"), (.models, "Models", "square.stack.3d.up"),
      (.contextSettings, "Context window", "text.alignleft"),
      (.privacySettings, isRussian ? "Доступ" : "Privacy", "hand.raised"),
      (.usage, "Usage", "gauge.with.dots.needle.67percent"),
    ]
  }
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        HStack {
          Mark(size: 19)
          Text("bimpy").font(.system(size: 20, weight: .semibold, design: .rounded)).tracking(-0.7)
        }.padding(.leading, 10).padding(.bottom, 22)
        ForEach(sections, id: \.0) { section in
          Button {
            page = section.0
            problem = ""
          } label: {
            HStack(spacing: 10) {
              Image(systemName: section.2).frame(width: 18)
              Text(tr(section.1)).lineLimit(1)
              Spacer()
            }.padding(.horizontal, 10).frame(height: 38).background(
              .primary.opacity(section.0 == page ? 0.075 : 0), in: .rect(cornerRadius: 10)
            ).contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
        Spacer()
        Button {
          page = .profile
        } label: {
          Label(tr("Profile"), systemImage: "chart.bar").frame(
            maxWidth: .infinity, alignment: .leading
          ).padding(10).background(
            .primary.opacity(page == .profile ? 0.075 : 0), in: .rect(cornerRadius: 8))
        }.buttonStyle(.plain)
      }.padding(.horizontal, 12).padding(.vertical, 22).frame(width: 216).background(
        scheme == .dark ? Color(0x1F1F1E) : Color(0xF2F0E9))
      Divider()
      VStack(spacing: 0) {
        HStack {
          Text(
            tr(sections.first { $0.0 == page }?.1 ?? (page == .profile ? "Profile" : "Settings"))
          ).font(.bimpyMedium)
          Spacer()
          Tool("xmark", "Close") { dismiss() }.keyboardShortcut(.cancelAction)
        }.padding(.horizontal, 24).frame(height: 58)
        Divider()
        if page == .models {
          models
        } else if page == .profile {
          ScrollView { Profile(store: store) }
        } else {
          Form {
            if page == .settings { general }
            if page == .connections { connections }
            if page == .contextSettings { contextSettings }
            if page == .privacySettings { privacySettings }
            if page == .usage { usage }
          }.formStyle(.grouped).scrollContentBackground(.hidden).id(page)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(
        scheme == .dark ? Color(0x262624) : Color(0xFAF9F5))
    }.font(.bimpy).frame(width: 840, height: 590).onDisappear { job?.cancel() }
      .confirmationDialog(
        isRussian ? "Отключить подключение?" : "Disconnect provider?",
        isPresented: Binding(
          get: { disconnecting != nil }, set: { if !$0 { disconnecting = nil } }),
        titleVisibility: .visible
      ) {
        Button(tr("Disconnect"), role: .destructive) {
          if let c = disconnecting {
            do {
              if c.brand.paid { try Vault.write("", c.id) }
              store.data.accounts.removeAll { $0.id == c.id }
              store.flush()
            } catch { problem = tr("Keychain unavailable") }
          }
          disconnecting = nil
        }
        Button(tr("Cancel"), role: .cancel) { disconnecting = nil }
      } message: {
        Text(disconnecting?.name ?? "")
      }
  }
  var models: some View {
    VStack(spacing: 12) {
      HStack {
        Text(isRussian ? "В меню выбора" : "In model picker").foregroundStyle(.secondary)
        Spacer()
        Text(String(store.choices.count) + " / " + String(store.data.all.count)).monospacedDigit()
      }
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(tr("Search models"), text: $filter).textFieldStyle(.plain)
      }.padding(10).background(.primary.opacity(0.055), in: .rect(cornerRadius: 10))
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 4) {
          if store.data.accounts.isEmpty {
            empty
          } else if !store.data.all.contains(where: { $0.matches(filter) }) {
            Text(tr("No models available"))
          }
          ForEach(store.data.accounts) { c in
            let list = c.options.filter { $0.matches(filter) }
            if !list.isEmpty {
              HStack {
                Logo(brand: c.brand, size: 16)
                Text(c.name).fontWeight(.medium)
                Spacer()
                Button(tr("Show all")) { store.visibility(list, true) }
                Button(tr("Hide all")) { store.visibility(list, false) }
              }.font(.bimpy).padding(.vertical, 8)
              ForEach(Array(list.enumerated()), id: \.element.id) { i, m in
                if c.brand == .agy && (i == 0 || list[i - 1].family != m.family) {
                  Text(m.family).font(.bimpyMedium).foregroundStyle(.secondary)
                    .padding(.top, i == 0 ? 2 : 8)
                    .padding(.bottom, 2)
                }
                HStack {
                  ModelLabel(item: m)
                  Spacer()
                  Toggle(
                    m.title,
                    isOn: Binding(
                      get: { store.data.hidden?.contains(m.id) != true },
                      set: { store.visibility([m], $0) })
                  ).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }.frame(height: 46)
              }
              Divider()
            }
          }
        }
      }
    }.padding(20)
  }
  var empty: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(tr("No models available")).foregroundStyle(.secondary)
      Button(tr("Add connection")) { page = .connections }
    }
  }
  func stamp(_ date: Date) -> String {
    let format = DateFormatter()
    format.locale = lang.isEmpty ? .current : Locale(identifier: lang)
    format.setLocalizedDateFormatFromTemplate("d MMM HHmm")
    return format.string(from: date)
  }
  @ViewBuilder var usage: some View {
    let agents = store.data.accounts.filter { $0.brand.agent }
    Toggle(isRussian ? "Обновлять каждые 5 минут" : "Refresh every 5 minutes", isOn: $quotaAuto)
    if agents.isEmpty {
      Section {
        Text(tr("Connect a subscription or agent to see reported limits.")).foregroundStyle(
          .secondary)
        Button(tr("Add connection")) { page = .connections }
      }
    }
    ForEach(agents) { c in
      Section {
        HStack {
          Logo(brand: c.brand)
          Text(c.name).fontWeight(.medium)
          Spacer()
          Button(tr("Refresh")) { store.refreshQuota(c) }.disabled(store.checking.contains(c.id))
        }
        if !c.info.isEmpty {
          Text(c.info.components(separatedBy: "\n").first ?? "").textSelection(.enabled)
        }
        ForEach(c.quotas ?? []) { q in
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              Text(q.duration)
              Spacer()
              Text("\(100-q.used)% " + tr("remaining")).monospacedDigit()
            }
            ProgressView(value: Double(100 - q.used), total: 100).tint(Color.clay)
            if let date = q.reset {
              Text(tr("Resets") + " " + stamp(date)).font(.bimpy).foregroundStyle(.secondary)
            }
          }.padding(.vertical, 6)
        }
        if let report = c.agentUsage, !report.isEmpty {
          let rows = parseAgyUsage(report)
          if rows.isEmpty { Text(report).textSelection(.enabled).font(.caption) }
          ForEach(rows) { row in
            VStack(alignment: .leading) {
              HStack {
                Text(row.group + " · " + row.label)
                Spacer()
                Text(row.percentLabel).monospacedDigit()
              }
              ProgressView(value: (row.fraction ?? Double(row.remaining) / 100) * 100, total: 100)
                .tint(Color.clay)
              if !row.reset.isEmpty { Text(row.reset).font(.caption).foregroundStyle(.secondary) }
            }
          }
        } else if c.quotas?.isEmpty != false {
          Text(tr("No quota reported. Refresh to check.")).foregroundStyle(.secondary)
        }
        if let issue = store.quotaErrors[c.id] {
          Text(issue).font(.caption).foregroundStyle(.secondary)
        }
        if let date = c.measured {
          Text(tr("Updated") + " " + stamp(date)).font(.bimpy).foregroundStyle(.secondary)
        }
      }
    }
    if job != nil { ProgressView().controlSize(.small) }
    if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
    Section(tr("Open in browser")) {
      Link(destination: URL(string: "https://chatgpt.com/codex/settings/usage")!) {
        HStack {
          Logo(brand: .codex, size: 18)
          Text("ChatGPT · Codex")
        }
      }
      Link(destination: URL(string: "https://gemini.google.com/app")!) {
        HStack {
          Logo(brand: .google, size: 18)
          Text("Gemini Apps")
        }
      }
      Link(destination: URL(string: "https://claude.ai/settings/usage")!) {
        HStack {
          Logo(brand: .claude, size: 18)
          Text("Claude")
        }
      }
    }
  }
  @ViewBuilder var general: some View {
    Section(isRussian ? "Интерфейс" : "Interface") {
      Picker(tr("Language"), selection: $lang) {
        Text(tr("System")).tag("")
        Text("English").tag("en")
        Text("Русский").tag("ru")
      }
      Picker(tr("Appearance"), selection: $theme) {
        Text(tr("System")).tag("")
        Text(tr("Light")).tag("light")
        Text(tr("Dark")).tag("dark")
      }
    }
    Section(isRussian ? "Чат" : "Chat") {
      Toggle(isRussian ? "Отправлять по ⌘ Return" : "Send with ⌘ Return", isOn: $sendCommand)
      Picker(isRussian ? "Модель по умолчанию" : "Default model", selection: $defaultModel) {
        Text(isRussian ? "Автоматически" : "Automatic").tag("")
        ForEach(store.choices) { m in Text(m.account.name + " · " + m.title).tag(m.id) }
      }
      Picker(tr("New chats"), selection: $prefer) {
        Text(tr("Last used")).tag("")
        Text(tr("Prefer local")).tag("local")
        Text(tr("Prefer subscriptions")).tag("subscription")
      }
      .disabled(store.choice(defaultModel) != nil)
      Picker(tr("Quick chat"), selection: $hotkey) {
        Text("⌥ Space").tag(49)
        Text("⌥ B").tag(11)
        Text("⌥ J").tag(38)
        Text(tr("Off")).tag(-1)
      }
      Toggle(tr("Notify when a reply is ready"), isOn: $notify).onChange(of: notify) {
        if notify {
          Task {
            notify =
              (try? await UNUserNotificationCenter.current().requestAuthorization(options: [
                .alert, .sound,
              ])) == true
          }
        }
      }
    }
  }
  @ViewBuilder var contextSettings: some View {
    Section(tr("Context window")) {
      Picker(
        isRussian ? "История и инструкции" : "History and instructions", selection: $historyBytes
      ) {
        ForEach([8000, 24000, 64000, 128000], id: \.self) { n in Text(n.formatted() + " B").tag(n) }
      }
      Picker(
        isRussian ? "Ориентир для счётчика токенов" : "Token meter target", selection: $tokenTarget
      ) {
        ForEach([8000, 32000, 64000, 128000, 200000, 1_000_000], id: \.self) { n in
          Text(n.formatted()).tag(n)
        }
      }
    }
    Text(
      isRussian
        ? "Бюджет истории ограничивает объём прошлых сообщений, навыков и файлов. Текущий запрос остаётся целиком. Счётчик показывает оценку текста, без стоимости изображений."
        : "The history budget limits past messages, skills and files. The current prompt is kept in full. The meter estimates text only."
    ).foregroundStyle(.secondary)
  }
  @ViewBuilder var privacySettings: some View {
    Section(isRussian ? "Конфиденциальность" : "Privacy") {
      Toggle(
        tr("Save explicit remember requests locally"),
        isOn: Binding(
          get: { store.data.explicitMemoryCapture == true },
          set: {
            store.data.explicitMemoryCapture = $0
            store.flush()
          }))
      Toggle(tr("Confirm paid API requests"), isOn: $confirm)
      Toggle(tr("Ask before sharing history with another connection"), isOn: $privacy)
      Text(tr("Automatic paid fallback is always off.")).foregroundStyle(.secondary)
    }
  }
  @ViewBuilder var connections: some View {
    if !store.data.accounts.isEmpty {
      Section(tr("Connected")) {
        ForEach(store.data.accounts) { c in
          DisclosureGroup {
            if !c.info.isEmpty {
              Text(c.info.components(separatedBy: "\n").first ?? "").textSelection(.enabled)
            }
            Button(tr("Manage models")) {
              filter = c.name
              page = .models
            }
            if c.brand.agent { Button(tr("Usage")) { page = .usage } }
            HStack {
              Button(tr("Refresh")) { connect(c, true) }
              Button(tr("Disconnect"), role: .destructive) {
                disconnecting = c
              }
            }.disabled(job != nil)
          } label: {
            HStack {
              Logo(brand: c.brand)
              Text(c.name)
              Spacer()
              Text(tr("Models") + " · " + String(c.models.count)).monospacedDigit().foregroundStyle(
                .secondary)
              Image(systemName: c.brand.symbol)
            }
          }
        }
      }
    }
    Section {
      if !addProvider && !store.data.accounts.isEmpty {
        Button {
          addProvider = true
        } label: {
          Label(tr("Add connection"), systemImage: "plus")
        }
      } else {
        Group {
          HStack {
            Logo(brand: brand)
            Picker(tr("Provider"), selection: $brand) {
              ForEach([Brand.codex, .apple, .open], id: \.self) { group in
                Section(
                  group == .codex
                    ? (isRussian ? "Подписки" : "Subscriptions")
                    : group == .apple ? (isRussian ? "На Mac" : "On Mac") : "API"
                ) {
                  ForEach(
                    Brand.allCases.filter {
                      group == .codex ? $0.agent : group == .apple ? $0.local : $0.paid
                    }
                  ) { b in
                    HStack {
                      Logo(brand: b, size: 16)
                      Text(b.title)
                    }.tag(b)
                  }
                }
              }
            }.onChange(of: brand) {
              key = ""
              endpoint = ""
              name = ""
              problem = ""
              copied = ""
              if brand == .agy { agyPath = Client.path(.agy) }
            }
          }
          TextField(tr("Name"), text: $name, prompt: Text(brand.rawValue))
          if brand == .custom {
            TextField(tr("Base URL"), text: $endpoint, prompt: Text("https://…/v1"))
          }
          if brand.paid {
            SecureField(tr("API key"), text: $key)
            Text(tr("API billing is separate from subscriptions.")).font(.bimpy).foregroundStyle(
              .secondary)
          }
          if brand == .codex {
            Text(tr("Uses the ChatGPT account in Codex. Sign in through your browser if prompted."))
              .foregroundStyle(.secondary)
          }
          if brand == .agy {
            antigravitySetup
          }
          if brand == .codex && Client.path(brand) == nil {
            Link(
              tr("Install the official CLI"),
              destination: URL(string: "https://developers.openai.com/codex/cli/")!)
          }
        }.disabled(job != nil)
        if !problem.isEmpty { Text(problem).foregroundStyle(.red).textSelection(.enabled) }
        HStack {
          if let job {
            ProgressView().controlSize(.small)
            Button(tr("Cancel")) {
              job.cancel()
              self.job = nil
            }
          } else {
            if !store.data.accounts.isEmpty {
              Button(tr("Cancel")) {
                addProvider = false
                key = ""
                name = ""
                endpoint = ""
                problem = ""
              }
            }
            Button(tr("Connect")) {
              let c = Connection(
                brand: brand, name: name.isEmpty ? brand.rawValue : name,
                url: brand == .custom ? endpoint : brand.url)
              connect(c, false)
            }.buttonStyle(.borderedProminent).disabled(
              (brand.paid && brand != .custom && key.isEmpty)
                || (brand == .codex && Client.path(brand) == nil)
                || (brand == .agy && agyPath == nil)
            )
          }
        }
      }
    } header: {
      if addProvider || store.data.accounts.isEmpty { Text(tr("Add connection")) }
    }
    if !problem.isEmpty && !addProvider && !store.data.accounts.isEmpty {
      Text(problem).foregroundStyle(.red)
    }
  }
  @ViewBuilder private var antigravitySetup: some View {
    VStack(alignment: .leading, spacing: 10) {
      if agyPath == nil {
        Text(tr("Antigravity CLI not installed")).font(.bimpyMedium)
        commandRow("curl -fsSL https://antigravity.google/cli/install.sh | bash")
        HStack {
          Link(
            tr("Install the official CLI"),
            destination: URL(string: "https://antigravity.google/docs/getting-started/?tab=cli")!)
          Spacer()
          Button(tr("Check installation")) { agyPath = Client.path(.agy) }
        }
      } else {
        Text(
          tr("Uses the Google account in Antigravity. Sign in through your browser if prompted.")
        )
        .foregroundStyle(.secondary)
      }
      Text(tr("Agent limits and extra credits are separate from Gemini Apps."))
        .foregroundStyle(.secondary)
    }
    .onAppear { agyPath = Client.path(.agy) }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      agyPath = Client.path(.agy)
    }
  }

  private func commandRow(_ command: String) -> some View {
    HStack(alignment: .top, spacing: 8) {
      Text(command).font(.bimpyMono).textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
      Button {
        copyText(command)
        copied = command
      } label: {
        Image(systemName: copied == command ? "checkmark" : "doc.on.doc")
          .frame(width: 26, height: 26)
      }.buttonStyle(.plain).help(tr("Copy")).accessibilityLabel(tr("Copy"))
    }.padding(10).background(.primary.opacity(0.055), in: .rect(cornerRadius: 8))
  }

  func connect(_ c: Connection, _ refresh: Bool) {
    problem = ""
    job = Task {
      defer { if !Task.isCancelled { job = nil } }
      do {
        let secret = refresh ? (c.brand.paid ? try Vault.read(c.id, allowInteraction: true) : "") : key
        let found = try await c.brand.adapter.discover(c, secret)
        try Task.checkCancellation()
        if refresh {
          if let i = store.data.accounts.firstIndex(where: { $0.id == c.id }) {
            store.data.accounts[i] = found
          }
        } else {
          if c.brand.paid && !secret.isEmpty { try Vault.write(secret, c.id) }
          store.data.accounts.append(found)
          addProvider = false
          key = ""
          name = ""
          for i in store.data.chats.indices where store.data.chats[i].choice.isEmpty {
            store.data.chats[i].choice = found.options.first?.id ?? ""
          }
        }
        store.flush()
      } catch {
        if !Task.isCancelled {
          if case Issue.message(let s) = error {
            problem = tr(s)
          } else {
            problem = tr("Connection failed") + " (\((error as NSError).code))"
          }
        }
      }
    }
  }
}
