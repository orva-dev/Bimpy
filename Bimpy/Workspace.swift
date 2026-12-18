import SwiftUI

enum Sheet: String, Identifiable {
  case settings, profile, connections, models, usage, anthropic, agents, library, project, palette,
    rename, memory
  var id: String { rawValue }
}
struct Workspace: View {
  @ObservedObject var store: Store
  var quick = false
  @Local var selected: UUID?
  @Local var sheet: Sheet?
  @Local var window: NSWindow?
  @Local var visibility = NavigationSplitViewVisibility.all
  @Local var query = ""
  @Local var edit = Project(name: "")
  @Local var rename = ""
  @Local var memory = ""
  @Local var removing: UUID?
  @Local var inspector: Attachment?
  @Local var picker = false
  @Local var showShelf = false
  @AppStorage("lang") var lang = ""
  @AppStorage("theme") var theme = ""
  @Environment(\.colorScheme) var scheme
  var chat: Chat {
    store.data.chats.first { $0.id == selected } ?? store.data.chats.first ?? Chat()
  }
  func update(_ id: UUID, _ body: (inout Chat) -> Void) {
    if let i = store.data.chats.firstIndex(where: { $0.id == id }) { body(&store.data.chats[i]) }
  }
  func start(_ project: UUID? = nil, _ temp: Bool = false, draft: String = "") {
    let id = store.new(project, temporary: temp)
    if !draft.isEmpty { update(id) { $0.draft = draft } }
    selected = id
    showShelf = false
    query = ""
    inspector = nil
  }
  var body: some View {
    Group {
      if quick {
        detail
      } else {
        NavigationSplitView(columnVisibility: $visibility) {
          sidebar.frame(minWidth: 240).navigationSplitViewColumnWidth(
            min: 240, ideal: 248, max: 330
          ).toolbar(
            removing: .sidebarToggle)
        } detail: {
          detail
        }.navigationSplitViewStyle(.balanced)
      }
    }
    .background(WindowReader { window = $0 })
    .onAppear { if selected == nil { if quick { start(nil, true) } else { selected = chat.id } } }
    .onReceive(NotificationCenter.default.publisher(for: .newChat)) { note in
      if (note.object as? NSWindow) === window { start(nil, quick) }
    }
    .background {
      Group {
        Button("") { sheet = .palette }.keyboardShortcut("k")
        Button("") { sheet = .settings }.keyboardShortcut(",")
        Button("") { picker.toggle() }.keyboardShortcut("m", modifiers: [.command, .shift])
        Button("") { toggle() }.keyboardShortcut("s", modifiers: [.command, .shift])
      }.opacity(0).accessibilityHidden(true)
    }
    .sheet(item: $sheet) { modal($0) }
    .alert(
      tr("Bimpy"),
      isPresented: Binding(
        get: { !store.error.isEmpty && window?.isKeyWindow == true },
        set: { if !$0 { store.error = "" } })
    ) {
      Button(tr("OK")) { store.error = "" }
    } message: {
      Text(store.error)
    }
    .confirmationDialog(
      tr("Delete chat?"),
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      titleVisibility: .visible
    ) {
      Button(tr("Delete"), role: .destructive) {
        if let id = removing {
          store.stop(id)
          store.data.chats.removeAll { $0.id == id }
          if store.data.chats.isEmpty {
            start()
          } else if selected == id {
            selected = store.data.chats.first?.id
          }
        }
      }
    }
    .onChange(of: selected) { inspector = nil }
    .font(.bimpy)
    .environment(\.locale, lang.isEmpty ? .current : Locale(identifier: lang))
    .preferredColorScheme(theme.isEmpty ? nil : theme == "light" ? .light : .dark)
    .tint(scheme == .dark ? Color(0xF0805A) : Color.clay)
  }
  func toggle() { withAnimation { visibility = visibility == .detailOnly ? .all : .detailOnly } }
  var detail: some View {
    let id = chat.id
    return Group {
      if showShelf && !quick {
        ShelfView(
          store: store,
          inspector: $inspector,
          toggleSidebar: toggle,
          openChat: { chatID in
            selected = chatID
            showShelf = false
          },
          startWithDraft: { text in start(nil, false, draft: text) },
          openProject: { projectID in start(projectID) },
          newProject: {
            edit = Project(name: "")
            sheet = .project
          }
        )
      } else {
        Conversation(
          store: store,
          chat: Binding(
            get: { store.data.chats.first { $0.id == id } ?? Chat(id: id) },
            set: { v in update(id) { $0 = v } }), sheet: $sheet, picker: $picker,
          inspector: $inspector,
          quick: quick, toggle: toggle,
          branch: { new in
            store.data.chats.insert(new, at: 0)
            selected = new.id
          }
        )
        .id(id)
      }
    }
    .background(scheme == .dark ? Color(0x262624) : Color(0xFAF9F5))
    .inspector(isPresented: Binding(get: { inspector != nil }, set: { if !$0 { inspector = nil } }))
    {
      if let file = inspector {
        DocumentView(file: file).id(file.id).inspectorColumnWidth(min: 260, ideal: 390, max: 800)
      }
    }
  }
  func nav(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(tr(title), systemImage: symbol).frame(maxWidth: .infinity, alignment: .leading).frame(
        height: 36
      ).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
  var sidebar: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 8) {
        Mark(size: 22)
        Text("bimpy").font(.system(size: 22, weight: .semibold, design: .rounded)).tracking(-0.9)
        Spacer()
        Tool("square.and.pencil", "New chat") { start() }.tint(.secondary)
      }.padding(.bottom, 8)
      HStack {
        Image(systemName: "magnifyingglass")
        TextField(tr("Search chats"), text: $query).textFieldStyle(.plain)
        if !query.isEmpty { Tool("xmark", "Clear") { query = "" } }
      }.foregroundStyle(.secondary).padding(.horizontal, 10).frame(height: 34).background(
        .primary.opacity(0.05), in: .rect(cornerRadius: 10)
      ).padding(.bottom, 8)
      nav("New chat", "plus") { start() }
      Button {
        showShelf = true
        inspector = nil
      } label: {
        Label(tr("Library"), systemImage: "books.vertical")
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 10)
          .frame(height: 36)
          .background(.primary.opacity(showShelf ? 0.075 : 0), in: .rect(cornerRadius: 9))
          .contentShape(Rectangle())
      }.buttonStyle(.plain).padding(.horizontal, -10)
      nav("Agents", "briefcase") { sheet = .agents }
      ScrollView {
        VStack(alignment: .leading, spacing: 2) {
          HStack {
            Text(tr("Projects"))
            Spacer()
            Tool("plus", "New project") {
              edit = Project(name: "")
              sheet = .project
            }
          }.font(.bimpy).foregroundStyle(.secondary).padding(.top, 12)
          ForEach(store.data.projects) { p in
            HStack {
              Button {
                start(p.id)
              } label: {
                Label(p.name, systemImage: "folder").lineLimit(1)
              }.buttonStyle(.plain)
              Spacer()
              Tool("ellipsis", "Edit project") {
                edit = p
                sheet = .project
              }
            }
            ForEach(filtered.filter { $0.project == p.id && !$0.pinned }) { c in
              row(c).padding(.leading, 12)
            }
          }
          ForEach(["Pinned", "Today", "Yesterday", "Earlier"], id: \.self) { section in
            let items = filtered.filter { group($0) == section }
            if !items.isEmpty {
              Text(tr(section)).font(.bimpy).foregroundStyle(.secondary).padding(.top, 16)
                .padding(.bottom, 6)
              ForEach(items) { c in row(c) }
            }
          }
        }
      }
      Divider()
      SidebarQuota(store: store, active: store.choice(chat.choice)?.account.id, sheet: $sheet)
      ProfileBar(store: store, sheet: $sheet).padding(.top, 2)
    }.font(.bimpy).padding(.horizontal, 16).padding(.bottom, 10).padding(.top, 6).background(
      (scheme == .dark ? Color(0x1F1F1E) : Color(0xF2F0E9)).ignoresSafeArea())
  }
  var filtered: [Chat] {
    store.data.chats.filter { c in
      query.isEmpty || c.label.localizedCaseInsensitiveContains(query)
        || c.messages.contains { $0.text.localizedCaseInsensitiveContains(query) }
    }.sorted { $0.date > $1.date }
  }
  func group(_ c: Chat) -> String {
    if c.pinned { return "Pinned" }
    if c.project != nil { return "" }
    return Calendar.current.isDateInToday(c.date)
      ? "Today" : Calendar.current.isDateInYesterday(c.date) ? "Yesterday" : "Earlier"
  }
  func row(_ c: Chat) -> some View {
    Button {
      selected = c.id
      showShelf = false
    } label: {
      HStack {
        if c.temporary { Image(systemName: "clock") }
        Text(c.label).lineLimit(1)
        Spacer()
        if store.running[c.id] != nil { ProgressView().controlSize(.mini) }
      }.padding(.horizontal, 10).frame(height: 36).background(
        .primary.opacity(!showShelf && c.id == chat.id ? 0.075 : 0), in: .rect(cornerRadius: 9)
      ).contentShape(Rectangle())
    }.buttonStyle(.plain).contextMenu {
      Button(tr("Rename")) {
        selected = c.id
        rename = c.label
        sheet = .rename
      }
      Button(tr(c.pinned ? "Unpin" : "Pin")) { update(c.id) { $0.pinned.toggle() } }
      Menu(tr("Move to project")) {
        Button(tr("None")) { update(c.id) { $0.project = nil } }
        ForEach(store.data.projects) { p in Button(p.name) { update(c.id) { $0.project = p.id } } }
      }
      Button(tr("Delete"), role: .destructive) { removing = c.id }
    }
  }
  @ViewBuilder func modal(_ s: Sheet) -> some View {
    switch s {
    case .settings, .agents, .anthropic, .profile, .connections, .usage, .models:
      Preferences(
        store: store, brand: s == .agents ? .agy : s == .anthropic ? .claude : .codex,
        page: s == .agents || s == .anthropic ? .connections : s)
    case .project:
      ProjectForm(store: store, project: edit) { p in
        if let i = store.data.projects.firstIndex(where: { $0.id == p.id }) {
          store.data.projects[i] = p
        } else {
          store.data.projects.append(p)
          start(p.id)
        }
        sheet = nil
      }
    case .library:
      VStack {
        HStack {
          Text(tr("Library")).font(.bimpy)
          Spacer()
          Button(tr("Done")) { sheet = nil }.keyboardShortcut(.cancelAction)
        }
        let files =
          store.data.chats.flatMap { $0.messages.flatMap(\.files) }
          + store.data.projects.flatMap(\.files)
        if files.isEmpty {
          ContentUnavailableView(tr("No attachments yet"), systemImage: "doc")
        } else {
          List(Array(files.enumerated()), id: \.offset) { _, f in
            Button(f.name) {
              inspector = f
              sheet = nil
            }
          }
        }
      }.padding(20).frame(width: 460, height: 380)
    case .palette:
      Palette(store: store) { cmd in
        sheet = nil
        DispatchQueue.main.async {
          switch cmd {
          case "New chat": start()
          case "Temporary chat": start(nil, true)
          case "Switch model": picker = true
          case "Toggle sidebar": toggle()
          case "Connections": sheet = .connections
          case "Library": showShelf = true
          default:
            selected = UUID(uuidString: cmd)
            showShelf = false
          }
        }
      }
    case .rename, .memory:
      VStack(alignment: .leading) {
        Text(tr(s == .rename ? "Rename" : "Context summary")).font(.bimpy)
        TextField("", text: s == .rename ? $rename : $memory, axis: .vertical).lineLimit(1...10)
        HStack {
          Button(tr("Cancel")) { sheet = nil }.keyboardShortcut(.cancelAction)
          Spacer()
          Button(tr("Save")) {
            update(chat.id) { if s == .rename { $0.title = rename } else { $0.summary = memory } }
            sheet = nil
          }.keyboardShortcut(.defaultAction)
        }
      }.padding(24).frame(width: 420).onAppear { memory = chat.summary }
    }
  }
}
struct Palette: View {
  @ObservedObject var store: Store
  let select: (String) -> Void
  @Local var query = ""
  @Environment(\.dismiss) var dismiss
  var body: some View {
    let options =
      ["New chat", "Temporary chat", "Switch model", "Toggle sidebar", "Connections", "Library"].map
    { ($0, tr($0)) } + store.data.chats.map { ($0.id.uuidString, $0.label) }
    let list = options.filter { query.isEmpty || $0.1.localizedCaseInsensitiveContains(query) }
    VStack {
      TextField(tr("Search commands and chats"), text: $query).textFieldStyle(.plain).font(.bimpy)
        .onSubmit { if let first = list.first { select(first.0) } }
      Divider()
      List(list, id: \.0) { item in Button(item.1) { select(item.0) }.buttonStyle(.plain) }
      Button(tr("Close")) { dismiss() }.keyboardShortcut(.cancelAction)
    }.padding(20).frame(width: 440, height: 370)
  }
}
struct ProjectForm: View {
  @ObservedObject var store: Store
  @Local var project: Project
  let save: (Project) -> Void
  @Environment(\.dismiss) var dismiss
  @Local var error = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      TextField(tr("Project name"), text: $project.name).font(.bimpy)
      TextField(tr("Instructions"), text: $project.instructions, axis: .vertical).lineLimit(4...9)
      Picker(tr("Default model"), selection: $project.model) {
        Text(tr("None")).tag("")
        ForEach(store.choices) { m in
          HStack {
            Logo(m, size: 16)
            Text(m.title + " · " + m.account.name)
          }.tag(m.id)
        }
      }
      Text(tr("Project files and instructions accompany every message.")).foregroundStyle(
        .secondary)
      ForEach(project.files) { f in
        HStack {
          Text(f.name)
          Tool("xmark", "Remove") { project.files.removeAll { $0.id == f.id } }
        }
      }
      if !error.isEmpty { Text(error) }
      HStack {
        Button(tr("Add text or PDF")) {
          let panel = NSOpenPanel()
          if panel.runModal() == .OK, let url = panel.url, let f = try? Attachment.load(url),
            !f.image
          {
            project.files.append(f)
          } else {
            error = tr("Text only")
          }
        }
        Spacer()
        Button(tr("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(tr("Save")) { save(project) }.keyboardShortcut(.defaultAction).disabled(
          project.name.isEmpty)
      }
    }.padding(24).frame(width: 460)
  }
}

