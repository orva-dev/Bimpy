import SwiftUI
import UniformTypeIdentifiers

private let skillMarkdownType = UTType(filenameExtension: "md") ?? .plainText

private struct SkillMarkdownExport: FileDocument {
  static let readableContentTypes = [skillMarkdownType]
  let text: String
  init(text: String) { self.text = text }
  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents,
      let plain = String(data: data, encoding: .utf8)
    else { throw CocoaError(.fileReadCorruptFile) }
    text = plain
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: Data(text.utf8))
  }
}

struct SkillsLibrary: View {
  @ObservedObject var store: Store
  let chatID: UUID?
  let embedded: Bool
  let onClose: (() -> Void)?
  @Environment(\.dismiss) private var dismiss
  @Local private var draft: BimpySkill?
  @Local private var deleting: BimpySkill?
  @Local private var export: BimpySkill?
  @Local private var importing = false
  @Local private var importingFolder = false
  @Local private var exporting = false
  @Local private var query = ""
  @Local private var issue = ""
  @Local private var catalog: [SkillCandidate] = []
  @Local private var discovered = false
  @Local private var scanning = false
  @Local private var selectedID: String?
  @Local private var tab: LibraryTab = .library

  private enum LibraryTab: CaseIterable {
    case library, active, local
    var icon: String {
      switch self {
      case .library: "books.vertical"
      case .active: "checkmark.circle"
      case .local: "desktopcomputer"
      }
    }
    var title: String {
      switch self {
      case .library: isRussian ? "Мои навыки" : "My skills"
      case .active: isRussian ? "В чате" : "In chat"
      case .local: isRussian ? "На Mac" : "On Mac"
      }
    }
  }

  init(store: Store, chatID: UUID?, embedded: Bool = false, onClose: (() -> Void)? = nil) {
    self.store = store
    self.chatID = chatID
    self.embedded = embedded
    self.onClose = onClose
  }

