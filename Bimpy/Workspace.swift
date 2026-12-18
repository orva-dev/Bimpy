import SwiftUI

enum Sheet: String, Identifiable {
  case settings, profile, connections, models, usage, anthropic, library, project, palette,
    rename, memory, memoryCenter, onboarding, skills, studio, contextSettings, privacySettings, shortcuts
  var id: String { rawValue }
}
private enum WorkspaceDestination { case conversation, studio, shelf, memory, skills }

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
  @Local private var destination: WorkspaceDestination = .conversation
  @Local private var searchVisible = false
  @Local private var collapsedProjects: Set<UUID> = []
  @Local private var projectsExpanded = true
  @Local private var recentExpanded = true
  @FocusState private var searchFocused: Bool
  @Local private var hoveredChat: UUID?
  @Local private var hoveredNavigation: String?
  @Local private var memoryEditing = false
  @Local private var pendingNavigation: (() -> Void)?
  @Local private var confirmNavigation = false
  @AppStorage("bimpy.onboarding.fullscreen.v1") private var onboardingSeen = false
  @Local private var splash = false
  @Local private var enteredFullscreen = false
  @Local private var onboardingIntro = true
  @Local private var onboardingNext: (() -> Void)?
  @AppStorage("lang") var lang = ""
  @AppStorage("theme") var theme = ""
  @Environment(\.colorScheme) var scheme
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  var chat: Chat {
    store.data.chats.first { $0.id == selected } ?? store.data.chats.first ?? Chat()
  }
  var currentProject: UUID? {
    destination == .conversation && selected != nil && !chat.temporary ? chat.project : nil
  }
  func update(_ id: UUID, _ body: (inout Chat) -> Void) {
    if let i = store.data.chats.firstIndex(where: { $0.id == id }) { body(&store.data.chats[i]) }
  }
  private func deferIfEditing(_ next: @escaping () -> Void) -> Bool {
    guard destination == .memory && memoryEditing else { return false }
    pendingNavigation = next
    confirmNavigation = true
    return true
  }
  func start(_ project: UUID? = nil, _ temp: Bool = false, draft: String = "") {
    if deferIfEditing({ start(project, temp, draft: draft) }) { return }
    let id = store.new(project, temporary: temp)
    if !draft.isEmpty { update(id) { $0.draft = draft } }
    open(id)
    query = ""
  }
  func open(_ id: UUID) {
    if deferIfEditing({ open(id) }) { return }
    guard let item = store.data.chats.first(where: { $0.id == id }) else { return }
    selected = id
    destination = item.mediaMode == "image" ? .studio : .conversation
    inspector = nil
    if let project = item.project {
      collapsedProjects.remove(project)
      projectsExpanded = true
    }
  }
  func returnToChat() {
    if store.data.chats.contains(where: { $0.id == selected }) { open(chat.id) } else { start() }
  }
  private func openResource(_ page: WorkspaceDestination) {
    if destination == page { return }
    if deferIfEditing({ openResource(page) }) { return }
    destination = page
    inspector = nil
  }
  func openStudio(fresh: Bool = false) {
    if deferIfEditing({ openStudio(fresh: fresh) }) { return }
    if !fresh,
      let prior = store.data.chats.filter({ $0.mediaMode == "image" }).max(by: { $0.date < $1.date }
      )
    {
      open(prior.id)
    } else {
      let thread = Chat(choice: store.imageChoices.first?.id ?? "", mediaMode: "image")
      store.data.chats.insert(thread, at: 0)
      open(thread.id)
    }
  }
  var conversationSheet: Binding<Sheet?> {
    Binding(
      get: { sheet },
      set: { value in
        if !quick && value == .skills {
          sheet = nil
          openResource(.skills)
        } else if !quick && value == .memoryCenter {
          sheet = nil
          openResource(.memory)
        } else {
          sheet = value
        }
      })
  }
  func finishSplash() {
    onboardingSeen = true
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { splash = false }
    if enteredFullscreen, let window, window.styleMask.contains(.fullScreen) {
      window.toggleFullScreen(nil)
    }
    enteredFullscreen = false
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { sheet = .onboarding }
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
    .disabled(splash)
    .background(WindowReader { window = $0 })
    .onAppear {
      if selected == nil { if quick { start(nil, true) } else { selected = chat.id } }
      if !onboardingSeen && !quick {
        splash = true
        onboardingSeen = true
        if let window, !window.styleMask.contains(.fullScreen) {
          enteredFullscreen = true
          window.toggleFullScreen(nil)
        }
      }
      destination = chat.mediaMode == "image" ? .studio : .conversation
    }
    .onChange(of: window) {
      if splash, let window, !window.styleMask.contains(.fullScreen) {
        enteredFullscreen = true
        window.toggleFullScreen(nil)
      }
    }
    .overlay {
      if splash {
        LaunchWelcome(finish: finishSplash).transition(.opacity).ignoresSafeArea().zIndex(10)
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .newChat)) { note in
      if !splash, (note.object as? NSWindow) === window { start(quick ? nil : currentProject, quick) }
    }
    .background {
      Group {
        Button("") { sheet = .palette }.keyboardShortcut("k")
        Button("") {
          searchVisible = true
          if visibility == .detailOnly { visibility = .all }
          DispatchQueue.main.async { searchFocused = true }
        }.keyboardShortcut("f")
        Button("") { sheet = .settings }.keyboardShortcut(",")
        Button("") { sheet = .shortcuts }.keyboardShortcut("/")
        Button("") { picker.toggle() }.keyboardShortcut("m", modifiers: [.command, .shift])
        Button("") { toggle() }.keyboardShortcut("s", modifiers: [.command, .shift])
      }.opacity(0).accessibilityHidden(true)
    }
    .sheet(
      item: $sheet,
      onDismiss: {
        let next = onboardingNext
        onboardingNext = nil
        if let next { DispatchQueue.main.async { next() } }
      }
    ) { modal($0) }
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
          } else if selected == id, let next = store.data.chats.first {
            open(next.id)
          }
        }
      }
    }
    .confirmationDialog(
      isRussian ? "Выйти без сохранения записи?" : "Leave without saving?",
      isPresented: $confirmNavigation,
      titleVisibility: .visible
    ) {
      Button(isRussian ? "Не сохранять" : "Discard", role: .destructive) {
        let next = pendingNavigation
        pendingNavigation = nil
        memoryEditing = false
        next?()
      }
      Button(tr("Cancel"), role: .cancel) { pendingNavigation = nil }
    }
    .onChange(of: selected) { inspector = nil }
    .font(.bimpy)
    .environment(\.locale, lang.isEmpty ? .current : Locale(identifier: lang))
    .preferredColorScheme(theme.isEmpty ? nil : theme == "light" ? .light : .dark)
    .tint(scheme == .dark ? Color(0xF0805A) : Color.clay)
  }
  private func openOnboarding() {
    onboardingIntro = false
    sheet = .onboarding
  }
  private func routeOnboarding(_ next: @escaping () -> Void) {
    onboardingNext = next
    sheet = nil
  }
  func toggle() {
    withAnimation(reduceMotion ? nil : .default) {
      visibility = visibility == .detailOnly ? .all : .detailOnly
    }
  }
  var detail: some View {
    let id = chat.id
    return Group {
      if destination == .memory && !quick {
        resourcePane {
          MemoryCenter(
            store: store, chat: chat, embedded: true, onDraftChanged: { memoryEditing = $0 })
        }
      } else if destination == .skills && !quick {
        resourcePane {
          SkillsLibrary(
            store: store, chatID: chat.temporary ? nil : chat.id, embedded: true,
            onClose: { returnToChat() })
        }
      } else if destination == .shelf && !quick {
        ShelfView(
          store: store,
          inspector: $inspector,
          toggleSidebar: toggle,
          openChat: { chatID in
            open(chatID)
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
            set: { v in update(id) { $0 = v } }), sheet: conversationSheet, picker: $picker,
          inspector: $inspector,
          quick: quick, toggle: toggle,
          branch: { new in
            store.data.chats.insert(new, at: 0)
            open(new.id)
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
  func resourcePane<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    VStack(spacing: 0) {
      if visibility == .detailOnly {
        HStack {
          Tool("sidebar.left", "Toggle sidebar", toggle)
          Spacer()
        }.padding(.horizontal, 16).frame(height: 40)
      }
      content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }

  func nav(
    _ title: String, _ symbol: String, selected isSelected: Bool = false,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 20)
        Text(title).lineLimit(1)
        Spacer(minLength: 0)
      }.padding(.horizontal, 10).frame(height: 38)
        .background(
          .primary.opacity(isSelected ? 0.085 : hoveredNavigation == title ? 0.045 : 0),
          in: .rect(cornerRadius: 8)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
      .onHover {
        hoveredNavigation = $0 ? title : (hoveredNavigation == title ? nil : hoveredNavigation)
      }
  }
  var sidebar: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Mark(size: 22)
        Text("bimpy").font(.system(size: 22, weight: .semibold, design: .rounded)).tracking(-0.9)
        Spacer()
        Button {
          searchVisible.toggle()
          if searchVisible { DispatchQueue.main.async { searchFocused = true } } else { query = "" }
        } label: {
          Image(systemName: "magnifyingglass").font(.system(size: 15)).frame(width: 36, height: 38)
        }.buttonStyle(.plain).help(tr("Search chats"))
      }.padding(.horizontal, 8).padding(.bottom, 5)
      if searchVisible {
        HStack(spacing: 7) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField(tr("Search chats"), text: $query).textFieldStyle(.plain).focused($searchFocused)
          Button {
            query = ""
            searchVisible = false
          } label: {
            Image(systemName: "xmark").frame(width: 26, height: 28)
          }.buttonStyle(.plain)
        }.padding(.horizontal, 10).frame(height: 36).background(
          .primary.opacity(0.055), in: .rect(cornerRadius: 8)
        ).padding(.bottom, 8)
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 2) {
          nav(tr("New chat"), "square.and.pencil") { start(currentProject) }
          HStack(spacing: 0) {
            nav(
              isRussian ? "Медиастудия" : "Studio", "photo.on.rectangle",
              selected: destination == .studio
            ) { openStudio() }
            if destination == .studio {
              Button {
                openStudio(fresh: true)
              } label: {
                Image(systemName: "plus").frame(width: 32, height: 38)
              }.buttonStyle(.plain).help(isRussian ? "Новая генерация" : "New generation")
            }
          }
          nav(tr("Library"), "books.vertical", selected: destination == .shelf) {
            openResource(.shelf)
          }
          nav(isRussian ? "Навыки" : "Skills", "square.stack", selected: destination == .skills) {
            openResource(.skills)
          }
          nav(tr("Memory Center"), "brain", selected: destination == .memory) {
            openResource(.memory)
          }

          HStack {
            Button {
              projectsExpanded.toggle()
            } label: {
              HStack(spacing: 6) {
                Text(tr("Projects"))
                Image(systemName: projectsExpanded ? "chevron.down" : "chevron.right").font(
                  .system(size: 10, weight: .medium))
              }.frame(height: 32)
            }.buttonStyle(.plain)
            Spacer()
            Button {
              edit = Project(name: "")
              sheet = .project
            } label: {
              Image(systemName: "plus").frame(width: 32, height: 32)
            }.buttonStyle(.plain).help(tr("New project"))
          }.padding(.leading, 10).foregroundStyle(.secondary).font(
            .system(size: 12, weight: .medium)
          ).padding(.top, 18)
          if projectsExpanded || !query.isEmpty {
            ForEach(
              store.data.projects.filter { p in
                query.isEmpty || p.name.localizedCaseInsensitiveContains(query)
                  || filtered.contains { $0.project == p.id }
              }
            ) { p in
              projectRow(p)
              if !collapsedProjects.contains(p.id) || !query.isEmpty {
                ForEach(
                  filtered.filter { $0.project == p.id }.sorted { lhs, rhs in
                    lhs.pinned != rhs.pinned ? lhs.pinned : lhs.date > rhs.date
                  }
                ) { c in row(c).padding(.leading, 18) }
              }
            }
          }
          Button {
            recentExpanded.toggle()
          } label: {
            HStack(spacing: 6) {
              Text(isRussian ? "Недавние" : "Recent")
              Image(systemName: recentExpanded ? "chevron.down" : "chevron.right").font(
                .system(size: 10, weight: .medium))
              Spacer()
            }.padding(.horizontal, 10).frame(height: 32).contentShape(Rectangle())
          }.buttonStyle(.plain).foregroundStyle(.secondary).font(.system(size: 12, weight: .medium))
            .padding(.top, 18)
          if recentExpanded || !query.isEmpty {
            ForEach(
              filtered.filter { c in
                c.project == nil || !store.data.projects.contains { $0.id == c.project }
              }.sorted { lhs, rhs in lhs.pinned != rhs.pinned ? lhs.pinned : lhs.date > rhs.date }
            ) { c in row(c) }
          }
          if !query.isEmpty && filtered.isEmpty
            && !store.data.projects.contains(where: {
              $0.name.localizedCaseInsensitiveContains(query)
            })
          {
            Text(isRussian ? "Ничего не найдено" : "No results").foregroundStyle(.secondary).frame(
              maxWidth: .infinity, alignment: .leading
            ).padding(10)
          }
        }.padding(.bottom, 12)
      }.scrollIndicators(.hidden)
      Divider()
      SidebarQuota(store: store, active: store.choice(chat.choice)?.account.id).padding(.top, 6)
      ProfileBar(store: store, sheet: $sheet).padding(.top, 2)
    }.font(.bimpy).padding(.horizontal, 12).padding(.bottom, 8).padding(.top, 6).background(
      (scheme == .dark ? Color(0x1F1F1E) : Color(0xF2F0E9)).ignoresSafeArea())
  }
  func projectRow(_ project: Project) -> some View {
    let expanded = !collapsedProjects.contains(project.id)
    return HStack(spacing: 2) {
      Button {
        if expanded {
          collapsedProjects.insert(project.id)
        } else {
          collapsedProjects.remove(project.id)
        }
      } label: {
        HStack(spacing: 8) {
          Image(systemName: "folder").frame(width: 20)
          Text(project.name).lineLimit(1)
          Spacer(minLength: 0)
          Image(systemName: expanded ? "chevron.down" : "chevron.right").font(
            .system(size: 9, weight: .medium)
          ).foregroundStyle(.secondary)
        }.padding(.horizontal, 10).frame(height: 36).contentShape(Rectangle())
      }.buttonStyle(.plain)
      Menu {
        Button(tr("New chat")) { start(project.id) }
        Button(tr("Edit project")) {
          edit = project
          sheet = .project
        }
      } label: {
        Image(systemName: "ellipsis").frame(width: 26, height: 34)
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }
  }
  var filtered: [Chat] {
    store.data.chats.filter { c in
      query.isEmpty || c.label.localizedCaseInsensitiveContains(query)
        || c.messages.contains { $0.text.localizedCaseInsensitiveContains(query) }
        || store.data.projects.contains {
          $0.id == c.project && $0.name.localizedCaseInsensitiveContains(query)
        }
    }.sorted { $0.date > $1.date }
  }
  var showingChat: Bool { destination == .conversation || destination == .studio }
  func row(_ c: Chat) -> some View {
    Button {
      open(c.id)
    } label: {
      HStack(spacing: 7) {
        if c.temporary {
          Image(systemName: "clock").font(.system(size: 12)).foregroundStyle(.secondary)
        } else if c.mediaMode == "image" {
          Image(systemName: "photo").font(.system(size: 12)).foregroundStyle(.secondary)
        }
        Text(c.label).lineLimit(1).truncationMode(.tail)
        Spacer(minLength: 0)
        if store.running[c.id] != nil {
          ProgressView().controlSize(.mini)
        } else if c.pinned {
          Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.secondary)
        }
      }.padding(.horizontal, 10).frame(height: 34).background(
        .primary.opacity(showingChat && c.id == chat.id ? 0.085 : hoveredChat == c.id ? 0.045 : 0),
        in: .rect(cornerRadius: 8)
      ).contentShape(Rectangle())
    }.buttonStyle(.plain)
      .help(c.label)
      .onHover { hoveredChat = $0 ? c.id : (hoveredChat == c.id ? nil : hoveredChat) }
      .contextMenu {
        Button(tr("Rename")) {
          open(c.id)
          rename = c.label
          sheet = .rename
        }
        Button(tr(c.pinned ? "Unpin" : "Pin")) { update(c.id) { $0.pinned.toggle() } }
        Menu(tr("Move to project")) {
          Button(tr("None")) { update(c.id) { $0.project = nil } }
          ForEach(store.data.projects) { p in Button(p.name) { update(c.id) { $0.project = p.id } }
          }
        }
        Button(tr("Delete"), role: .destructive) { removing = c.id }
      }
  }
  @ViewBuilder func modal(_ s: Sheet) -> some View {
    switch s {
    case .settings, .contextSettings, .privacySettings, .anthropic, .profile, .connections,
      .usage, .models:
      Preferences(
        store: store, brand: s == .anthropic ? .claude : .codex,
        page: s == .anthropic ? .connections : s)
    case .shortcuts:
      ShortcutReference()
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
          case "New chat": start(currentProject)
          case "Temporary chat": start(nil, true)
          case "Switch model":
            returnToChat()
            picker = true
          case "Toggle sidebar": toggle()
          case "Connections": sheet = .connections
          case "Library": if quick { sheet = .library } else { openResource(.shelf) }
          case "Memory Center": if quick { sheet = .memoryCenter } else { openResource(.memory) }
          case "Skills Library": if quick { sheet = .skills } else { openResource(.skills) }
          case "First steps": openOnboarding()
          default:
            if let id = UUID(uuidString: cmd) { open(id) }
          }
        }
      }
    case .studio: Studio(store: store) { routeOnboarding { sheet = .connections } }
    case .memoryCenter:
      MemoryCenter(store: store, chat: chat)
    case .onboarding:
      BimpyOnboarding(
        hasProvider: !store.data.accounts.isEmpty,
        hasModel: store.choice(chat.choice) != nil,
        hasSkill: !BimpySkill.active(in: chat, from: store.data.skills ?? []).isEmpty,
        animateIntro: false,
        openProvider: { routeOnboarding { sheet = .connections } },
        openModel: {
          routeOnboarding {
            returnToChat()
            picker = true
          }
        },
        openSkills: {
          routeOnboarding { if quick { sheet = .skills } else { openResource(.skills) } }
        },
        finish: { sheet = nil })
    case .skills:
      SkillsLibrary(store: store, chatID: chat.temporary ? nil : chat.id)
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
      [
        "New chat", "Temporary chat", "Switch model", "Toggle sidebar", "Connections", "Library",
        "Memory Center", "Skills Library", "First steps",
      ].map { ($0, tr($0)) } + store.data.chats.map { ($0.id.uuidString, $0.label) }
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
      Toggle(isRussian ? "Общий контекст чатов проекта" : "Share context across project chats",
        isOn: Binding(get: { project.sharedContext == true }, set: { project.sharedContext = $0 }))
        .disabled(project.memoryEnabled == false)
      Text(project.memoryEnabled == false
        ? (isRussian ? "Сначала включите память проекта." : "Enable project memory first.")
        : (isRussian ? "Модели получат короткие выдержки из других чатов проекта. Проверьте их в инспекторе контекста." : "Models receive excerpts from other project chats. Review them in Context Inspector."))
        .font(.caption).foregroundStyle(.secondary)
      let available = (store.data.skills ?? []).filter { $0.enabled && ($0.projectID == nil || $0.projectID == project.id) }
      if !available.isEmpty {
        DisclosureGroup(isRussian ? "Навыки для всех чатов" : "Skills for all chats") {
          ScrollView {
            VStack(alignment: .leading) {
              ForEach(available) { skill in
                Toggle(skill.name, isOn: Binding(
                  get: { project.sharedSkills?.contains(skill.id) == true },
                  set: { enabled in
                    var ids = project.sharedSkills ?? []
                    if enabled { ids.insert(skill.id) } else { ids.remove(skill.id) }
                    project.sharedSkills = ids
                  }))
              }
            }.frame(maxWidth: .infinity, alignment: .leading)
          }.frame(maxHeight: 120)
        }
      }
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
          subtitle: modelName.isEmpty
            ? relativeDate(c.date) : modelName + " · " + relativeDate(c.date),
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
          date: store.data.chats.filter { $0.project == p.id }.map(\.date).max()
            ?? Date.distantPast,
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
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).font(
              .system(size: 12))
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

  private func viewModeButton(_ icon: String, active: Bool, action: @escaping () -> Void)
    -> some View
  {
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
              in: Capsule()
            )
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
              if over { hoveredCard = card.id } else if hoveredCard == card.id { hoveredCard = nil }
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
              if over { hoveredCard = item.id } else if hoveredCard == item.id { hoveredCard = nil }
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
              in: .rect(cornerRadius: 10)
            )
            .contentShape(Rectangle())
          }.buttonStyle(.plain)
            .onHover { over in
              if over { hoveredCard = item.id } else if hoveredCard == item.id { hoveredCard = nil }
            }
          if index < items.count - 1 {
            Divider().padding(.leading, 56)
          }
        }
      }
    }
  }
}