struct ShelfView: View {
  @ObservedObject var store: Store
  @Binding var inspector: Attachment?
  let toggleSidebar: () -> Void
  let openChat: (UUID) -> Void
  let startWithDraft: (String) -> Void
  let openProject: (UUID) -> Void
  let newProject: () -> Void

  enum Tab: String, CaseIterable {
    case recent = "Recent"
    case files = "Files"
    case chats = "Chats"
    case projects = "Projects"
  }

  struct ShelfItem: Identifiable {
    enum Kind {
      case file(Attachment, String)
      case chat(Chat)
      case project(Project)
    }
    let id: String
    let title: String
    let subtitle: String
    let date: Date
    let previewText: String
    let previewImage: NSImage?
    let icon: String
    let kind: Kind
  }

  @Local var tab: Tab = .recent
  @Local var search = ""
  @Local var gridMode = true
  @Local var hoveredCard: String?
  @Environment(\.colorScheme) var scheme

  private var allItems: [ShelfItem] {
    var result: [ShelfItem] = []

    for c in store.data.chats {
      for m in c.messages {
        for f in m.files {
          let ext = URL(fileURLWithPath: f.name).pathExtension.uppercased()
          result.append(
            ShelfItem(
              id: "file-\(f.id.uuidString)",
              title: f.name,
              subtitle: (ext.isEmpty ? tr("File") : ext) + " · " + c.label,
              date: c.date,
              previewText: f.image ? "" : String(f.body.prefix(240)),
              previewImage: f.preview,
              icon: f.image ? "photo" : "doc.text",
              kind: .file(f, c.label)))
        }
      }
    }

    for p in store.data.projects {
      for f in p.files {
        let ext = URL(fileURLWithPath: f.name).pathExtension.uppercased()
        result.append(
          ShelfItem(
            id: "pfile-\(f.id.uuidString)",
            title: f.name,
            subtitle: (ext.isEmpty ? tr("File") : ext) + " · " + p.name,
            date: Date.distantPast,
            previewText: f.image ? "" : String(f.body.prefix(240)),
            previewImage: f.preview,
            icon: "doc.text",
            kind: .file(f, p.name)))
      }
    }

    for c in store.data.chats where !c.messages.isEmpty {
      let snippet = c.messages.last(where: { !$0.text.isEmpty })?.text ?? ""
      let modelName = store.choice(c.choice)?.title ?? ""
      result.append(
        ShelfItem(
          id: "chat-\(c.id.uuidString)",
          title: c.label,
          subtitle: modelName.isEmpty ? relativeDate(c.date) : modelName + " · " + relativeDate(c.date),
          date: c.date,
          previewText: String(snippet.prefix(240)),
          previewImage: nil,
          icon: "bubble.left.and.text.bubble.right",
          kind: .chat(c)))
    }

    for p in store.data.projects {
      let chatCount = store.data.chats.filter { $0.project == p.id }.count
      result.append(
        ShelfItem(
          id: "proj-\(p.id.uuidString)",
          title: p.name,
          subtitle: "\(chatCount) · \(p.files.count) " + tr("Files").lowercased(),
          date: store.data.chats.filter { $0.project == p.id }.map(\.date).max() ?? Date.distantPast,
          previewText: String(p.instructions.prefix(200)),
          previewImage: nil,
          icon: "folder.fill",
          kind: .project(p)))
    }

    return result.sorted { $0.date > $1.date }
  }