  private var skills: [BimpySkill] { store.data.skills ?? [] }
  private var chat: Chat? { store.data.chats.first { $0.id == chatID } }
  private var activeIDs: Set<UUID> {
    guard let chat else { return [] }
    var scoped = chat
    if !chat.temporary, let project = store.data.projects.first(where: { $0.id == chat.project }) {
      scoped.activeSkillIDs = (chat.activeSkillIDs ?? []).union(project.sharedSkills ?? [])
    }
    return Set(BimpySkill.active(in: scoped, from: skills).map(\.id))
  }
  private var visibleSkills: [BimpySkill] {
    skills.filter { tab != .active || activeIDs.contains($0.id) }
      .filter {
        query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
          || SkillMetadata(markdown: $0.markdown, fallback: $0.name).description
            .localizedCaseInsensitiveContains(query)
      }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
  private var visibleCatalog: [SkillCandidate] {
    catalog.filter {
      query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
        || $0.description.localizedCaseInsensitiveContains(query)
        || $0.source.localizedCaseInsensitiveContains(query)
    }
  }
  private var selectedSkill: BimpySkill? {
    guard tab != .local else { return nil }
    return visibleSkills.first { $0.id.uuidString == selectedID }
  }
  private var selectedCandidate: SkillCandidate? {
    guard tab == .local else { return nil }
    return visibleCatalog.first { $0.id == selectedID }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      Divider()
      navigation
      Divider()
      if !issue.isEmpty {
        Label(issue, systemImage: "exclamationmark.triangle")
          .font(.system(size: 12)).foregroundStyle(.secondary)
          .padding(12)
      }
      GeometryReader { geo in
        if geo.size.width >= 680
          && (tab == .local ? !visibleCatalog.isEmpty : !visibleSkills.isEmpty)
        {
          HStack(spacing: 0) {
            listPane.frame(width: 260)
            Divider()
            detailPane.frame(maxWidth: .infinity, maxHeight: .infinity)
          }
        } else if selectedSkill != nil || selectedCandidate != nil {
          VStack(alignment: .leading, spacing: 0) {
            Button {
              selectedID = nil
            } label: {
              Label(isRussian ? "Назад к списку" : "Back to list", systemImage: "chevron.left")
                .frame(height: 40).padding(.horizontal, 18)
            }.buttonStyle(.plain)
            Divider()
            detailPane
          }
        } else {
          listPane
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .frame(minWidth: embedded ? 0 : 690, minHeight: embedded ? 0 : 480)
    .onAppear {
      // The first visit is useful even before any skill has been copied into Bimpy.
      // Discovery is local only; nothing is imported or activated by opening this page.
      if skills.isEmpty && tab == .library && !scanning && !discovered {
        selectTab(.local)
      }
    }
    .sheet(item: $draft) { item in
      BimpySkillEditor(item: item, projects: store.data.projects, save: saveFromEditor)
    }
    .fileImporter(
      isPresented: $importing,
      allowedContentTypes: importingFolder ? [.folder] : [skillMarkdownType, .plainText]
    ) { result in
      do {
        let candidate = try LocalSkillCatalog.candidate(
          at: try result.get(), source: isRussian ? "Файл" : "File",
          maxBytes: BimpySkill.maximumMarkdownBytes)
        prepareImport(candidate)
      } catch {
        issue =
          isRussian
          ? "Не удалось прочитать SKILL.md. Нужен непустой Markdown в UTF-8 до 32 КБ."
          : "Choose a nonempty UTF-8 SKILL.md under 32 KB."
      }
    }
    .fileExporter(
      isPresented: $exporting, document: export.map { SkillMarkdownExport(text: $0.markdown) },
      contentType: skillMarkdownType, defaultFilename: exportName
    ) { result in
      if case .failure = result { issue = tr("Could not export skill") }
    }
    .confirmationDialog(
      tr("Delete this skill?"),
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
      presenting: deleting
    ) { skill in
      Button(tr("Delete"), role: .destructive) {
        store.data.skills = skills.filter { $0.id != skill.id }
        var chats = store.data.chats
        for index in chats.indices { chats[index].activeSkillIDs?.remove(skill.id) }
        store.data.chats = chats
        if selectedID == skill.id.uuidString { selectedID = nil }
        store.flush()
      }
    }
  }

  private var header: some View {
    HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 4) {
        Text(isRussian ? "Навыки" : "Skills").font(.system(size: 24, weight: .semibold))
        Text(
          isRussian
            ? "Инструкции для повторяемых задач" : "Reusable instructions for recurring tasks"
        )
        .font(.system(size: 12)).foregroundStyle(.secondary)
        .lineLimit(1)
      }
      Spacer(minLength: 4)
      Menu {
        Button {
          draft = BimpySkill()
        } label: {
          Label(
            isRussian ? "Написать инструкцию" : "Write instructions",
            systemImage: "square.and.pencil")
        }
        Button {
          chooseImport(folder: false)
        } label: {
          Label("SKILL.md", systemImage: "doc.badge.plus")
        }
        Button {
          chooseImport(folder: true)
        } label: {
          Label(
            isRussian ? "Из папки навыка" : "From skill folder", systemImage: "folder.badge.plus")
        }
        Divider()
        Button {
          selectTab(.local)
        } label: {
          Label(isRussian ? "Найти на Mac" : "Find on Mac", systemImage: "desktopcomputer")
        }
      } label: {
        Label(isRussian ? "Добавить" : "Add", systemImage: "plus")
          .font(.system(size: 13, weight: .medium))
      }
      .fixedSize()
      .controlSize(.large)
      if !embedded {
        Button {
          close()
        } label: {
          Image(systemName: "xmark").frame(width: 40, height: 40)
        }
        .buttonStyle(.plain).help(tr("Done")).accessibilityLabel(tr("Done"))
        .keyboardShortcut(.cancelAction)
      }
    }
    .padding(.horizontal, 18).padding(.vertical, 16)
  }

  private var navigation: some View {
    HStack(spacing: 6) {
      ForEach(LibraryTab.allCases, id: \.self) { item in
        Button {
          selectTab(item)
        } label: {
          HStack(spacing: 6) {
            Image(systemName: item.icon)
            Text(item.title).font(.system(size: 13, weight: tab == item ? .medium : .regular))
            if item == .active, !activeIDs.isEmpty {
              Text(String(activeIDs.count)).font(.caption.monospacedDigit()).foregroundStyle(
                .secondary)
            }
          }
          .padding(.horizontal, 10)
          .frame(height: 40)
          .background(
            tab == item ? Color.primary.opacity(0.08) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8)
          )
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tab == item ? .isSelected : [])
      }
      Spacer(minLength: 0)
      if tab == .local {
        Button {
          scan()
        } label: {
          Image(systemName: "arrow.clockwise").frame(width: 40, height: 40)
        }
        .buttonStyle(.plain).disabled(scanning)
        .help(isRussian ? "Обновить список" : "Refresh list")
      }
    }.padding(.horizontal, 12).padding(.vertical, 4)
  }

