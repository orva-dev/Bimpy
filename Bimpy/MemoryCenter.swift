import SwiftUI
import UniformTypeIdentifiers

private struct MemoryExport: FileDocument {
  static let readableContentTypes: [UTType] = [.json]
  let records: [MemoryRecord]
  init(records: [MemoryRecord]) { self.records = records }
  init(configuration: ReadConfiguration) throws {
    guard let bytes = configuration.file.regularFileContents else {
      throw CocoaError(.fileReadCorruptFile)
    }
    records = try JSONDecoder().decode([MemoryRecord].self, from: bytes)
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return FileWrapper(regularFileWithContents: try encoder.encode(records))
  }
}

struct MemoryCenter: View {
  @ObservedObject var store: Store
  let chat: Chat
  var embedded = false
  var onDraftChanged: ((Bool) -> Void)? = nil
  @Environment(\.dismiss) private var dismiss
  @Local private var query = ""
  @Local private var selected: UUID?
  @Local private var draft: MemoryRecord?
  @Local private var deleting: MemoryRecord?
  @Local private var pendingSelection: UUID?
  @Local private var discardAction: Int = 0
  @Local private var confirmDiscard = false
  @Local private var exporting = false
  @Local private var importing = false
  @Local private var privacy = false
  @Local private var issue = ""
  @Local private var notice = ""
  @Local private var filter = 0
  @Local private var page = 0
  @Local private var useCurrentDraft = true
  @Local private var testPrompt = ""