  private var filteredItems: [ShelfItem] {
    allItems.filter { item in
      let tabMatch: Bool
      switch tab {
      case .recent: tabMatch = true
      case .files:
        if case .file = item.kind { tabMatch = true } else { tabMatch = false }
      case .chats:
        if case .chat = item.kind { tabMatch = true } else { tabMatch = false }
      case .projects:
        if case .project = item.kind { tabMatch = true } else { tabMatch = false }
      }
      guard tabMatch else { return false }
      return search.isEmpty
        || item.title.localizedCaseInsensitiveContains(search)
        || item.subtitle.localizedCaseInsensitiveContains(search)
        || item.previewText.localizedCaseInsensitiveContains(search)
    }
  }

  private func relativeDate(_ date: Date) -> String {
    if date == .distantPast { return "" }
    let f = DateFormatter()
    f.locale = isRussian ? Locale(identifier: "ru") : Locale(identifier: "en")
    f.setLocalizedDateFormatFromTemplate("d MMM")
    return f.string(from: date)
  }

  private func open(_ item: ShelfItem) {
    switch item.kind {
    case .file(let f, _): inspector = f
    case .chat(let c): openChat(c.id)
    case .project(let p): openProject(p.id)
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      header
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          tabsBar
          createStrip
          contentSection
        }
        .padding(.horizontal, 28)
        .padding(.top, 8)
        .padding(.bottom, 32)
        .frame(maxWidth: 1080, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var header: some View {
    HStack(spacing: 12) {
      Tool("sidebar.left", "Toggle sidebar", toggleSidebar)
      Text(tr("Library"))
        .font(.system(size: 25, weight: .semibold, design: .serif))
      Spacer()
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 13))
        TextField(tr("Search"), text: $search).textFieldStyle(.plain).font(.bimpy)
        if !search.isEmpty {
          Button {
            search = ""
          } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).font(.system(size: 12))
          }.buttonStyle(.plain)
        }
      }
      .padding(.horizontal, 12)
      .frame(width: 210, height: 34)
      .background(.primary.opacity(0.055), in: Capsule())

      HStack(spacing: 2) {
        viewModeButton("square.grid.2x2", active: gridMode) { gridMode = true }
        viewModeButton("list.bullet", active: !gridMode) { gridMode = false }
      }
      .padding(3)
      .background(.primary.opacity(0.055), in: Capsule())

      Menu {
        Button {
          startWithDraft("")
        } label: {
          Label(tr("New chat"), systemImage: "bubble.left")
        }
        Button {
          newProject()
        } label: {
          Label(tr("New project"), systemImage: "folder.badge.plus")
        }
      } label: {
        HStack(spacing: 5) {
          Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
          Text(tr("Create")).font(.system(size: 13.5, weight: .medium))
        }
        .foregroundStyle(scheme == .dark ? Color.black : Color.white)
        .padding(.horizontal, 14)
        .frame(height: 34)
        .background(scheme == .dark ? Color.white : Color(0x141414), in: Capsule())
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }
    .padding(.horizontal, 22)
    .frame(height: 60)
  }

  private func viewModeButton(_ icon: String, active: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: 13))
        .foregroundStyle(active ? .primary : .secondary)
        .frame(width: 28, height: 28)
        .background(
          (scheme == .dark ? Color(0x363634) : Color.white).opacity(active ? 1 : 0), in: Circle()
        )
        .contentShape(Circle())
    }.buttonStyle(.plain)
  }

  private var tabsBar: some View {
    HStack(spacing: 6) {
      ForEach(Tab.allCases, id: \.self) { t in
        let active = tab == t
        Button {
          tab = t
        } label: {
          Text(tr(t.rawValue))
            .font(.system(size: 13.5, weight: active ? .medium : .regular))
            .foregroundStyle(active ? .primary : .secondary)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(
              Color.primary.opacity(active ? 0.08 : 0),
              in: Capsule())
            .contentShape(Capsule())
        }.buttonStyle(.plain)
      }
      Spacer()
    }
  }

  private var createStrip: some View {
    let cards: [(id: String, title: String, icon: String, color: Color, action: () -> Void)] = [
      (
        "doc", "Documents", "doc.text", .blue,
        { startWithDraft(tr("Shelf prompt doc")) }
      ),
      (
        "slides", "Slides", "rectangle.on.rectangle.angled", Color.clay,
        { startWithDraft(tr("Shelf prompt slides")) }
      ),
      (
        "tables", "Tables", "tablecells", .green,
        { startWithDraft(tr("Shelf prompt table")) }
      ),
      (
        "design", "Design", "paintpalette", .purple,
        { startWithDraft(tr("Shelf prompt design")) }
      ),
      (
        "project", "New project", "folder.badge.plus", .pink,
        { newProject() }
      ),
    ]
    return VStack(alignment: .leading, spacing: 10) {
      Text(tr("Create something new"))
        .font(.system(size: 13))
        .foregroundStyle(.secondary)
      HStack(spacing: 12) {
        ForEach(cards, id: \.id) { card in
          Button(action: card.action) {
            VStack(alignment: .leading, spacing: 8) {
              ZStack {
                RoundedRectangle(cornerRadius: 16)
                  .fill(card.color.opacity(scheme == .dark ? 0.17 : 0.14))
                RoundedRectangle(cornerRadius: 16)
                  .stroke(
                    card.color.opacity(hoveredCard == card.id ? 0.45 : 0.16),
                    lineWidth: 1)
                Image(systemName: card.icon)
                  .font(.system(size: 26, weight: .regular))
                  .foregroundStyle(card.color)
              }
              .frame(height: 86)
              Text(tr(card.title))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
          }.buttonStyle(.plain)
            .onHover { over in
              if over { hoveredCard = card.id }
              else if hoveredCard == card.id { hoveredCard = nil }
            }
        }
      }
    }
  }

  @ViewBuilder private var contentSection: some View {
    let items = filteredItems
    if items.isEmpty {
      VStack(spacing: 10) {
        Image(systemName: "tray").font(.system(size: 28)).foregroundStyle(.secondary)
        Text(tr("Nothing here yet")).foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 48)
    } else if gridMode {
      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 195, maximum: 260), spacing: 14)],
        spacing: 16
      ) {
        ForEach(items) { item in
          Button {
            open(item)
          } label: {
            VStack(alignment: .leading, spacing: 8) {
              ZStack {
                RoundedRectangle(cornerRadius: 14)
                  .fill(scheme == .dark ? Color(0x2F2F2D) : Color(0xF3F2EC))
                if let img = item.previewImage {
                  Image(nsImage: img).resizable().scaledToFill()
                    .frame(height: 118).clipped()
                    .clipShape(.rect(cornerRadius: 14))
                } else if !item.previewText.isEmpty {
                  VStack(alignment: .leading, spacing: 6) {
                    Text(item.title)
                      .font(.system(size: 11.5, weight: .semibold))
                      .lineLimit(2)
                    Text(item.previewText)
                      .font(.system(size: 10.5))
                      .foregroundStyle(.secondary)
                      .lineLimit(4)
                    Spacer(minLength: 0)
                  }
                  .padding(12)
                  .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                  .background(
                    scheme == .dark ? Color(0x272725) : .white,
                    in: .rect(cornerRadius: 10)
                  )
                  .padding(10)
                } else {
                  Image(systemName: item.icon)
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary.opacity(0.75))
                }
              }
              .frame(height: 118)
              .overlay {
                RoundedRectangle(cornerRadius: 14).stroke(
                  .primary.opacity(hoveredCard == item.id ? 0.22 : 0.08), lineWidth: 1)
              }
              VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                Text(item.subtitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
              }.padding(.horizontal, 2)
            }
            .contentShape(Rectangle())
          }.buttonStyle(.plain)
            .onHover { over in
              if over { hoveredCard = item.id }
              else if hoveredCard == item.id { hoveredCard = nil }
            }
        }
      }
    } else {
      VStack(spacing: 0) {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
          Button {
            open(item)
          } label: {
            HStack(spacing: 12) {
              ZStack {
                RoundedRectangle(cornerRadius: 8)
                  .fill(.primary.opacity(0.055))
                Image(systemName: item.icon).font(.system(size: 14)).foregroundStyle(.secondary)
              }.frame(width: 34, height: 34)
              VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Text(item.subtitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
              }
              Spacer()
              if item.date != .distantPast {
                Text(relativeDate(item.date)).font(.system(size: 12)).foregroundStyle(.secondary)
              }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .background(
              .primary.opacity(hoveredCard == item.id ? 0.05 : 0),
              in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
          }.buttonStyle(.plain)
            .onHover { over in
              if over { hoveredCard = item.id }
              else if hoveredCard == item.id { hoveredCard = nil }
            }
          if index < items.count - 1 {
            Divider().padding(.leading, 56)
          }
        }
      }
    }
  }
}
