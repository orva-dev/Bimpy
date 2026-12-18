import SwiftUI
import UniformTypeIdentifiers

struct Studio: View {
  @ObservedObject var store: Store
  let connect: () -> Void
  @Environment(\.dismiss) var dismiss
  @Local private var prompt = ""
  @Local private var source = ""
  @Local private var video = true
  @Local private var request: Task<Void, Never>?
  @Local private var confirm = false
  @Local private var result: Data?
  @Local private var issue = ""
  var choices: [Choice] {
    store.data.accounts.flatMap { c -> [Choice] in
      if c.brand == .google {
        return
          (video ? ["gemini-omni-1.2-flash"] : ["gemini-3.1-flash-image", "gemini-3-pro-image"]).map
        { Choice(account: c, model: $0) }
      }
      if !video && c.brand.agent {
        return c.options.filter { store.data.hidden?.contains($0.id) != true }
      }
      return []
    }
  }
  var current: Choice? { choices.first { $0.id == source } ?? choices.first }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(isRussian ? "Медиастудия" : "Studio").font(.title2)
        Spacer()
        Button(tr("Done")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Picker("", selection: $video) {
        Text(isRussian ? "Изображение" : "Image").tag(false)
        Text(isRussian ? "Видео" : "Video").tag(true)
      }.labelsHidden().pickerStyle(.segmented).disabled(request != nil)
        .onChange(of: video) {
          source = ""
          result = nil
          issue = ""
        }
      if let c = current {
        Picker(tr("Models"), selection: Binding(get: { current?.id ?? "" }, set: { source = $0 })) {
          ForEach(choices) { m in Text(m.account.name + " · " + m.model).tag(m.id) }
        }.disabled(request != nil)
        TextField(
          isRussian
            ? "Опишите сцену, свет и композицию" : "Describe the scene, lighting and composition",
          text: $prompt, axis: .vertical
        )
        .lineLimit(4...7).textFieldStyle(.plain).padding(14).background(
          .primary.opacity(0.05), in: .rect(cornerRadius: 12)
        ).disabled(request != nil)
        HStack {
          Text(
            c.account.brand.agent
              ? (isRussian ? "Нужен инструмент генерации в CLI" : "Requires CLI image generation")
              : tr("API billing is separate from subscriptions.")
          ).font(.caption).foregroundStyle(.secondary)
          Spacer()
          if let request {
            ProgressView().controlSize(.small)
            Button(tr("Cancel")) { request.cancel() }
          } else {
            Button(isRussian ? "Создать" : "Generate") {
              if c.account.brand.agent { run(c) } else { confirm = true }
            }.buttonStyle(.borderedProminent).disabled(
              prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }.alert(tr("Confirm paid API requests"), isPresented: $confirm) {
          Button(tr("Cancel"), role: .cancel) {}
          Button(tr("Send")) { run(c) }
        } message: {
          Text(c.model + " · " + tr("API billing is separate from subscriptions."))
        }
      } else {
        Text(
          video
            ? (isRussian ? "Для видео подключите Gemini API" : "Connect Gemini API for video")
            : (isRussian
              ? "Подключите Codex, Antigravity или Gemini API"
              : "Connect Codex, Antigravity or Gemini API")
        ).foregroundStyle(.secondary)
        Button(tr("Add connection"), action: connect)
      }
      if !issue.isEmpty { Text(issue).foregroundStyle(.red).textSelection(.enabled) }
      if let result {
        if !video, let image = NSImage(data: result) {
          Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 210)
        }
        Button(isRussian ? "Сохранить файл…" : "Save file…") { save(result) }
      }
      Spacer(minLength: 0)
      Divider()
      HStack {
        Button(tr("Connections"), action: connect)
        Spacer()
        Link("Google Flow ↗", destination: URL(string: "https://labs.google/fx/tools/flow")!)
        Link("ChatGPT ↗", destination: URL(string: "https://chatgpt.com/")!)
      }.disabled(request != nil)
    }.padding(24).frame(width: 610, height: 590).onDisappear { request?.cancel() }
  }
  func save(_ bytes: Data) {
    let panel = NSSavePanel()
    let jpeg = bytes.starts(with: [0xff, 0xd8])
    panel.allowedContentTypes = [video ? .mpeg4Movie : jpeg ? .jpeg : .png]
    panel.nameFieldStringValue = video ? "Bimpy.mp4" : jpeg ? "Bimpy.jpg" : "Bimpy.png"
    if panel.runModal() == .OK, let url = panel.url {
      do { try bytes.write(to: url, options: .atomic) } catch { issue = error.localizedDescription }
    }
  }
  func run(_ c: Choice) {
    issue = ""
    result = nil
    request = Task {
      defer { request = nil }
      do {
        let bytes = try await Media.generate(c, prompt: prompt, video: video)
        try Task.checkCancellation()
        guard video ? bytes.dropFirst(4).starts(with: "ftyp".utf8) : NSImage(data: bytes) != nil
        else { throw Issue.message("Invalid media") }
        result = bytes
      } catch Issue.message(let key) { if !Task.isCancelled { issue = tr(key) } } catch {
        if !Task.isCancelled { issue = error.localizedDescription }
      }
    }
  }
}