  private func t(_ ru: String, _ en: String) -> String { isRussian ? ru : en }
  private var records: [MemoryRecord] { store.data.memories ?? [] }
  private var currentProject: Project? { store.data.projects.first { $0.id == chat.project } }
  private var selectedRecord: MemoryRecord? { records.first { $0.id == selected } }
  private var shareCount: Int { records.filter(\.shareWithModels).count }
  private var visible: [MemoryRecord] {
    records.filter { item in
      let matches =
        filter == 0 || (filter == 1 && item.projectID == nil)
        || (filter == 2 && item.projectID != nil) || (filter == 3 && item.pinned)
        || (filter == 4 && !item.shareWithModels)
      return matches
        && (query.isEmpty || item.text.localizedCaseInsensitiveContains(query)
          || metadata(item).localizedCaseInsensitiveContains(query))
    }.sorted {
      if $0.pinned != $1.pinned { return $0.pinned }
      return $0.updatedAt > $1.updatedAt
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      if page == 0 {
        GeometryReader { geo in
          if geo.size.width >= 680 {
            HStack(spacing: 0) {
              list.frame(width: min(320, max(240, geo.size.width * 0.39)))
              Divider()
              detail(compact: false)
            }
          } else if selected != nil || draft != nil {
            detail(compact: true)
          } else {
            list
          }
        }
      } else {
        preview
      }
      if !issue.isEmpty || !notice.isEmpty {
        Divider()
        HStack(spacing: 8) {
          Image(systemName: issue.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
          Text(issue.isEmpty ? notice : issue).font(.system(size: 12))
          Spacer()
          Button {
            issue = ""
            notice = ""
          } label: {
            Image(systemName: "xmark")
          }
          .buttonStyle(.plain)
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .foregroundStyle(issue.isEmpty ? Color.secondary : Color.red)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .frame(minWidth: embedded ? 0 : 780, minHeight: embedded ? 0 : 530)
    .background(Color(nsColor: .windowBackgroundColor))
    .onChange(of: draft != nil, initial: true) { _, editing in onDraftChanged?(editing) }
    .confirmationDialog(
      t("Удалить запись?", "Delete this memory?"),
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
      presenting: deleting
    ) { item in
      Button(tr("Delete"), role: .destructive) {
        store.data.memories = records.filter { $0.id != item.id }
        if selected == item.id {
          selected = nil
          draft = nil
        }
        store.flush()
        deleting = nil
      }
    } message: { item in
      Text(item.text).lineLimit(4)
    }
    .confirmationDialog(
      t("Отменить несохранённые изменения?", "Discard unsaved changes?"),
      isPresented: $confirmDiscard, titleVisibility: .visible
    ) {
      Button(t("Не сохранять", "Discard changes"), role: .destructive) {
        draft = nil
        switch discardAction {
        case 1: create()
        case 2: selected = nil
        case 3: dismiss()
        case 4: page = 1
        default: selected = pendingSelection
        }
      }
      Button(tr("Cancel"), role: .cancel) {}
    }
    .fileExporter(
      isPresented: $exporting, document: MemoryExport(records: records),
      contentType: .json, defaultFilename: "Bimpy-Memory"
    ) { result in
      if case .failure = result { issue = tr("Could not export memories") }
    }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
      importMemories(result)
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .center, spacing: 8) {
        VStack(alignment: .leading, spacing: 4) {
          Text(t("Память", "Memory")).font(.system(size: 23, weight: .medium))
          Text(t("Сохранённые факты и предпочтения", "Saved facts and preferences"))
            .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        Spacer(minLength: 4)
        Button {
          privacy = true
        } label: {
          Image(systemName: "lock.shield").frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
        .help(t("Доступ к памяти", "Memory privacy"))
        .accessibilityLabel(t("Доступ к памяти", "Memory privacy"))
        .popover(isPresented: $privacy, arrowEdge: .bottom) { privacyPanel }
        Menu {
          Button(tr("Import memories")) { importing = true }
          Button(tr("Export memories")) { exporting = true }.disabled(records.isEmpty)
        } label: {
          Image(systemName: "ellipsis").frame(width: 28, height: 34)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help(t("Импорт и экспорт", "Import and export"))
        Button {
          if draft != nil { askDiscard(1) } else { create() }
        } label: {
          Label(t("Новая запись", "New memory"), systemImage: "plus")
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 10).frame(height: 32)
        }.buttonStyle(.borderedProminent).tint(.clay)
        if !embedded {
          Button {
            if draft != nil { askDiscard(3) } else { dismiss() }
          } label: {
            Image(systemName: "xmark").frame(width: 34, height: 34)
          }.buttonStyle(.plain).help(tr("Done")).accessibilityLabel(tr("Done"))
        }
      }
      HStack(spacing: 18) {
        tab(t("Записи", "Memories"), value: 0)
        tab(t("Проверить контекст", "Preview context"), value: 1)
        Spacer()
        Text(String(shareCount) + t(" с доступом", " shareable"))
          .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
      }
    }.padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 10)
  }

  private func tab(_ title: String, value: Int) -> some View {
    Button {
      if value == 1 && draft != nil { askDiscard(4) } else { page = value }
    } label: {
      VStack(spacing: 7) {
        Text(title).font(.system(size: 13, weight: page == value ? .medium : .regular))
          .foregroundStyle(page == value ? Color.primary : Color.secondary)
          .frame(height: 24)
        Rectangle().fill(page == value ? Color.clay : Color.clear).frame(height: 2)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain)
      .accessibilityAddTraits(page == value ? .isSelected : [])
  }

  private var list: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(t("Поиск по памяти", "Search memories"), text: $query).textFieldStyle(.plain)
        if !query.isEmpty {
          Button {
            query = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
          }
          .buttonStyle(.plain).foregroundStyle(.secondary)
        }
      }.padding(9).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
      HStack {
        Text("\(visible.count) " + t("из", "of") + " \(records.count)")
          .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
        Spacer()
        Menu {
          Button(t("Все записи", "All memories")) { filter = 0 }
          Button(t("Общие", "Global")) { filter = 1 }
          Button(t("Проектные", "Project")) { filter = 2 }
          Button(t("Закреплённые", "Pinned")) { filter = 3 }
          Button(t("Только локальные", "Local only")) { filter = 4 }
        } label: {
          Label(
            [
              t("Все", "All"), t("Общие", "Global"), t("Проекты", "Projects"),
              t("Закреплённые", "Pinned"), t("Локальные", "Local"),
            ][filter], systemImage: "line.3.horizontal.decrease"
          )
          .font(.system(size: 12))
        }.menuStyle(.borderlessButton).fixedSize()
      }
      if visible.isEmpty {
        VStack(alignment: .leading, spacing: 10) {
          if records.isEmpty {
            Image(systemName: "text.page").font(.system(size: 24)).foregroundStyle(.secondary)
            Text(t("Пока нет записей", "No memories yet")).font(.system(size: 14, weight: .medium))
            Text(
              t(
                "Сохраняйте то, что пригодится в следующих диалогах.",
                "Save facts that will be useful in future chats.")
            )
            .font(.system(size: 12)).foregroundStyle(.secondary)
            Button(t("Добавить первую запись", "Add your first memory")) { requestCreate() }
              .buttonStyle(.link)
          } else {
            Text(t("Ничего не найдено", "No matches")).font(.system(size: 14, weight: .medium))
            Button(t("Сбросить фильтр", "Reset filters")) {
              query = ""
              filter = 0
            }.buttonStyle(.link)
          }
          Spacer()
        }.padding(.vertical, 16)
      } else {
        ScrollView {
          LazyVStack(spacing: 4) {
            ForEach(visible) { item in row(item) }
          }
        }
      }
    }
    .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(.primary.opacity(0.025))
  }

  private func row(_ item: MemoryRecord) -> some View {
    Button {
      if draft != nil && selected != item.id {
        pendingSelection = item.id
        askDiscard(0)
      } else if draft == nil {
        selected = item.id
      }
    } label: {
      HStack(alignment: .top, spacing: 10) {
        Image(systemName: item.projectID == nil ? "text.bubble" : "folder")
          .font(.system(size: 15)).foregroundStyle(.secondary).frame(width: 18)
        VStack(alignment: .leading, spacing: 5) {
          Text(item.text).font(.system(size: 13, weight: .medium)).lineLimit(2)
            .foregroundStyle(.primary)
          HStack(spacing: 5) {
            Text(scopeName(item)).lineLimit(1)
            Image(systemName: item.shareWithModels ? "arrow.up.right.square" : "lock")
          }.font(.system(size: 11)).foregroundStyle(.secondary)
        }
        Spacer(minLength: 2)
        if item.pinned {
          Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.secondary)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
          selected == item.id ? Color.primary.opacity(0.08) : Color.clear,
          in: RoundedRectangle(cornerRadius: 8)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
      .accessibilityAddTraits(selected == item.id ? .isSelected : [])
      .contextMenu {
        Button(item.pinned ? t("Открепить", "Unpin") : t("Закрепить", "Pin")) { togglePin(item) }
        Button(t("Копировать", "Copy")) { copyText(item.text) }
        Button(tr("Delete"), role: .destructive) { deleting = item }
      }
  }

  private func detail(compact: Bool) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      if compact {
        Button {
          if draft != nil { askDiscard(2) } else { selected = nil }
        } label: {
          Label(t("Все записи", "All memories"), systemImage: "chevron.left")
        }
        .buttonStyle(.plain).padding(16)
        Divider()
      }
      if let value = draft {
        editor(value)
      } else if let item = selectedRecord {
        readDetail(item)
      } else {
        emptyDetail
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var emptyDetail: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Text(
          records.isEmpty
            ? t("Помощник помнит то, что важно", "Keep what matters")
            : t("Выберите запись", "Select a memory")
        )
        .font(.system(size: 22, weight: .medium))
        Text(
          t(
            "Память помогает переносить полезные факты между диалогами и моделями. Решение о доступе всегда остаётся за вами.",
            "Memory carries useful facts across conversations and models. You control access to every saved item."
          )
        )
        .font(.system(size: 13)).foregroundStyle(.secondary).lineSpacing(4)
        if records.isEmpty {
          VStack(alignment: .leading, spacing: 12) {
            Text(t("Что можно сохранить", "What to save")).font(.system(size: 13, weight: .medium))
            example(
              "person.crop.circle", t("Предпочтения", "Preferences"),
              t("«Отвечай кратко и по делу»", "“Keep replies concise”"))
            Divider()
            example(
              "folder", t("Факты о проекте", "Project details"),
              t("«Макеты для iOS ведём в Figma»", "“We design iOS screens in Figma”"))
            Divider()
            example(
              "text.quote", t("Стандарт работы", "Working agreements"),
              t(
                "«Сначала покажи план, потом внеси изменения»",
                "“Show a plan before making changes”"))
          }.padding(16).overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.09))
          }
          Button(t("Добавить запись", "Add memory")) { requestCreate() }
            .buttonStyle(.borderedProminent).tint(.clay)
        }
        Divider()
        Label(
          t(
            "Записи остаются на Mac, пока вы не дадите доступ моделям.",
            "Records stay on this Mac until you allow model access."),
          systemImage: "lock.shield"
        ).font(.system(size: 12)).foregroundStyle(.secondary)
      }.padding(24).frame(maxWidth: 560, alignment: .leading)
    }
  }

  private func example(_ icon: String, _ title: String, _ detail: String) -> some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: icon).font(.system(size: 16)).frame(width: 22).foregroundStyle(.secondary)
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.system(size: 13, weight: .medium))
        Text(detail).font(.system(size: 13)).foregroundStyle(.secondary)
      }
    }
  }

  private func readDetail(_ item: MemoryRecord) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        HStack {
          Label(scopeName(item), systemImage: item.projectID == nil ? "globe" : "folder")
            .font(.system(size: 12)).foregroundStyle(.secondary)
          Spacer()
          Button {
            togglePin(item)
          } label: {
            Image(systemName: item.pinned ? "pin.fill" : "pin").frame(width: 34, height: 34)
          }
          .buttonStyle(.plain).help(item.pinned ? t("Открепить", "Unpin") : t("Закрепить", "Pin"))
          Button(t("Изменить", "Edit")) { draft = item }.buttonStyle(.bordered)
          Menu {
            Button(t("Копировать", "Copy")) { copyText(item.text) }
            Button(tr("Delete"), role: .destructive) { deleting = item }
          } label: {
            Image(systemName: "ellipsis")
          }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        Text(item.text).font(.system(size: 17)).lineSpacing(5).textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
        Divider()
        VStack(alignment: .leading, spacing: 8) {
          Toggle(
            isOn: Binding(
              get: { item.shareWithModels },
              set: { enabled in
                var next = item
                next.shareWithModels = enabled
                next.updatedAt = Date()
                _ = save(next)
              })
          ) {
            Text(t("Использовать в запросах", "Use in requests")).font(
              .system(size: 13, weight: .medium))
          }.toggleStyle(.switch).tint(.clay)
          Text(
            item.shareWithModels
              ? t(
                "Может попасть в запрос при совпадении слов или закреплении, если хватает места в контексте (до 12 записей).",
                "May be included when words match or it is pinned, if the context budget permits (up to 12 memories)."
              )
              : t(
                "Запись хранится только на Mac. Её содержимое не добавляется в запрос автоматически.",
                "Stored on this Mac. Its content is not automatically included in requests.")
          )
          .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        Divider()
        if let source = store.data.chats.first(where: { $0.id == item.sourceChatID }) {
          field(t("Источник", "Source"), source.label)
        }
        field(
          t("Изменено", "Updated"), item.updatedAt.formatted(date: .abbreviated, time: .shortened))
        Button(t("Проверить в контексте", "Preview in context")) { page = 1 }
          .buttonStyle(.link)
      }.padding(24)
    }
  }

  private func field(_ title: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(title).foregroundStyle(.secondary)
      Spacer(minLength: 12)
      Text(value).multilineTextAlignment(.trailing)
    }.font(.system(size: 12))
  }

  private func editor(_ value: MemoryRecord) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Text(
            records.contains { $0.id == value.id }
              ? t("Изменить запись", "Edit memory") : t("Новая запись", "New memory")
          )
          .font(.system(size: 20, weight: .medium))
          VStack(alignment: .leading, spacing: 6) {
            Text(t("Что нужно запомнить?", "What should be remembered?")).font(
              .system(size: 13, weight: .medium))
            TextEditor(text: Binding(get: { draft?.text ?? "" }, set: { draft?.text = $0 }))
              .font(.system(size: 14)).scrollContentBackground(.hidden).frame(minHeight: 140)
              .padding(8).background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
              .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.12)) }
              .accessibilityLabel(t("Текст записи", "Memory text"))
            Text("\(value.text.utf8.count) / 8 000 " + t("байт", "bytes"))
              .font(.system(size: 11)).monospacedDigit().foregroundStyle(
                value.text.utf8.count > 8000 ? Color.red : Color.secondary
              )
              .frame(maxWidth: .infinity, alignment: .trailing)
          }
          Picker(
            t("Область", "Scope"),
            selection: Binding(get: { draft?.projectID }, set: { draft?.projectID = $0 })
          ) {
            Text(t("Все диалоги", "All chats")).tag(nil as UUID?)
            ForEach(store.data.projects) { project in Text(project.name).tag(Optional(project.id)) }
          }
          Toggle(
            t("Закрепить", "Pin"),
            isOn: Binding(get: { draft?.pinned ?? false }, set: { draft?.pinned = $0 })
          )
          .toggleStyle(.switch).tint(.clay)
          VStack(alignment: .leading, spacing: 8) {
            Toggle(
              t("Разрешить доступ моделям", "Allow model access"),
              isOn: Binding(
                get: { draft?.shareWithModels ?? false }, set: { draft?.shareWithModels = $0 })
            )
            .toggleStyle(.switch).tint(.clay)
            Text(
              t(
                "Запись может попасть в запрос к выбранной модели. Отключите доступ для личных данных.",
                "The record may be sent to the selected model. Keep access off for private information."
              )
            )
            .font(.system(size: 12)).foregroundStyle(.secondary)
          }
        }.padding(24)
      }
      Divider()
      HStack {
        Button(tr("Cancel")) { draft = nil }.keyboardShortcut(.cancelAction)
        Spacer()
        Button(tr("Save")) {
          guard var next = draft else { return }
          next.text = next.text.trimmingCharacters(in: .whitespacesAndNewlines)
          next.updatedAt = Date()
          if save(next) {
            selected = next.id
            draft = nil
            notice = t("Запись сохранена", "Memory saved")
          } else {
            issue = tr("This memory already exists in this scope")
          }
        }.buttonStyle(.borderedProminent).tint(.clay).keyboardShortcut(.defaultAction)
          .disabled(
            value.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              || value.text.utf8.count > 8_000)
      }.padding(16)
    }
  }

  private var privacyPanel: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(t("Доступ к памяти", "Memory privacy")).font(.system(size: 17, weight: .medium))
      VStack(alignment: .leading, spacing: 8) {
        Toggle(
          t("Сохранять по команде «Запомни:»", "Save explicit “remember:” requests"),
          isOn: Binding(
            get: { store.data.explicitMemoryCapture == true },
            set: { enabled in
              store.data.explicitMemoryCapture = enabled
              store.flush()
            })
        ).toggleStyle(.switch).tint(.clay)
        Text(
          t(
            "Bimpy сохраняет подходящие явные команды локально. Для новых записей доступ моделям выключен. Сообщение отправляется модели обычным способом.",
            "Bimpy saves eligible explicit commands locally. New memories start with model access off. The message itself is sent to the model as usual."
          )
        )
        .font(.system(size: 12)).foregroundStyle(.secondary)
      }
      if let project = currentProject {
        Divider()
        Toggle(
          t("Использовать память проекта", "Use project memories"),
          isOn: Binding(
            get: {
              store.data.projects.first { $0.id == project.id }?.memoryEnabled != false
            },
            set: { enabled in
              if let i = store.data.projects.firstIndex(where: { $0.id == project.id }) {
                store.data.projects[i].memoryEnabled = enabled
                store.flush()
              }
            })
        ).toggleStyle(.switch).tint(.clay)
      }
      Divider()
      Label(
        t(
          "Временные чаты не используют сохранённые записи.",
          "Temporary chats do not use saved memories."),
        systemImage: "lock"
      ).font(.system(size: 12)).foregroundStyle(.secondary)
    }.padding(20).frame(width: 340)
  }

  private var preview: some View {
    var sample = chat
    sample.draft = useCurrentDraft ? chat.draft : testPrompt
    let plan = store.contextPlan(sample, for: store.choice(sample.choice), excluding: [])
    let entries = Dictionary(
      uniqueKeysWithValues: plan.entries.filter { $0.id.hasPrefix("saved-memory-") }.map {
        ($0.id, $0)
      })
    let matches = records.filter { entries["saved-memory-" + $0.id.uuidString]?.included == true }
    let omitted = records.filter { item in
      guard let entry = entries["saved-memory-" + item.id.uuidString] else { return false }
      return !entry.included
    }
    return ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        VStack(alignment: .leading, spacing: 8) {
          Text(t("Что попадёт в следующий запрос", "What goes into the next request"))
            .font(.system(size: 20, weight: .medium))
          Text(
            t(
              "Проверка выполняется на Mac. Bimpy выбирает до 12 записей по совпадению слов или закреплению, с учётом доступа, проекта и лимита контекста. Ручные исключения инспектора не учтены.",
              "This preview runs on your Mac. Bimpy selects up to 12 memories by matching words or pins, subject to access, scope and context budget. Inspector exclusions are not applied."
            )
          )
          .font(.system(size: 12)).foregroundStyle(.secondary)
          field(t("Диалог", "Chat"), chat.label)
          field(t("Проект", "Project"), currentProject?.name ?? t("Без проекта", "None"))
          Toggle(
            t("Использовать черновик диалога", "Use current chat draft"), isOn: $useCurrentDraft
          )
          .toggleStyle(.switch).tint(.clay)
          if useCurrentDraft {
            Text(chat.draft.isEmpty ? t("Черновик пуст", "The draft is empty") : chat.draft)
              .font(.system(size: 13)).foregroundStyle(
                chat.draft.isEmpty ? Color.secondary : Color.primary
              )
              .lineLimit(5).frame(maxWidth: .infinity, alignment: .leading)
              .padding(10).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
          } else {
            TextField(
              t("Введите любой запрос для проверки", "Enter a sample request"), text: $testPrompt,
              axis: .vertical
            )
            .textFieldStyle(.plain).lineLimit(2...5).padding(10)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
          }
        }
        Divider()
        if chat.temporary {
          Label(
            t("Временный чат: память отключена", "Temporary chat: memory disabled"),
            systemImage: "lock"
          )
          .font(.system(size: 13, weight: .medium))
        }
        Text(t("Включено", "Included") + " · \(matches.count)").font(
          .system(size: 14, weight: .medium))
        if matches.isEmpty {
          Text(
            t(
              "Ни одна запись не подходит сейчас. Закрепите запись и разрешите доступ, либо попробуйте другой запрос.",
              "No records are included right now. Pin a memory and allow access, or try a different request."
            )
          )
          .font(.system(size: 13)).foregroundStyle(.secondary)
        } else {
          ForEach(matches) { item in
            previewRow(
              item,
              reason: item.pinned
                ? t("Закреплено", "Pinned") : t("Совпадение слов", "Matches words"),
              included: true)
          }
        }
        if !omitted.isEmpty {
          Divider()
          Text(t("Подходит, но не включено", "Matched but excluded") + " · \(omitted.count)").font(
            .system(size: 14, weight: .medium))
          ForEach(omitted) { item in
            previewRow(
              item,
              reason: chat.temporary
                ? t("Временный чат", "Temporary chat")
                : item.shareWithModels
                  ? t("Не хватает места в контексте", "Context budget exceeded")
                  : t("Нет доступа", "Local only"), included: false)
          }
        }
        Text(
          t(
            "Остальные записи не совпали с запросом, не подходят по области или вышли за лимит выбора.",
            "Other records did not match, were outside this scope, or exceeded the selection limit."
          )
        )
        .font(.system(size: 12)).foregroundStyle(.secondary)
      }.padding(24).frame(maxWidth: 720, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func previewRow(_ item: MemoryRecord, reason: String, included: Bool) -> some View {
    Button {
      page = 0
      selected = item.id
      draft = nil
    } label: {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: included ? "checkmark.circle.fill" : "lock.circle")
          .foregroundStyle(included ? Color.clay : Color.secondary)
        VStack(alignment: .leading, spacing: 5) {
          Text(item.text).font(.system(size: 13)).lineLimit(3).foregroundStyle(.primary)
          Text(reason + " · " + scopeName(item)).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        Spacer()
        Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(.secondary)
      }.padding(12).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
  }

  private func scopeName(_ memory: MemoryRecord) -> String {
    store.data.projects.first { $0.id == memory.projectID }?.name
      ?? t(
        memory.projectID == nil ? "Общая" : "Проектная",
        memory.projectID == nil ? "Global" : "Project")
  }
  private func metadata(_ memory: MemoryRecord) -> String {
    [
      scopeName(memory), store.data.chats.first { $0.id == memory.sourceChatID }?.label,
      memory.shareWithModels
        ? t("Доступ модели", "Model access") : t("Только на Mac", "Local only"),
    ]
    .compactMap { $0 }.joined(separator: " · ")
  }
  private func requestCreate() { if draft != nil { askDiscard(1) } else { create() } }
  private func create() {
    page = 0
    selected = nil
    draft = MemoryRecord(
      projectID: currentProject?.id, sourceChatID: chat.temporary ? nil : chat.id)
    issue = ""
    notice = ""
  }
  private func askDiscard(_ action: Int) {
    discardAction = action
    confirmDiscard = true
  }
  private func togglePin(_ item: MemoryRecord) {
    var changed = item
    changed.pinned.toggle()
    changed.updatedAt = Date()
    _ = save(changed)
  }
  private func duplicate(_ item: MemoryRecord, in records: [MemoryRecord]) -> Bool {
    records.contains {
      $0.id != item.id && $0.projectID == item.projectID
        && MemoryRecord.normalized($0.text) == MemoryRecord.normalized(item.text)
    }
  }
  private func save(_ item: MemoryRecord) -> Bool {
    guard !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      item.text.utf8.count <= 8000, !duplicate(item, in: records)
    else { return false }
    var next = records
    if let i = next.firstIndex(where: { $0.id == item.id }) {
      next[i] = item
    } else {
      next.append(item)
    }
    store.data.memories = next
    store.flush()
    issue = ""
    return true
  }

  private func importMemories(_ result: Result<URL, Error>) {
    do {
      let url = try result.get()
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      guard size > 0 && size <= 1_000_000 else { throw CocoaError(.fileReadCorruptFile) }
      let imported = try JSONDecoder().decode([MemoryRecord].self, from: Data(contentsOf: url))
      var merged = records
      for record in imported.prefix(2_000) {
        var item = record
        item.id = UUID()
        item.text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        item.shareWithModels = false
        if let scope = item.projectID, !store.data.projects.contains(where: { $0.id == scope }) {
          continue
        }
        if let origin = item.sourceChatID, !store.data.chats.contains(where: { $0.id == origin }) {
          item.sourceChatID = nil
        }
        if !item.text.isEmpty && item.text.utf8.count <= 8_000 && !duplicate(item, in: merged) {
          merged.append(item)
        }
      }
      let added = merged.count - records.count
      store.data.memories = merged
      store.flush()
      notice =
        t("Импортировано: ", "Imported: ") + String(added)
        + t(" · доступ выключен", " · model access off")
      issue = ""
    } catch { issue = tr("Could not import memories") }
  }
}
