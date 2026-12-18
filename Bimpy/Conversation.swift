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
  @AppStorage("sendCommand") var sendCommand = false
  @Local var showContextPopover = false
  @Local var outputMode: Bool? = nil
  @Local var hoveredChip: String?
  @Environment(\.accessibilityVoiceOverEnabled) var voiceOver
  @Local private var showsContext = false
  @Local private var showsHandoff = false
  @Local private var showsTeam = false
  @Local private var showsCouncil = false
  @Local private var followsLatest = true
  @Local private var contextOmissions: Set<String> = []
  @FocusState var typing: Bool
  @Environment(\.colorScheme) var scheme
  @Environment(\.accessibilityReduceMotion) var reduced
  var media: Bool { chat.mediaMode == "image" }
  var current: Choice? {
    media
      ? (store.imageChoices.first { $0.id == chat.choice } ?? store.imageChoices.first)
      : store.choice(chat.choice)
  }
  var wantsImage: Bool { media || (outputMode ?? Media.isImageRequest(chat.draft)) }
  var recipient: Choice? {
    guard let current else { return nil }
    return wantsImage ? Media.imageChoice(current) : current
  }
  func sendNow() {
    if let c = recipient {
      store.send(chat.id, c, effort, excluding: contextOmissions, image: wantsImage)
      outputMode = nil
    }
  }
  var busy: Bool { store.running[chat.id] != nil }
  var body: some View {
    VStack(spacing: 0) {
      header
      if chat.messages.isEmpty {
        Spacer(minLength: 0)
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
        if !media { starterChips.padding(.horizontal, 24) }
        if store.data.accounts.isEmpty {
          Button(tr("Add connection")) { sheet = .connections }.buttonStyle(.plain)
            .foregroundStyle(.secondary).padding(.top, 14)
        }
        Spacer(minLength: 0)
        Color.clear.frame(height: 48)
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
    .onChange(of: chat.id) { contextOmissions = [] }
    .sheet(isPresented: $showsContext) { contextInspector }
    .sheet(isPresented: $showsTeam) {
      TeamLaunch(store: store, source: chat,
        snapshot: CouncilSnapshot(store.contextPlan(chat, for: nil, excluding: contextOmissions)))
    }
    .sheet(isPresented: $showsCouncil) {
      CouncilView(
        choices: store.choices,
        plan: store.contextPlan(chat, for: nil, excluding: contextOmissions),
        selectedModelID: chat.choice)
    }
    .sheet(isPresented: $showsHandoff) {
      let project = store.data.projects.first { $0.id == chat.project }
      ModelHandoffView(
        source: chat, choices: store.choices,
        openBranch: branch, text: HandoffPackage.draft(from: chat, project: project))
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
      Button(tr("Send")) {
        sendNow()
      }
    } message: {
      Text(warning)
    }
  }
  var header: some View {
    HStack(spacing: 8) {
      if !quick { Tool("sidebar.left", "Toggle sidebar", toggle) }
      Text(
        media && chat.title.isEmpty
          ? (isRussian ? "Медиастудия" : "Studio")
          : chat.temporary ? tr("Temporary chat") : chat.label
      ).fontWeight(.medium).lineLimit(1)
      Spacer()

      Menu {
        Button(tr("Context Inspector")) { showsContext = true }
        Button(tr("Memory Center")) { sheet = .memoryCenter }
        Button(tr("Skills Library")) { sheet = .skills }
        if chat.project != nil && !chat.temporary {
          Button(isRussian ? "Команда проекта" : "Project team") { showsTeam = true }
            .disabled(busy || chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        Button(tr("Council Mode")) { showsCouncil = true }
          .disabled(chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
        Button(tr("Model Handoff")) { showsHandoff = true }
          .disabled(chat.messages.isEmpty || store.choices.isEmpty || busy)

        Button(tr("Export Markdown")) { export() }
        Button(tr("Connections")) { sheet = .connections }
        Button(tr("New chat")) {
          branch(Chat(project: quick ? nil : chat.project, temporary: quick, choice: chat.choice, mediaMode: chat.mediaMode))
        }
        if media { Button(isRussian ? "Генерация видео" : "Generate video") { sheet = .studio } }
      } label: {
        Image(systemName: "ellipsis").frame(width: 28, height: 30)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }.tint(.primary).padding(.horizontal, 20).frame(height: 48)
  }
  var welcome: some View {
    HStack(spacing: 12) {
      if media {
        Image(systemName: "photo.on.rectangle.angled").font(.system(size: 30)).foregroundStyle(
          Color.clay)
      } else {
        Mark(size: 32)
      }
      Text(
        media
          ? (isRussian ? "Что создадим?" : "What shall we create?")
          : (isRussian ? "С чего начнём?" : "Where shall we start?")
      )
      .font(.system(size: 32, design: .serif)).lineLimit(1).minimumScaleFactor(0.7)
    }.padding(.bottom, 12)
  }
  var starterChips: some View {
    let items: [(id: String, icon: String, title: String, prompt: String)] = [
      ("write", "pencil", "Draft", "Starter prompt write"),
      ("learn", "sparkles", "Breakdown", "Starter prompt learn"),
      ("code", "chevron.left.forwardslash.chevron.right", "Build", "Starter prompt code"),
      ("life", "list.bullet.clipboard", "Plan chip", "Starter prompt life"),
      ("choice", "bolt", "Spark", "Starter prompt choice"),
    ]
    return ViewThatFits(in: .horizontal) {
      starterButtons(items)
      starterButtons(Array(items.prefix(3)))
      starterButtons(Array(items.prefix(2)))
    }
  }
  func starterButtons(_ items: [(id: String, icon: String, title: String, prompt: String)])
    -> some View
  {
    HStack(spacing: 8) {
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
    }.fixedSize().padding(.top, 2)
  }
  @ViewBuilder var selector: some View {
    if media {
      Menu {
        ForEach(store.imageChoices) { c in
          Button {
            chat.choice = c.id
          } label: {
            Label(
              c.account.name + " · " + c.title,
              systemImage: c.id == current?.id ? "checkmark" : "photo")
          }
        }
        Divider()
        Button(tr("Add connection")) { sheet = .connections }
      } label: {
        HStack(spacing: 6) {
          if let current {
            Logo(current, size: 16)
            Text(current.title).lineLimit(1)
          } else {
            Text(tr("Choose model"))
          }
          Image(systemName: "chevron.down").font(.caption2)
        }.frame(height: 34)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    } else {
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
        }.contentTransition(.opacity).animation(reduced ? nil : .snappy, value: chat.choice)
          .padding(
            .horizontal, 6
          ).frame(height: 32).contentShape(Rectangle())
      }.buttonStyle(.plain).help(tr("Switch model") + "  ⇧⌘M")
        .popover(isPresented: $picker, arrowEdge: .top) {
          ModelMenu(store: store, selected: $chat.choice, effort: $chat.reasoning) { page in
            sheet = page
          }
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
  func addFiles() {
    let p = NSOpenPanel()
    p.allowsMultipleSelection = true
    p.begin { response in if response == .OK { p.urls.forEach(attach) } }
  }
  var additions: some View {
    Menu {
      if !media {
        Button {
          outputMode = true
          typing = true
        } label: {
          Label(isRussian ? "Создать изображение" : "Generate image", systemImage: "photo")
        }
        Button {
          outputMode = false
          typing = true
        } label: {
          Label(isRussian ? "Ответ текстом" : "Text reply", systemImage: "text.bubble")
        }
        Divider()
      }
      Button {
        addFiles()
      } label: {
        Label(tr("Files"), systemImage: "paperclip")
      }
      Button {
        screenshot()
      } label: {
        Label(tr("Screenshot"), systemImage: "camera.viewfinder")
      }
      Button {
        pasteFromClipboard()
      } label: {
        Label(tr("Clipboard"), systemImage: "doc.on.clipboard")
      }
      Divider()
      if !store.data.projects.isEmpty {
        Menu(tr("Folder")) {
          Button(tr("None")) { chat.project = nil }
          ForEach(store.data.projects) { p in
            Button((chat.project == p.id ? "✓ " : "") + p.name) { chat.project = p.id }
          }
        }
      }
      Button {
        sheet = .skills
      } label: {
        Label(tr("Skills Library"), systemImage: "square.stack")
      }
      Button {
        branch(Chat(choice: store.imageChoices.first?.id ?? "", mediaMode: "image"))
      } label: {
        Label(isRussian ? "Медиастудия" : "Studio", systemImage: "photo")
      }
      Divider()
      Button {
        sheet = .connections
      } label: {
        Label(tr("Connections"), systemImage: "link")
      }
    } label: {
      Image(systemName: "plus").frame(width: 32, height: 32)
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(tr("Add"))
  }
  @AppStorage("tokenTarget") var tokenTarget = 32000
  var contextRing: some View {
    Button {
      showContextPopover.toggle()
    } label: {
      let plan = store.contextPlan(chat, for: current, excluding: contextOmissions)
      HStack(spacing: 5) {
        GaugeRing(
          fraction: Double(plan.approximateTextTokens) / Double(max(1, tokenTarget)), size: 16)
        Text("≈" + plan.approximateTextTokens.formatted()).font(.caption.monospacedDigit())
      }.frame(height: 32).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(tr("Context window"))
    .help(tr("Context window"))
    .popover(isPresented: $showContextPopover, arrowEdge: .top) {
      ContextUsagePopover(
        store: store, plan: store.contextPlan(chat, for: current, excluding: contextOmissions),
        openInspector: {
          showContextPopover = false
          DispatchQueue.main.async { showsContext = true }
        },
        openMemory: {
          showContextPopover = false
          DispatchQueue.main.async { sheet = .memoryCenter }
        })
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
          if p.sharedContext == true && p.memoryEnabled != false && !chat.temporary {
            Image(systemName: "person.2").help(isRussian ? "Общий контекст проекта" : "Shared project context")
          }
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
      TextField(
        media ? (isRussian ? "Опишите изображение…" : "Describe an image…") : tr("Ask anything"),
        text: $chat.draft, axis: .vertical
      ).textFieldStyle(.plain).font(
        .system(size: 15)
      ).lineLimit(1...7).focused($typing).padding(.horizontal, 6).padding(.top, 4).padding(
        .bottom, 6
      )
      .onKeyPress(.return, phases: .down) { key in
        if (sendCommand && !key.modifiers.contains(.command)) || key.modifiers.contains(.shift) {
          return .ignored
        }
        submit()
        return .handled
      }
      HStack(spacing: 4) {
        additions
        selector.layoutPriority(1)
        if !media, let c = current, !c.levels.isEmpty {
          effortSelector(c)
        }
        Spacer(minLength: 4)
        if !media, current?.account.brand == .agy {
          modeSelector
        }
        if wantsImage {
          Label(isRussian ? "Изображение" : "Image", systemImage: "photo").font(.caption)
            .foregroundStyle(Color.clay)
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
          ? Color.clay : Color.primary.opacity(typing ? 0.18 : 0.09),
        lineWidth: targeted ? 2 : 1.25)
    }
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
      }
      .defaultScrollAnchor(.bottom, for: .initialOffset)
      .onScrollGeometryChange(for: Bool.self) { geometry in
        geometry.contentSize.height + geometry.contentInsets.bottom - geometry.visibleRect.maxY
          < 120
      } action: { _, nearBottom in
        followsLatest = nearBottom
      }
      .onChange(of: chat.messages.last.map { $0.text + String($0.files.count) }) {
        if followsLatest { proxy.scrollTo("end", anchor: .bottom) }
      }
      .overlay(alignment: .bottomTrailing) {
        if !followsLatest {
          Button {
            proxy.scrollTo("end", anchor: .bottom)
            followsLatest = true
          } label: {
            Label(tr("Jump to latest"), systemImage: "arrow.down")
          }
          .padding(12)
        }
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
      if !m.user, let model = m.brand {
        HStack(spacing: 6) {
          Logo(brand: model, size: 16)
          Text(m.model).font(.caption).foregroundStyle(.secondary)
        }
      }
      ForEach(m.files) { f in
        if !m.user, let image = f.preview {
          VStack(alignment: .leading, spacing: 8) {
            Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 560, maxHeight: 480)
              .clipShape(.rect(cornerRadius: 12))
              .onTapGesture { inspector = f }
            HStack {
              Button {
                inspector = f
              } label: {
                Label(
                  isRussian ? "Открыть" : "Open", systemImage: "arrow.up.left.and.arrow.down.right")
              }
              Button {
                saveImage(f)
              } label: {
                Label(isRussian ? "Сохранить" : "Save", systemImage: "square.and.arrow.down")
              }
              if media && current?.account.brand == .google {
                Button {
                  chat.files.append(f)
                  typing = true
                } label: {
                  Label(isRussian ? "Как референс" : "Use as reference", systemImage: "plus")
                }
              }
            }.buttonStyle(.borderless).foregroundStyle(.secondary)
          }
        } else {
          file(f)
        }
      }
      if m.user {
        Text(m.text).textSelection(.enabled).font(.bimpy).lineSpacing(3).padding(.horizontal, 14)
          .padding(.vertical, 10).background(
            .primary.opacity(0.06), in: .rect(cornerRadius: 16))
      } else if m.text.isEmpty {
        if m.files.isEmpty {
          HStack {
            if busy { ProgressView().controlSize(.small) }
            Text(
              busy
                && (media
                  || chat.messages.dropLast().last.map { Media.isImageRequest($0.text) } == true)
                ? (isRussian ? "Создаю изображение…" : "Creating image…")
                : tr(busy ? "Thinking…" : "No reply"))
          }.foregroundStyle(.secondary)
        }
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
  func saveImage(_ file: Attachment) {
    guard let bytes = Data(base64Encoded: file.body) else { return }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = file.name
    if panel.runModal() == .OK, let url = panel.url {
      do { try bytes.write(to: url, options: .atomic) } catch { store.report(error) }
    }
  }
  func submit() {
    guard !busy else { return }
    guard current != nil else {
      if store.data.accounts.isEmpty {
        sheet = .connections
      } else if media {
        sheet = .connections
      } else if store.choices.isEmpty {
        sheet = .models
      } else {
        picker = true
      }
      return
    }
    guard let c = recipient else {
      store.error =
        isRussian
        ? "Эта модель не создаёт изображения. Выберите Codex, Antigravity или Gemini в медиастудии."
        : "This model cannot generate images. Choose an image provider in Studio."
      return
    }
    if (c.account.brand.agent || c.account.brand == .apple
      || (wantsImage && c.account.brand == .open))
      && chat.files.contains(where: \.image)
    {
      store.error = tr("Text only")
      return
    }
    if wantsImage && chat.files.filter(\.image).count > 1 {
      store.error =
        isRussian
        ? "Для этой генерации добавьте один референс."
        : "Use one reference image for this generation."
      return
    }
    let defaults = UserDefaults.standard
    var lines = [String]()
    if c.account.brand.paid && defaults.bool(forKey: "confirm")
    {
      lines.append(tr("This API request may incur charges."))
    }
    if ((!chat.messages.isEmpty && !chat.messages.contains { $0.source == c.account.id })
      || chat.messages.contains(where: { $0.source != nil && $0.source != c.account.id })
      || chat.project != nil) && defaults.object(forKey: "private") as? Bool != false
    {
      lines.append(tr("Share history, attachments and project context with this connection?"))
    }
    if lines.isEmpty {
      sendNow()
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

extension Conversation {
  private var contextInspector: some View {
    let plan = store.contextPlan(chat, for: current, excluding: contextOmissions)
    return VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(tr("Context Inspector")).font(.headline)
        Spacer()
        Button(tr("Done")) { showsContext = false }.keyboardShortcut(.defaultAction)
      }
      Text(tr("Only included items go into the next request. History is kept locally."))
        .foregroundStyle(.secondary)
      if let current { Text(current.account.name + " · " + current.model).fontWeight(.medium) }
      Text(
        tr("Estimated text tokens") + ": \(plan.approximateTextTokens)  ·  "
          + tr("Images") + ": \(plan.imageCount)"
      )
      .foregroundStyle(.secondary)
      List(plan.entries) { item in
        HStack(alignment: .top, spacing: 12) {
          if item.detail.isEmpty {
            Text(tr(item.label)).fontWeight(.medium)
          } else {
            DisclosureGroup {
              Text(item.detail).textSelection(.enabled).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
              VStack(alignment: .leading, spacing: 3) {
                Text(tr(item.label)).fontWeight(.medium)
                Text(String(item.detail.prefix(160))).lineLimit(1).foregroundStyle(.secondary)
              }
            }
          }
          Spacer(minLength: 8)
          if item.required {
            Text(tr(item.included ? "Included" : "Excluded")).foregroundStyle(.secondary)
          } else {
            Toggle(
              tr("Allow in context"),
              isOn: Binding(
                get: { !contextOmissions.contains(item.id) },
                set: { allowed in
                  if allowed {
                    contextOmissions.remove(item.id)
                  } else {
                    contextOmissions.insert(item.id)
                  }
                }
              )
            ).labelsHidden().accessibilityLabel(
              tr(item.label) + ": " + String(item.detail.prefix(160)))
            Text(tr(item.included ? "Included" : "Excluded")).foregroundStyle(.secondary)
          }
        }.padding(.vertical, 4)
      }
    }.padding(20).frame(minWidth: 560, minHeight: 420)
  }
}
