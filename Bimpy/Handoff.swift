import SwiftUI

struct ModelHandoffView: View {
  let source: Chat
  let choices: [Choice]
  let openBranch: (Chat) -> Void
  @Local var text: String
  @Local private var destination = ""
  @Local private var keepProject = false
  @Environment(\.dismiss) private var dismiss

  private var choice: Choice? { choices.first { $0.id == destination } }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(tr("Model Handoff")).font(.headline)
      Text(tr("Review the handoff before opening a new chat. Nothing is sent now."))
        .foregroundStyle(.secondary)
      Picker(tr("Destination model"), selection: $destination) {
        Text(tr("Choose model")).tag("")
        ForEach(choices) { c in Text(c.account.name + " · " + c.title).tag(c.id) }
      }
      if source.project != nil {
        Toggle(tr("Keep the project linked"), isOn: $keepProject)
        if keepProject {
          Text(tr("Project material can be included when you send the next request."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      TextEditor(text: $text).font(.bimpyMono).frame(minHeight: 230)
        .accessibilityLabel(tr("Handoff text"))
      HStack {
        Button(tr("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button(tr("Open handoff as draft")) {
          guard let choice else { return }
          openBranch(HandoffPackage.branch(from: source, choice: choice, text: text,
                                           keepProject: keepProject))
          dismiss()
        }.keyboardShortcut(.defaultAction)
          .disabled(choice == nil || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }.padding(24).frame(minWidth: 570, minHeight: 395)
  }
}