  private var listPane: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(tr("Search skills"), text: $query).textFieldStyle(.plain)
        if !query.isEmpty {
          Button {
            query = ""
          } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
          }
          .buttonStyle(.plain).help(isRussian ? "Очистить" : "Clear")
        }
      }
      .padding(.horizontal, 10).frame(height: 40)
      .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
      .padding(12)
      if tab == .local {
        if scanning {
          Spacer()
          ProgressView().frame(maxWidth: .infinity)
          Spacer()
        } else if visibleCatalog.isEmpty {
          emptyList
        } else {
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
              ForEach(visibleCatalog) { candidate in
                candidateRow(candidate)
              }
            }.padding(.horizontal, 8)
          }
        }
      } else if visibleSkills.isEmpty {
        emptyList
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(visibleSkills) { skill in
              skillRow(skill)
            }
          }.padding(.horizontal, 8)
        }
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var emptyList: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(emptyTitle).font(.system(size: 15, weight: .medium))
      Text(emptyMessage).font(.system(size: 13)).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      if query.isEmpty {
        switch tab {
        case .library:
          Button {
            selectTab(.local)
          } label: {
            Label(isRussian ? "Найти на Mac" : "Find on Mac", systemImage: "desktopcomputer")
          }
          Button {
            chooseImport(folder: false)
          } label: {
            Label(isRussian ? "Импорт SKILL.md" : "Import SKILL.md", systemImage: "doc.badge.plus")
          }
        case .active:
          Button(isRussian ? "Открыть мои навыки" : "Open my skills") { selectTab(.library) }
        case .local:
          Button(isRussian ? "Выбрать папку" : "Choose folder") { chooseImport(folder: true) }
          Button(isRussian ? "Импорт SKILL.md" : "Import SKILL.md") { chooseImport(folder: false) }
          Button(isRussian ? "Написать инструкцию" : "Write instructions") { draft = BimpySkill() }
        }
      }
      Spacer(minLength: 0)
    }
    .padding(18).frame(maxWidth: .infinity, alignment: .topLeading)
  }

  private var emptyTitle: String {
    if !query.isEmpty { return isRussian ? "Совпадений нет" : "No results" }
    switch tab {
    case .library: return isRussian ? "Добавьте первый навык" : "Add your first skill"
    case .active: return isRussian ? "Нет активных навыков" : "No active skills"
    case .local: return isRussian ? "Навыки не найдены" : "No local skills found"
    }
  }

  private var emptyMessage: String {
    if !query.isEmpty { return isRussian ? "Попробуйте другое название." : "Try another search." }
    switch tab {
    case .library:
      return isRussian
        ? "Импортируйте готовый SKILL.md или создайте свою инструкцию."
        : "Import a SKILL.md or create your own instructions."
    case .active:
      return isRussian
        ? "Выберите навык в библиотеке и включите его для текущего чата."
        : "Choose a skill in your library and enable it for this chat."
    case .local:
      return isRussian
        ? "Проверьте папку с вашими навыками вручную." : "Choose your skills folder manually."
    }
  }

  private func skillRow(_ skill: BimpySkill) -> some View {
    row(
      id: skill.id.uuidString, name: skill.name,
      subtitle: scopeLabel(skill), active: activeIDs.contains(skill.id), disabled: !skill.enabled)
  }

  private func candidateRow(_ candidate: SkillCandidate) -> some View {
    row(
      id: candidate.id, name: candidate.name,
      subtitle: installed(candidate) == nil
        ? candidate.source : candidate.source + (isRussian ? " · добавлен" : " · imported"),
      active: false, disabled: false)
  }

  private func row(id: String, name: String, subtitle: String, active: Bool, disabled: Bool)
    -> some View
  {
    Button {
      selectedID = id
    } label: {
      HStack(spacing: 10) {
        Image(systemName: "doc.text")
          .font(.system(size: 16)).frame(width: 34, height: 34)
          .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
          .foregroundStyle(disabled ? Color.secondary : Color.primary)
        VStack(alignment: .leading, spacing: 4) {
          Text(name).font(.system(size: 14, weight: .medium)).lineLimit(1)
          Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer(minLength: 0)
        if active {
          Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.clay)
            .accessibilityLabel(isRussian ? "Активен" : "Active")
        } else if disabled {
          Image(systemName: "pause.circle").foregroundStyle(.secondary)
            .accessibilityLabel(tr("Disabled"))
        }
      }
      .padding(8).frame(minHeight: 52)
      .background(
        selectedID == id ? Color.primary.opacity(0.08) : Color.clear,
        in: RoundedRectangle(cornerRadius: 10)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selectedID == id ? .isSelected : [])
  }

  @ViewBuilder private var detailPane: some View {
    if let skill = selectedSkill {
      savedDetail(skill)
    } else if let candidate = selectedCandidate {
      candidateDetail(candidate)
    } else {
      VStack(alignment: .leading, spacing: 9) {
        Image(systemName: "doc.text.magnifyingglass").font(.system(size: 24)).foregroundStyle(
          .secondary)
        Text(isRussian ? "Выберите навык" : "Choose a skill").font(
          .system(size: 18, weight: .medium))
        Text(
          isRussian
            ? "Здесь можно проверить инструкцию и включить её для чата."
            : "Review instructions and choose whether to enable them for a chat."
        )
        .font(.system(size: 13)).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        Spacer()
      }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }

  private func savedDetail(_ skill: BimpySkill) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        HStack(alignment: .top) {
          VStack(alignment: .leading, spacing: 6) {
            Text(skill.name).font(.system(size: 22, weight: .semibold)).textSelection(.enabled)
            Text(scopeLabel(skill)).font(.system(size: 12)).foregroundStyle(.secondary)
          }
          Spacer(minLength: 8)
          Menu {
            Button(tr("Edit")) { draft = skill }
            Button(isRussian ? "Создать копию" : "Duplicate") {
              var copy = skill
              copy.id = UUID()
              copy.name += isRussian ? " · копия" : " · copy"
              draft = copy
            }
            Button(tr(skill.enabled ? "Disable skill" : "Enable skill")) {
              var updated = skill
              updated.enabled.toggle()
              if !save(updated) { issue = tr("Could not save skill") }
            }
            Button(tr("Export Markdown")) {
              export = skill
              exporting = true
            }
            Divider()
            Button(tr("Delete"), role: .destructive) { deleting = skill }
          } label: {
            Image(systemName: "ellipsis").frame(width: 30, height: 30)
          }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel(tr("Skill actions"))
        }
        let metadata = SkillMetadata(markdown: skill.markdown, fallback: skill.name)
        if !metadata.description.isEmpty {
          Text(metadata.description).font(.system(size: 14)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        contextControls(skill)
        Divider()
        markdownPreview(skill.markdown)
        if !skill.files.isEmpty {
          Text(tr("Read-only references")).font(.system(size: 14, weight: .medium))
          ForEach(skill.files) { file in
            HStack(spacing: 8) {
              Image(systemName: "doc.text").foregroundStyle(.secondary)
              Text(file.name).lineLimit(1)
              Spacer()
              Text(
                ByteCountFormatter.string(
                  fromByteCount: Int64(file.text.utf8.count), countStyle: .file)
              )
              .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
          }
        }
      }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func contextControls(_ skill: BimpySkill) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      if let chat, skill.isAvailable(in: chat) {
        let shared = !chat.temporary && store.data.projects.first { $0.id == chat.project }?.sharedSkills?.contains(skill.id) == true
        let active = shared || activeIDs.contains(skill.id)
        HStack(alignment: .center) {
          VStack(alignment: .leading, spacing: 4) {
            Text(isRussian ? "Использовать в чате" : "Use in chat").font(
              .system(size: 13, weight: .medium))
            Text(chat.label).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer()
          Toggle(
            "",
            isOn: Binding(
              get: { active },
              set: { setActive($0, skill: skill) })
          )
          .labelsHidden().toggleStyle(.switch).accessibilityLabel(tr("Active in this chat")).disabled(shared)
        }
        if shared {
          Text(isRussian ? "Включено для всего проекта" : "Enabled for the entire project").foregroundStyle(.secondary)
        }
        if active {
          let plan = store.contextPlan(chat, for: store.choice(chat.choice), excluding: [])
          let id = "skill-" + skill.id.uuidString
          let includes = plan.entries.first(where: { $0.id == id })?.included == true
          let references = plan.entries.filter { $0.id.hasPrefix(id + "-file-") && $0.included }
            .count
          Label(
            includes
              ? (isRussian ? "Инструкция помещается в контекст" : "Instructions fit the context")
              : (isRussian
                ? "Инструкция не помещается в текущий контекст"
                : "Instructions exceed the current context"),
            systemImage: includes ? "checkmark.circle" : "exclamationmark.triangle"
          )
          .font(.system(size: 12))
          .foregroundStyle(includes ? Color.secondary : Color.orange)
          if !skill.files.isEmpty {
            Text(
              isRussian
                ? "Файлы в контексте: \(references) из \(skill.files.count)"
                : "References in context: \(references) of \(skill.files.count)"
            )
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
          }
          Text(
            isRussian
              ? "Предварительная оценка без ручных исключений. Состав запроса может измениться."
              : "Estimate before manual exclusions. Request context can change."
          )
          .font(.caption).foregroundStyle(.secondary)
        } else {
          Text(
            isRussian
              ? "Инструкция и выбранные файлы будут передаваться модели в этом чате."
              : "Instructions and selected references can be sent to the model in this chat."
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      } else if !skill.enabled {
        HStack {
          Label(tr("Disabled"), systemImage: "pause.circle")
          Spacer()
          Button(tr("Enable skill")) {
            var updated = skill
            updated.enabled = true
            _ = save(updated)
          }
        }
      } else {
        Text(
          chat == nil
            ? (isRussian
              ? "Откройте чат, чтобы применить навык." : "Open a chat to apply this skill.")
            : (isRussian
              ? "Навык доступен только в своём проекте."
              : "This skill is available in its own project.")
        )
        .font(.system(size: 13)).foregroundStyle(.secondary)
      }
    }.padding(12).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
  }

  private func candidateDetail(_ candidate: SkillCandidate) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Text(candidate.name).font(.system(size: 22, weight: .semibold))
        HStack(spacing: 6) {
          Image(systemName: "folder").foregroundStyle(.secondary)
          Text(candidate.source).foregroundStyle(.secondary)
        }.font(.system(size: 12))
        if !candidate.description.isEmpty {
          Text(candidate.description).font(.system(size: 14)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        if let existing = installed(candidate) {
          Button(isRussian ? "Открыть в библиотеке" : "Open in library") {
            tab = .library
            query = ""
            selectedID = existing.id.uuidString
          }.controlSize(.large)
        } else {
          Button {
            prepareImport(candidate)
          } label: {
            Label(isRussian ? "Добавить в библиотеку" : "Add to library", systemImage: "plus")
          }.buttonStyle(.borderedProminent).controlSize(.large)
        }
        Text(
          isRussian
            ? "Импортируется копия SKILL.md. Скрипты не запускаются, файлы подключаются вручную. Навык не активируется автоматически."
            : "Imports a copy of SKILL.md. Scripts are never run, references must be added explicitly, and the skill is not activated automatically."
        )
        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(
          horizontal: false, vertical: true)
        Divider()
        markdownPreview(candidate.markdown)
      }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func markdownPreview(_ markdown: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(isRussian ? "Инструкция" : "Instructions")
          .font(.system(size: 14, weight: .medium))
        Spacer()
        Text(
          ByteCountFormatter.string(fromByteCount: Int64(markdown.utf8.count), countStyle: .file)
        )
        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
      }
      Text(markdown).font(.system(size: 12, design: .monospaced))
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
    }
  }

  private func close() {
    if let onClose { onClose() } else { dismiss() }
  }

  private func chooseImport(folder: Bool) {
    importingFolder = folder
    importing = true
  }

  private func selectTab(_ item: LibraryTab) {
    guard tab != item else { return }
    tab = item
    query = ""
    selectedID = nil
    issue = ""
    if item == .local && !discovered { scan() }
  }

  private func scan() {
    guard !scanning else { return }
    scanning = true
    issue = ""
    Task {
      let found = await Task.detached(priority: .userInitiated) {
        LocalSkillCatalog.scan(maxBytes: BimpySkill.maximumMarkdownBytes)
      }.value
      catalog = found
      discovered = true
      scanning = false
      if let selectedID, !catalog.contains(where: { $0.id == selectedID }) { self.selectedID = nil }
    }
  }

  private func installed(_ candidate: SkillCandidate) -> BimpySkill? {
    skills.first { $0.markdown == candidate.markdown }
  }

  private func prepareImport(_ candidate: SkillCandidate) {
    issue = ""
    draft = BimpySkill(name: candidate.name, markdown: candidate.markdown)
  }

  private var exportName: String {
    let source = export?.name ?? "Skill"
    let sanitized = source.map { letter in
      letter.isLetter || letter.isNumber || letter == "-" || letter == "_" ? letter : "-"
    }
    return sanitized.isEmpty ? "Skill" : String(sanitized)
  }

  private func scopeLabel(_ skill: BimpySkill) -> String {
    guard let projectID = skill.projectID else { return isRussian ? "Все проекты" : "All projects" }
    return store.data.projects.first { $0.id == projectID }?.name ?? tr("Project skill")
  }

  private func saveFromEditor(_ skill: BimpySkill) -> Bool {
    guard save(skill) else { return false }
    tab = .library
    query = ""
    selectedID = skill.id.uuidString
    return true
  }

  private func save(_ skill: BimpySkill) -> Bool {
    guard skill.valid,
      !skills.contains(where: {
        $0.id != skill.id && $0.projectID == skill.projectID
          && $0.name.compare(skill.name, options: [.caseInsensitive, .diacriticInsensitive])
            == .orderedSame
      })
    else { return false }
    var next = skills
    if let index = next.firstIndex(where: { $0.id == skill.id }) {
      next[index] = skill
    } else {
      next.append(skill)
    }
    store.data.skills = next
    if !skill.enabled || skill.projectID != nil {
      var chats = store.data.chats
      for index in chats.indices where !skill.isAvailable(in: chats[index]) {
        chats[index].activeSkillIDs?.remove(skill.id)
      }
      store.data.chats = chats
    }
    store.flush()
    return true
  }

  private func setActive(_ active: Bool, skill: BimpySkill) {
    guard let index = store.data.chats.firstIndex(where: { $0.id == chatID }),
      skill.isAvailable(in: store.data.chats[index])
    else { return }
    var ids = store.data.chats[index].activeSkillIDs ?? []
    if active { ids.insert(skill.id) } else { ids.remove(skill.id) }
    store.data.chats[index].activeSkillIDs = ids
    store.flush()
  }
}

private struct BimpySkillEditor: View {
  @Environment(\.dismiss) private var dismiss
  @Local var item: BimpySkill
  let projects: [Project]
  let save: (BimpySkill) -> Bool
  @Local private var importingFile = false
  @Local private var issue = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(isRussian ? "Инструкция навыка" : "Skill instructions").font(
        .system(size: 21, weight: .semibold))
      VStack(alignment: .leading, spacing: 6) {
        Text(tr("Skill name")).font(.system(size: 12, weight: .medium))
        TextField(tr("Skill name"), text: $item.name).textFieldStyle(.roundedBorder)
      }
      Picker(tr("Skill scope"), selection: $item.projectID) {
        Text(isRussian ? "Все проекты" : "All projects").tag(nil as UUID?)
        ForEach(projects) { project in Text(project.name).tag(Optional(project.id)) }
      }
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text(isRussian ? "SKILL.md" : "SKILL.md").font(.system(size: 12, weight: .medium))
          Spacer()
          Text(
            ByteCountFormatter.string(
              fromByteCount: Int64(item.markdown.utf8.count), countStyle: .file) + " / 32 KB"
          )
          .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        TextEditor(text: $item.markdown)
          .font(.system(size: 13, design: .monospaced))
          .frame(minHeight: 170)
          .padding(8)
          .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.12)).allowsHitTesting(
              false)
          }
          .accessibilityLabel(tr("Markdown workflow"))
      }
      HStack {
        Text(tr("Read-only references")).font(.system(size: 13, weight: .medium))
        Spacer()
        Button {
          importingFile = true
        } label: {
          Label(isRussian ? "Добавить файл" : "Add file", systemImage: "paperclip")
        }
        .disabled(item.files.count >= BimpySkill.maximumFiles)
      }
      if !item.files.isEmpty {
        ScrollView {
          VStack(spacing: 6) {
            ForEach(item.files) { file in
              HStack {
                Label(file.name, systemImage: "doc.text").lineLimit(1)
                Spacer()
                Button {
                  item.files.removeAll { $0.id == file.id }
                } label: {
                  Image(systemName: "xmark").frame(width: 40, height: 32)
                }.buttonStyle(.plain).accessibilityLabel(tr("Remove"))
              }
            }
          }
        }.frame(maxHeight: 110)
      }
      Text(
        isRussian
          ? "Файлы и инструкция попадут в запрос только после активации навыка в чате. Исполнения скриптов нет."
          : "Instructions and references are only sent after enabling the skill for a chat. Scripts are never executed."
      )
      .font(.caption).foregroundStyle(.secondary)
      if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.red) }
      Divider()
      HStack {
        Button(tr("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button(tr("Save")) {
          item.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
          if save(item) {
            dismiss()
          } else {
            issue = tr("A skill with this name already exists in this scope")
          }
        }
        .buttonStyle(.borderedProminent)
        .disabled(
          !item.valid || (item.projectID != nil && !projects.contains { $0.id == item.projectID })
        )
        .keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(minWidth: 520, minHeight: 470)
      .fileImporter(
        isPresented: $importingFile, allowedContentTypes: [.plainText, skillMarkdownType, .json]
      ) { result in
        do {
          let url = try result.get()
          let text = try SkillTextImport.read(
            url, maxBytes: BimpySkill.maximumFileBytes,
            extensions: ["txt", "md", "markdown", "json"])
          guard item.files.count < BimpySkill.maximumFiles else { return }
          guard !item.files.contains(where: { $0.name == url.lastPathComponent && $0.text == text })
          else { return }
          item.files.append(.init(name: url.lastPathComponent, text: text))
          issue = ""
        } catch { issue = tr("Could not read UTF-8 reference file") }
      }
  }
}
