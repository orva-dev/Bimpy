import SwiftUI

struct Conversation: View {
  @ObservedObject var store: Store
  @Binding var chat: Chat
  @Binding var sheet: Sheet?
  @Binding var picker: Bool
  @Binding var inspector: Attachment?
  let quick: Bool, toggle: () -> Void, branch: (Chat) -> Void
  var effort: String { chat.reasoning ?? "" }
  @Local var warning = ""
  @Local var targeted = false
  @Local var hovering: UUID?
  @Local var showPlusMenu = false
  @Local var showContextPopover = false
  @Local var hoveredPlusItem: String?
  @Local var hoveredChip: String?
  @AppStorage("profileName") var profileName = NSFullUserName()
  @Environment(\.accessibilityVoiceOverEnabled) var voiceOver
  @FocusState var typing: Bool
  @Environment(\.colorScheme) var scheme
  @Environment(\.accessibilityReduceMotion) var reduced
  var current: Choice? { store.choice(chat.choice) }
  var busy: Bool { store.running[chat.id] != nil }
  var body: some View {
    VStack(spacing: 0) {
      header
      if chat.messages.isEmpty {
        Spacer(minLength: 4)
        if !quick {
          ViewThatFits(in: .vertical) {
            welcome
            Mark(size: 30)
            EmptyView()
          }
        }
      } else {
        history
      }
      composer.padding(.horizontal, 24).padding(
        .bottom, quick ? 16 : (chat.messages.isEmpty ? 16 : 28)
      ).padding(.top, 12)
      if chat.messages.isEmpty && !quick {
        starterChips.padding(.horizontal, 24)
        if store.data.accounts.isEmpty {
          Button(tr("Add connection")) { sheet = .connections }.buttonStyle(.plain)
            .foregroundStyle(.secondary).padding(.top, 14)
        }
        Spacer(minLength: 0)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .onAppear {
      typing = true
      if store.retry == chat.id {
        store.retry = nil
        DispatchQueue.main.async { submit() }
      }
    }
    .onChange(of: chat.choice) {
      typing = true
      if let c = current {
        let normalized = c.effectiveEffort(chat.reasoning ?? "")
        chat.reasoning = normalized.isEmpty ? nil : normalized
      } else {
        chat.reasoning = nil
      }
    }
    .dropDestination(for: URL.self) { urls, _ in
      urls.forEach(attach)
      return !urls.isEmpty
    } isTargeted: {
      targeted = $0
    }
    .alert(
      tr("Confirm request"),
      isPresented: Binding(get: { !warning.isEmpty }, set: { if !$0 { warning = "" } })
    ) {
      Button(tr("Cancel"), role: .cancel) {}
      Button(tr("Send")) { if let current { store.send(chat.id, current, effort) } }
    } message: {
      Text(warning)
    }
  }
  var header: some View {
    HStack(spacing: 8) {
      if !quick { Tool("sidebar.left", "Toggle sidebar", toggle) }
      Text(chat.temporary ? tr("Temporary chat") : chat.label).fontWeight(.medium).lineLimit(1)
      Spacer()

      Menu {
        Button(tr("Context summary")) { sheet = .memory }
        Button(tr("Export Markdown")) { export() }
        Button(tr("Connections")) { sheet = .connections }
        Button(tr("New chat")) { branch(Chat(temporary: quick, choice: chat.choice)) }
      } label: {
        Image(systemName: "ellipsis").frame(width: 28, height: 30)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }.tint(.primary).padding(.horizontal, 20).frame(height: 48)
  }
  func greetingTitle(at now: Date) -> String {
    let cal = Calendar.current
    let hour = cal.component(.hour, from: now)
    let day = cal.ordinality(of: .day, in: .year, for: now) ?? 1
    let halfHour = hour * 2 + (cal.component(.minute, from: now) / 30)

    let ru = isRussian
    let pool: [String]
    switch hour {
    case 5..<12:
      pool =
        ru
        ? [
          "Доброе утро, {name}",
          "Кофе уже налит, {name}?",
          "С чего стартанём, {name}?",
          "Свежая голова, {name} - погнали",
          "Первая задача дня, {name}?",
          "Рано встал, {name} - уважение",
          "Утренний разгон, {name}",
        ]
        : [
          "Good morning, {name}",
          "Coffee ready, {name}?",
          "What are we kicking off, {name}?",
          "Fresh start, {name}",
          "First thing on the list, {name}?",
          "Up early, {name} - nice",
          "Morning momentum, {name}",
        ]
    case 12..<18:
      pool =
        ru
        ? [
          "Добрый день, {name}",
          "Что сегодня разбираем, {name}?",
          "В рабочем потоке, {name}?",
          "Давай добьём задачу, {name}",
          "Есть идея, {name}? Кидай сюда",
          "Погнали собирать, {name}",
          "На чём сфокусируемся, {name}?",
        ]
        : [
          "Good afternoon, {name}",
          "What are we tackling, {name}?",
          "In the zone, {name}?",
          "Let's ship something, {name}",
          "Got an idea, {name}? Drop it here",
          "What's next on deck, {name}?",
          "Time to build, {name}",
        ]
    case 18..<23:
      pool =
        ru
        ? [
          "Добрый вечер, {name}",
          "Ещё один рывок, {name}?",
          "Вечерняя смена, {name}?",
          "Доделываем дела, {name}?",
          "Спокойный вечерний фокус, {name}",
          "Идеи приходят к вечеру, {name}",
          "Что в планах на вечер, {name}?",
        ]
        : [
          "Good evening, {name}",
          "One more push, {name}?",
          "Evening shift, {name}?",
          "Wrapping things up, {name}?",
          "Quiet evening focus, {name}",
          "Best ideas hit late, {name}",
          "Evening plans, {name}?",
        ]
    default:
      pool =
        ru
        ? [
          "Ты теперь ночная сова, {name}?",
          "Не спится, {name}? Мне тоже",
          "Ночной режим, {name}",
          "Все спят, а мы работаем, {name}",
          "Поздний заход, {name} - по делу?",
          "В ночи думается чище, {name}",
          "Ночной штурм, {name}?",
        ]
        : [
          "Night owl mode, {name}?",
          "Still up, {name}? Same here",
          "Late night session, {name}",
          "Everyone's asleep, we're building, {name}",
          "Midnight spark, {name}?",
          "Quiet hours, sharp mind, {name}",
          "Burning the midnight oil, {name}?",
        ]
    }

    let seed = abs(chat.id.hashValue &+ day * 97 &+ halfHour * 13)
    let template = pool[seed % pool.count]

    let cleanName = (profileName.isEmpty ? NSFullUserName() : profileName)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let firstName = cleanName.split(separator: " ").first.map(String.init) ?? cleanName
    if firstName.isEmpty {
      return template
        .replacingOccurrences(of: ", {name}", with: "")
        .replacingOccurrences(of: "{name}", with: "")
        .trimmingCharacters(in: .whitespaces)
    }
    return template.replacingOccurrences(of: "{name}", with: firstName)
  }
  var welcome: some View {
    TimelineView(.periodic(from: .now, by: 1800)) { context in
      HStack(spacing: 14) {
        Mark(size: 32)
        Text(greetingTitle(at: context.date))
          .font(.system(size: 32, weight: .regular, design: .serif))
          .lineLimit(1)
          .minimumScaleFactor(0.72)
          .contentTransition(.opacity)
      }
    }.padding(.bottom, 22)
  }
  var starterChips: some View {
    let items: [(id: String, icon: String, title: String, prompt: String)] = [
      ("write", "pencil", "Draft", "Starter prompt write"),
      ("learn", "sparkles", "Breakdown", "Starter prompt learn"),
      ("code", "chevron.left.forwardslash.chevron.right", "Build", "Starter prompt code"),
      ("life", "list.bullet.clipboard", "Plan chip", "Starter prompt life"),
      ("choice", "bolt", "Spark", "Starter prompt choice"),
    ]
    return HStack(spacing: 8) {
      ForEach(items, id: \.id) { item in
        Button {
          chat.draft = tr(item.prompt)
          typing = true
        } label: {
          HStack(spacing: 7) {
            Image(systemName: item.icon).font(.system(size: 13))
            Text(tr(item.title)).font(.system(size: 13.5, weight: .regular)).lineLimit(1)
          }
          .padding(.horizontal, 13)
          .frame(height: 36)
          .background(
            .primary.opacity(hoveredChip == item.id ? 0.09 : 0.05), in: .rect(cornerRadius: 10)
          )
          .overlay {
            RoundedRectangle(cornerRadius: 10).stroke(.primary.opacity(0.06), lineWidth: 1)
          }
          .contentShape(Rectangle())
        }.buttonStyle(.plain)
          .onHover { over in
            if over { hoveredChip = item.id } else if hoveredChip == item.id { hoveredChip = nil }
          }
      }
    }.padding(.top, 2)
  }
  var selector: some View {
    Button {
      picker.toggle()
    } label: {
      HStack(spacing: 6) {
        if let c = current {
          Logo(c, size: 17)
          Text(c.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
          if c.levels.isEmpty {
            Image(systemName: "chevron.down").font(.system(size: 10)).foregroundStyle(.secondary)
          }
        } else {
          Text(tr("Choose model"))
          Image(systemName: "chevron.down").font(.system(size: 10)).foregroundStyle(.secondary)
        }
      }.contentTransition(.opacity).animation(reduced ? nil : .snappy, value: chat.choice).padding(
        .horizontal, 6
      ).frame(height: 32).contentShape(Rectangle())
    }.buttonStyle(.plain).help(tr("Switch model") + "  ⇧⌘M")
      .popover(isPresented: $picker, arrowEdge: .top) {
        ModelMenu(store: store, selected: $chat.choice, effort: $chat.reasoning) { page in
          sheet = page
        }
      }
  }
  func effortLabel(_ level: String) -> String {
    if level.isEmpty { return tr("Default") }
    return tr(level == "none" ? "None" : level)
  }
  func effortSelector(_ c: Choice) -> some View {
    let active = c.effectiveEffort(effort)
    let options = c.account.brand == .agy ? c.levels : ([""] + c.levels)
    return Menu {
      Text(tr("Effort"))
      ForEach(options, id: \.self) { v in
        Button {
          chat.reasoning = v.isEmpty ? nil : v
        } label: {
          let t = effortLabel(v)
          if active == v {
            Label(t, systemImage: "checkmark")
          } else {
            Text(t)
          }
        }
      }
    } label: {
      HStack(spacing: 5) {
        Text(effortLabel(active)).foregroundStyle(.secondary).lineLimit(1)
        Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: 12))
          .foregroundStyle(Color.clay)
        Image(systemName: "chevron.down").font(.system(size: 9)).foregroundStyle(.secondary)
      }.padding(.horizontal, 4).frame(height: 32).contentShape(Rectangle())
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(tr("Effort"))
  }
  var activeMode: String {
    let m = chat.agentMode ?? ""
    return ["auto", "plan", "accept-edits"].contains(m) ? m : "auto"
  }
  func modeTitle(_ mode: String) -> String {
    switch mode {
    case "plan": return tr("Plan")
    case "accept-edits": return tr("Accept edits")
    default: return tr("Auto")
    }
  }
  var modeSelector: some View {
    Menu {
      Text(tr("Mode"))
      ForEach(["auto", "plan", "accept-edits"], id: \.self) { mode in
        Button {
          chat.agentMode = mode
        } label: {
          if activeMode == mode {
            Label(modeTitle(mode), systemImage: "checkmark")
          } else {
            Text(modeTitle(mode))
          }
        }
      }
    } label: {
      HStack(spacing: 5) {
        Image(systemName: "shield").font(.system(size: 12))
        Text(modeTitle(activeMode)).font(.system(size: 13, weight: .medium)).lineLimit(1)
        Image(systemName: "chevron.down").font(.system(size: 9)).foregroundStyle(.secondary)
      }
      .padding(.horizontal, 12)
      .frame(height: 32)
      .background(Color.clay.opacity(scheme == .dark ? 0.12 : 0.045), in: Capsule())
      .overlay {
        Capsule().stroke(Color.clay.opacity(0.5), lineWidth: 1.2)
      }
      .contentShape(Capsule())
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(tr("Mode"))
  }
  func pasteFromClipboard() {
    if let img = NSImage(pasteboard: .general), let tiff = img.tiffRepresentation,
      let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    {
      chat.files.append(
        Attachment(name: "Clipboard.png", body: data.base64EncodedString(), image: true))
    } else if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
      chat.files.append(Attachment(name: "Clipboard.txt", body: text))
    } else {
      store.error = tr("Clipboard is empty")
    }
  }
  func plusRow(
    _ id: String, icon: String, color: Color, title: String, trailing: String? = nil,
    action: @escaping () -> Void
  ) -> some View {
    Button {
      showPlusMenu = false
      action()
    } label: {
      HStack(spacing: 11) {
        Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(color)
          .frame(width: 20)
        Text(title).font(.bimpy).foregroundStyle(color == .primary ? .primary : color)
        Spacer(minLength: 12)
        if let trailing {
          Text(trailing).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.clay)
        }
      }
      .padding(.horizontal, 10)
      .frame(height: 34)
      .background(
        .primary.opacity(hoveredPlusItem == id ? 0.06 : 0), in: .rect(cornerRadius: 8)
      )
      .contentShape(Rectangle())
    }.buttonStyle(.plain)
      .onHover { over in
        if over { hoveredPlusItem = id } else if hoveredPlusItem == id { hoveredPlusItem = nil }
      }
  }
  func addFiles() {
    let p = NSOpenPanel()
    p.allowsMultipleSelection = true
    p.begin { response in if response == .OK { p.urls.forEach(attach) } }
  }
  var additions: some View {
    Button {
      showPlusMenu.toggle()
    } label: {
      Image(systemName: "plus").font(.system(size: 15, weight: .regular))
        .frame(width: 30, height: 30).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(tr("Add"))
    .help(tr("Add"))
    .popover(isPresented: $showPlusMenu, arrowEdge: .top) {
      VStack(alignment: .leading, spacing: 2) {
        plusRow("files", icon: "paperclip", color: .blue, title: tr("Files")) { addFiles() }
        if !store.data.projects.isEmpty {
          Menu {
            Button(tr("None")) {
              chat.project = nil
              showPlusMenu = false
            }
            ForEach(store.data.projects) { p in
              Button {
                chat.project = p.id
                showPlusMenu = false
              } label: {
                Label(p.name, systemImage: p.id == chat.project ? "checkmark" : "folder")
              }
            }
          } label: {
            HStack(spacing: 11) {
              Image(systemName: "folder").font(.system(size: 14, weight: .medium))
                .foregroundStyle(.blue).frame(width: 20)
              Text(tr("Folder")).font(.bimpy).foregroundStyle(.blue)
              Spacer(minLength: 12)
              Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(
              .primary.opacity(hoveredPlusItem == "folder" ? 0.06 : 0), in: .rect(cornerRadius: 8)
            )
            .contentShape(Rectangle())
          }.menuStyle(.borderlessButton).menuIndicator(.hidden)
            .onHover { over in
              if over { hoveredPlusItem = "folder" }
              else if hoveredPlusItem == "folder" { hoveredPlusItem = nil }
            }
        }
        plusRow("screenshot", icon: "camera.viewfinder", color: .primary, title: tr("Screenshot")) {
          screenshot()
        }
        plusRow("clipboard", icon: "doc.on.clipboard", color: .green, title: tr("Clipboard")) {
          pasteFromClipboard()
        }
        plusRow("memory", icon: "bookmark", color: .primary, title: tr("Context summary")) {
          sheet = .memory
        }
        plusRow(
          "connections", icon: "link", color: .primary, title: tr("Connections"),
          trailing: tr("Configure")
        ) {
          sheet = .connections
        }
      }.padding(8).frame(width: 224)
    }
  }
  var contextRing: some View {
    let chars = chat.messages.reduce(0) { $0 + $1.text.count } + chat.draft.count
    let progress = min(1.0, max(0.08, Double(chars) / 60_000.0))
    return Button {
      showContextPopover.toggle()
    } label: {
      ZStack {
        Circle().stroke(.primary.opacity(0.14), lineWidth: 2)
        Circle()
          .trim(from: 0, to: progress)
          .stroke(.secondary.opacity(0.65), style: StrokeStyle(lineWidth: 2, lineCap: .round))
          .rotationEffect(.degrees(-90))
      }.frame(width: 15, height: 15).frame(width: 26, height: 26).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(tr("Context window"))
    .popover(isPresented: $showContextPopover, arrowEdge: .top) {
      ContextUsagePopover(store: store, chat: chat, current: current) {
        showContextPopover = false
        sheet = .memory
      }
    }
  }
  var composer: some View {
    let canSend = busy || !chat.draft.isEmpty || !chat.files.isEmpty
    return VStack(alignment: .leading, spacing: 10) {
      if !chat.files.isEmpty {
        ScrollView(.horizontal) {
          HStack {
            ForEach(chat.files) { f in
              HStack {
                file(f)
                Tool("xmark", "Remove") { chat.files.removeAll { $0.id == f.id } }
              }
            }
          }
        }
      }
      if let p = store.data.projects.first(where: { $0.id == chat.project }) {
        HStack(spacing: 5) {
          Image(systemName: "folder").font(.system(size: 11)).foregroundStyle(.blue)
          Text(p.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
          Button {
            chat.project = nil
          } label: {
            Image(systemName: "xmark").font(.system(size: 9)).foregroundStyle(.secondary)
          }.buttonStyle(.plain)
        }.padding(.horizontal, 9).padding(.vertical, 4).background(
          .primary.opacity(0.055), in: Capsule()
        ).padding(.horizontal, 4)
      }
      TextField(tr("Ask anything"), text: $chat.draft, axis: .vertical).textFieldStyle(.plain).font(
        .system(size: 15)
      ).lineLimit(1...7).focused($typing).padding(.horizontal, 6).padding(.top, 4).padding(
        .bottom, 6
      )
      .onKeyPress(.return, phases: .down) { key in
        if key.modifiers.contains(.shift) { return .ignored }
        submit()
        return .handled
      }
      HStack(spacing: 4) {
        additions
        Button {
          addFiles()
        } label: {
          Image(systemName: "arrow.down.to.line").font(.system(size: 14))
            .frame(width: 28, height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.secondary).help(tr("Add files or photos"))
        Button {
          sheet = .memory
        } label: {
          Image(systemName: "bookmark").font(.system(size: 14))
            .frame(width: 28, height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.secondary).help(tr("Context summary"))
        selector.layoutPriority(1)
        if let c = current, !c.levels.isEmpty {
          effortSelector(c)
        }
        Spacer(minLength: 4)
        if current?.account.brand == .agy {
          modeSelector
        }
        contextRing
        Tool("mic", "Dictate") {
          typing = true
          DispatchQueue.main.async {
            if !NSApp.sendAction(NSSelectorFromString("startDictation:"), to: nil, from: nil) {
              store.error = tr("Enable Dictation in Keyboard settings")
            }
          }
        }.foregroundStyle(.secondary)
        Button {
          if busy { store.stop(chat.id) } else { submit() }
        } label: {
          Image(systemName: busy ? "stop.fill" : "arrow.up").font(
            .system(size: 15, weight: .semibold)
          )
          .foregroundStyle(scheme == .dark ? Color.black : Color.white)
          .frame(width: 34, height: 34)
          .background(
            (scheme == .dark ? Color.white : Color(0x141414)).opacity(canSend ? 1 : 0.35),
            in: Circle())
        }.buttonStyle(.plain).keyboardShortcut(.return, modifiers: .command).accessibilityLabel(
          tr(busy ? "Stop" : "Send")
        ).disabled(!canSend)
      }
    }.tint(.primary).padding(.horizontal, 14).padding(.vertical, 12).background(
      scheme == .dark ? Color(0x2E2E2C) : .white, in: .rect(cornerRadius: 24)
    )
    .overlay {
      RoundedRectangle(cornerRadius: 24).stroke(
        targeted
          ? Color.clay : Color.clay.opacity(typing ? 0.55 : (scheme == .dark ? 0.28 : 0.36)),
        lineWidth: targeted ? 2 : 1.25)
    }
    .shadow(color: Color.clay.opacity(typing ? 0.14 : 0.06), radius: 10, y: 2)
    .shadow(color: .black.opacity(scheme == .dark ? 0.22 : 0.045), radius: 10, y: 4)
    .frame(maxWidth: 760)
  }
  var history: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 12) {
          ForEach(chat.messages) { m in message(m) }
          Color.clear.frame(height: 1).id("end")
        }.padding(24).frame(maxWidth: 796).frame(maxWidth: .infinity)
      }.defaultScrollAnchor(.bottom, for: .initialOffset).onChange(of: chat.messages.last?.text) {
        proxy.scrollTo("end", anchor: .bottom)
      }
    }
  }
  func file(_ f: Attachment) -> some View {
    Button {
      inspector = f
    } label: {
      HStack {
        if let image = f.preview {
          Image(nsImage: image).resizable().scaledToFit().frame(height: 42)
        } else {
          Image(systemName: "doc.text")
        }
        Text(f.name).lineLimit(1)
      }.padding(8).background(.primary.opacity(0.05), in: .rect(cornerRadius: 10))
    }.buttonStyle(.plain)
  }
  func message(_ m: Message) -> some View {
    VStack(alignment: m.user ? .trailing : .leading, spacing: 6) {
      ForEach(m.files) { f in file(f) }
      if m.user {
        Text(m.text).textSelection(.enabled).font(.bimpy).lineSpacing(3).padding(.horizontal, 14)
          .padding(.vertical, 10).background(
            .primary.opacity(0.06), in: .rect(cornerRadius: 16))
      } else if m.text.isEmpty {
        Text(tr(busy ? "Thinking…" : "No reply")).foregroundStyle(.secondary)
      } else {
        MarkdownBody(text: m.text, open: { inspector = $0 })
      }
      HStack(spacing: 2) {
        Tool("doc.on.doc", "Copy") { copyText(m.text) }
        Tool("arrow.triangle.branch", "Branch") { fork(m, false) }
        if m.user {
          Tool("pencil", "Edit in new chat") { fork(m, true) }
        } else {
          Tool("arrow.clockwise", "Regenerate in new chat") { fork(m, true, retry: true) }
          Tool("sidebar.right", "Open document") {
            inspector = Attachment(id: m.id, name: m.model + ".md", body: m.text)
          }
        }
      }.foregroundStyle(.secondary)
        .opacity(
          voiceOver || hovering == m.id || (!m.user && m.id == chat.messages.last?.id) ? 1 : 0
        )
        .animation(reduced ? nil : .easeOut(duration: 0.13), value: hovering)
    }.font(.bimpy).frame(maxWidth: .infinity, alignment: m.user ? .trailing : .leading)
      .contentShape(Rectangle()).onHover { over in
        if over { hovering = m.id } else if hovering == m.id { hovering = nil }
      }
  }
  func fork(_ m: Message, _ edit: Bool, retry: Bool = false) {
    guard let index = chat.messages.firstIndex(where: { $0.id == m.id }) else { return }
    var next = chat
    next.id = UUID()
    next.date = Date()
    next.pinned = false
    next.draft = ""
    next.files = []
    if edit, let i = chat.messages[...index].lastIndex(where: { $0.user }) {
      next.draft = chat.messages[i].text
      next.files = chat.messages[i].files
      next.messages = Array(chat.messages.prefix(i))
    } else {
      next.messages = Array(chat.messages.prefix(index + 1))
    }
    if retry { store.retry = next.id }
    branch(next)
  }
  func submit() {
    guard !busy else { return }
    guard let c = current else {
      if store.data.accounts.isEmpty {
        sheet = .connections
      } else if store.choices.isEmpty {
        sheet = .models
      } else {
        picker = true
      }
      return
    }
    if (c.account.brand.agent || c.account.brand == .apple)
      && (chat.files.contains { $0.image }
        || chat.messages.contains { $0.files.contains { $0.image } })
    {
      store.error = tr("Text only")
      return
    }
    let defaults = UserDefaults.standard
    var lines = [String]()
    if c.account.brand.paid && defaults.object(forKey: "confirm") as? Bool != false {
      lines.append(tr("This API request may incur charges."))
    }
    if ((!chat.messages.isEmpty && !chat.messages.contains { $0.source == c.account.id })
      || chat.messages.contains(where: { $0.source != nil && $0.source != c.account.id })
      || chat.project != nil) && defaults.object(forKey: "private") as? Bool != false
    {
      lines.append(tr("Share history, attachments and project context with this connection?"))
    }
    if lines.isEmpty {
      store.send(chat.id, c, effort)
    } else {
      warning = ([c.account.name + " · " + c.model] + lines).joined(separator: "\n\n")
    }
  }
  func attach(_ url: URL) {
    do { chat.files.append(try Attachment.load(url)) } catch { store.report(error) }
  }
  func screenshot() {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".png")
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-i", url.path]
    p.terminationHandler = { _ in
      DispatchQueue.main.async {
        if FileManager.default.fileExists(atPath: url.path) {
          attach(url)
          try? FileManager.default.removeItem(at: url)
        }
      }
    }
    do { try p.run() } catch { store.report(error) }
  }
  func export() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "Bimpy.md"
    if panel.runModal() == .OK, let url = panel.url {
      let text = chat.messages.map {
        "## " + ($0.user ? tr("You") : $0.model) + "\n\n" + $0.content
      }.joined(separator: "\n\n")
      do { try text.write(to: url, atomically: true, encoding: .utf8) } catch {
        store.report(error)
      }
    }
  }
}
