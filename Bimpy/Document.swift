import SwiftUI
import WebKit

struct MarkdownBody: View {
  let text: String, open: (Attachment) -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      ForEach(Array(text.components(separatedBy: "```").enumerated()), id: \.offset) { i, block in
        if i % 2 == 0 {
          prose(block)
        } else {
          let parts = block.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
          let ext = String(parts.first ?? "")
          let code = parts.count > 1 ? String(parts[1]) : block
          VStack(alignment: .leading, spacing: 4) {
            HStack {
              Text(ext).font(.bimpy)
              Spacer()
              Tool("doc.on.doc", "Copy") { copyText(code) }
              Tool("sidebar.right", "Open document") {
                open(Attachment(name: "Bimpy." + ext, body: code))
              }
            }
            ScrollView(.horizontal) {
              Text(highlight(code)).font(.bimpyMono).textSelection(
                .enabled)
            }
          }.padding(12).background(.primary.opacity(0.055), in: .rect(cornerRadius: 12))
        }
      }
    }.textSelection(.enabled).font(.bimpy).lineSpacing(3)
  }
  func highlight(_ code: String) -> AttributedString {
    var result = AttributedString(code)
    let words =
      "let var func return if else guard class struct enum import async await for in switch case break while const function def from export public private true false nil"
    for word in words.split(separator: " ") {
      var rest = result[result.startIndex..<result.endIndex]
      while let range = rest.range(of: String(word), options: .literal) {
        let chars = result.characters
        if (range.lowerBound == chars.startIndex
          || !chars[chars.index(before: range.lowerBound)].isLetter)
          && (range.upperBound == chars.endIndex || !chars[range.upperBound].isLetter)
        {
          result[range].foregroundColor = Color.clay
        }
        rest = result[range.upperBound...]
      }
    }
    return result
  }
  func prose(_ block: String) -> some View {
    let lines = block.components(separatedBy: "\n")
    return VStack(alignment: .leading, spacing: 6) {
      ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
        if line.hasPrefix("|") {
          if i == 0 || !lines[i - 1].hasPrefix("|") {
            let table = Array(lines.dropFirst(i).prefix { $0.hasPrefix("|") })
            ScrollView(.horizontal) {
              Grid(alignment: .leading) {
                ForEach(Array(table.enumerated()), id: \.offset) { j, row in
                  if !row.allSatisfy({ "| :-".contains($0) }) {
                    GridRow {
                      ForEach(Array(row.split(separator: "|").enumerated()), id: \.offset) {
                        _, cell in
                        Text(String(cell)).fontWeight(j == 0 ? .medium : .regular).padding(5)
                      }
                    }
                    Divider()
                  }
                }
              }
            }
          }
        } else if !line.isEmpty {
          let title = line.hasPrefix("#")
          let value =
            title
            ? String(line.drop(while: { $0 == "#" || $0 == " " }))
            : line.hasPrefix("- ") ? "• " + line.dropFirst(2) : line
          Text(
            (try? AttributedString(
              markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
              ?? AttributedString(value)
          ).font(title ? .bimpyMedium : .bimpy).padding(
            .top, i > 0 && lines[i - 1].isEmpty ? 8 : 0)
        }
      }
    }
  }
}
struct DocumentView: View {
  let file: Attachment
  @Local var text = ""
  @Local var versions = [String]()
  @Local var preview = false
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack {
      HStack {
        Text(file.name).lineLimit(1)
        Spacer()
        Tool("xmark", "Close") { dismiss() }
      }
      if let image = file.preview {
        Image(nsImage: image).resizable().scaledToFit()
        Spacer()
      } else {
        HStack {
          Button(tr(preview ? "Edit" : "Preview")) { preview.toggle() }
          Menu(tr("Versions")) {
            ForEach(versions.indices, id: \.self) { i in Button("v\(i+1)") { text = versions[i] } }
          }
          Tool("plus", "Save version") { versions.append(text) }
          Tool("doc.on.doc", "Copy") { copyText(text) }
          Tool("square.and.arrow.up", "Export") {
            let p = NSSavePanel()
            p.nameFieldStringValue = file.name
            if p.runModal() == .OK, let url = p.url {
              do { try text.write(to: url, atomically: true, encoding: .utf8) } catch {
                NSApp.presentError(error)
              }
            }
          }
        }
        if preview {
          if file.name.lowercased().hasSuffix(".html") {
            StaticHTML(text: text)
          } else {
            ScrollView { MarkdownBody(text: text) { _ in preview = false } }
          }
        } else {
          TextEditor(text: $text).font(.bimpyMono).scrollContentBackground(
            .hidden)
        }
        Text(tr("Export to keep edits after closing.")).font(.bimpy).foregroundStyle(.secondary)
      }
    }.padding(16).onAppear {
      text = file.body
      versions = [text]
    }
  }
}
struct StaticHTML: NSViewRepresentable {
  let text: String
  func makeNSView(context: Context) -> WKWebView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.defaultWebpagePreferences.allowsContentJavaScript = false
    let web = WKWebView(frame: .zero, configuration: config)
    web.navigationDelegate = context.coordinator
    web.loadHTMLString(
      "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'; img-src data:; form-action 'none'; base-uri 'none'\">"
        + text, baseURL: nil)
    return web
  }
  func updateNSView(_ nsView: WKWebView, context: Context) {}
  func makeCoordinator() -> Guard { Guard() }
  final class Guard: NSObject, WKNavigationDelegate {
    func webView(
      _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
      decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
      decisionHandler(
        navigationAction.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
    }
  }
}
