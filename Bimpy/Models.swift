import SwiftUI

extension Brand {
  var asset: String {
    switch self {
    case .codex, .open: return "openai"
    case .agy: return "antigravity"
    case .apple: return "apple"
    case .claude: return "claude"
    case .google: return "gemini"
    case .deep: return "deepseek"
    case .router: return "openrouter"
    case .lm: return "lmstudio"
    case .mistral: return "mistral"
    case .x: return "grok"
    case .ollama: return "ollama"
    case .custom: return "custom"
    }
  }
  var title: String { self == .custom ? tr("Custom") : rawValue }
}
extension Choice {
  var icon: String {
    let lower = model.lowercased()
    for (key, value) in [
      ("claude", "claude"), ("gemini", "gemini"), ("deepseek", "deepseek"), ("mistral", "mistral"),
      ("mixtral", "mistral"), ("grok", "grok"), ("codex", "codex"), ("gpt", "openai"),
      ("llama", "meta"), ("qwen", "qwen"), ("kimi", "kimi"), ("minimax", "minimax"),
      ("glm", "chatglm"), ("sonar", "perplexity"), ("cohere", "cohere"), ("nvidia", "nvidia"),
    ] where lower.contains(key) { return value }
    return account.brand.asset
  }
  var title: String {
    if let label = account.labels?[model], !label.isEmpty { return label }
    if model == "gemini-pro-orchestrator-neon" { return "Orchestrator Neon" }
    let raw = model.split(separator: "/").last.map(String.init) ?? model
    if raw.contains(" ") || raw.contains(":") { return raw }
    let dictionary = [
      "gpt": "GPT", "openai": "OpenAI", "deepseek": "DeepSeek", "glm": "GLM", "api": "API",
      "vl": "VL", "oss": "OSS",
    ]
    let words = raw.split(separator: "-").map(String.init)
    guard let first = words.first,
      [
        "gpt", "claude", "gemini", "mistral", "grok", "llama", "deepseek", "qwen", "kimi", "codex",
        "o3", "o4", "glm",
      ].contains(first.lowercased())
    else { return raw }
    var parts = words.map {
      dictionary[$0]
        ?? ($0.first?.isLetter == true && $0 != "o3" && $0 != "o4"
          ? $0.prefix(1).uppercased() + $0.dropFirst() : $0)
    }
    if first == "gpt", parts.count > 1 {
      let suffix = parts.remove(at: 1)
      parts[0] += "-" + suffix
    }
    return parts.joined(separator: " ")
  }
  var family: String {
    let lower = model.lowercased()
    if lower.contains("claude") { return "Claude" }
    if lower.contains("gemini") { return "Gemini" }
    if lower.contains("gpt") || lower.contains("codex") || lower.hasPrefix("o3")
      || lower.hasPrefix("o4")
    {
      return "OpenAI"
    }
    if lower.contains("deepseek") { return "DeepSeek" }
    if lower.contains("mistral") || lower.contains("mixtral") { return "Mistral" }
    if lower.contains("grok") { return "Grok" }
    if lower.contains("llama") { return "Meta" }
    if lower.contains("qwen") { return "Qwen" }
    return account.name
  }
  var source: String {
    account.name + " · "
      + tr(
        account.brand == .codex
          ? "Subscription"
          : account.brand == .agy ? "Agent" : account.brand.local ? "On this Mac" : "API")
  }
  func matches(_ s: String) -> Bool {
    s.isEmpty || (model + " " + title + " " + family + " " + source).localizedCaseInsensitiveContains(s)
  }
}
struct GeminiStar: Shape {
  func path(in rect: CGRect) -> Path {
    let w = rect.width
    let h = rect.height
    let cx = rect.midX
    let cy = rect.midY
    var p = Path()
    p.move(to: CGPoint(x: cx, y: rect.minY))
    p.addQuadCurve(to: CGPoint(x: rect.maxX, y: cy), control: CGPoint(x: cx + w * 0.06, y: cy - h * 0.06))
    p.addQuadCurve(to: CGPoint(x: cx, y: rect.maxY), control: CGPoint(x: cx + w * 0.06, y: cy + h * 0.06))
    p.addQuadCurve(to: CGPoint(x: rect.minX, y: cy), control: CGPoint(x: cx - w * 0.06, y: cy + h * 0.06))
    p.addQuadCurve(to: CGPoint(x: cx, y: rect.minY), control: CGPoint(x: cx - w * 0.06, y: cy - h * 0.06))
    p.closeSubpath()
    return p
  }
}
struct Logo: View {
  let asset: String
  let size: CGFloat
  init(asset: String, size: CGFloat = 22) {
    self.asset = asset
    self.size = size
  }
  init(brand: Brand, size: CGFloat = 22) {
    self.asset = brand.asset
    self.size = size
  }
  init(_ choice: Choice, size: CGFloat = 22) {
    asset = choice.icon
    self.size = size
  }
  var body: some View {
    if asset == "antigravity" {
      EmptyView()
    } else if asset == "gemini" {
      ZStack {
        GeminiStar().fill(Color(0x3186FF))
        GeminiStar().fill(
          RadialGradient(
            colors: [Color(0xF94543), Color(0xF94543).opacity(0)],
            center: UnitPoint(x: 0.45, y: 0.12),
            startRadius: 0, endRadius: size * 0.56))
        GeminiStar().fill(
          RadialGradient(
            colors: [Color(0xFABC12), Color(0xFABC12).opacity(0)],
            center: UnitPoint(x: 0.10, y: 0.50),
            startRadius: 0, endRadius: size * 0.55))
        GeminiStar().fill(
          RadialGradient(
            colors: [Color(0x08B962), Color(0x08B962).opacity(0)],
            center: UnitPoint(x: 0.48, y: 0.90),
            startRadius: 0, endRadius: size * 0.54))
      }.frame(width: size, height: size).accessibilityHidden(true)
    } else {
      Group {
        if asset == "custom" {
          ZStack {
            ForEach(0..<3) { i in
              RoundedRectangle(cornerRadius: size / 9).stroke(.primary, lineWidth: size / 13).frame(
                width: size * 0.68, height: size * 0.38
              ).rotationEffect(.degrees(Double(i) * 60))
            }
          }
        } else {
          Image("brand-" + asset).resizable().scaledToFit()
        }
      }.frame(width: size, height: size).foregroundStyle(.primary).accessibilityHidden(true)
    }
  }
}
struct ModelLabel: View {
  let item: Choice
  var body: some View {
    HStack(spacing: 10) {
      Logo(item, size: 22)
      Text(item.title).font(.bimpy).lineLimit(1).truncationMode(.middle)
      Image(systemName: item.account.brand.symbol).foregroundStyle(.secondary).accessibilityLabel(
        item.source)
    }.help(item.source + " · " + item.model)
  }
}
struct ModelMenu: View {
  @ObservedObject var store: Store
  @Binding var selected: String
  @Binding var effort: String?
  let configure: (Sheet) -> Void
  @Environment(\.dismiss) var dismiss
  @Local var search = ""
  @Local var cursor = 0
  @FocusState var focus: Bool
  func rank(_ m: Choice) -> Int {
    store.data.stars.contains(m.id) ? -1 : store.data.recent.firstIndex(of: m.id) ?? 10
  }
  func section(_ m: Choice) -> String {
    if rank(m) < 0 { return tr("Favorites") }
    if rank(m) < 10 { return tr("Recent") }
    if m.account.brand == .agy { return m.account.name + " · " + m.family }
    return m.account.name
  }
  func pick(_ m: Choice, _ level: String? = nil) {
    if let level {
      effort = level.isEmpty ? nil : level
    } else if m.id != selected {
      let next = m.effectiveEffort(effort ?? "")
      effort = next.isEmpty ? nil : next
    }
    selected = m.id
    dismiss()
  }
  func navigate(_ page: Sheet) {
    dismiss()
    DispatchQueue.main.async { configure(page) }
  }
  var body: some View {
    let list = store.choices.filter { $0.matches(search) }.sorted { rank($0) < rank($1) }
    VStack(spacing: 6) {
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(tr("Search models"), text: $search).textFieldStyle(.plain).focused($focus)
          .onSubmit { if list.indices.contains(cursor) { pick(list[cursor]) } }

      }.padding(.horizontal, 8)
      Divider()
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 2) {
            if list.isEmpty {
              Text(tr("No models available")).foregroundStyle(.secondary).padding(12)
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, m in
              if i == 0 || section(list[i - 1]) != section(m) {
                Text(section(m)).font(.bimpyMedium).foregroundStyle(.secondary).padding(
                  .leading, 10
                ).padding(.vertical, 4)
              }
              row(m, i).id(i)
            }
          }
        }.frame(
          height: list.isEmpty
            ? 52
            : min(356, CGFloat(list.count) * 44 + CGFloat(Set(list.map { section($0) }).count) * 30)
        )
        .onChange(of: cursor) { _, i in proxy.scrollTo(i) }
      }
      Divider()
      link("Usage", "gauge.with.dots.needle.67percent", .usage)
      link("Manage models", "square.stack.3d.up", .models)
      link("Connections", "link", .connections)
    }.font(.bimpy).padding(10).frame(width: 368)
      .onAppear {
        focus = true
        cursor = list.firstIndex { $0.id == selected } ?? 0
      }
      .onChange(of: search) { cursor = 0 }
      .onKeyPress(.downArrow) {
        cursor = min(max(list.count - 1, 0), cursor + 1)
        return .handled
      }
      .onKeyPress(.upArrow) {
        cursor = max(0, cursor - 1)
        return .handled
      }
  }
  func link(_ key: String, _ symbol: String, _ page: Sheet) -> some View {
    Button {
      navigate(page)
    } label: {
      HStack {
        Image(systemName: symbol).frame(width: 22)
        Text(tr(key))
        Spacer()
        Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(.secondary)
      }.padding(.horizontal, 8).frame(height: 30).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
  func row(_ m: Choice, _ i: Int) -> some View {
    let chosen = m.id == selected
    let starred = store.data.stars.contains(m.id)
    let effortOptions = m.account.brand == .agy ? m.levels : ([""] + m.levels)
    let activeEffort = m.effectiveEffort(effort ?? "")
    return HStack(spacing: 4) {
      Button {
        pick(m)
      } label: {
        HStack {
          ModelLabel(item: m)
          Spacer(minLength: 0)
          if chosen { Image(systemName: "checkmark").foregroundStyle(Color.clay) }
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
      if !m.levels.isEmpty {
        Menu {
          Text(tr("Effort"))
          ForEach(effortOptions, id: \.self) { v in
            Button {
              pick(m, v)
            } label: {
              let t = tr(v.isEmpty ? "Default" : v == "none" ? "None" : v)
              if chosen && activeEffort == v {
                Label(t, systemImage: "checkmark")
              } else {
                Text(t)
              }
            }
          }
        } label: {
          HStack {
            if chosen && !activeEffort.isEmpty {
              Text(tr(activeEffort == "none" ? "None" : activeEffort)).font(.bimpy)
            }
            Image(systemName: "chevron.right").font(.system(size: 11))
          }
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(tr("Effort"))
      }
      Tool(starred ? "star.fill" : "star", "Favorite") {
        if starred {
          store.data.stars.removeAll { $0 == m.id }
        } else {
          store.data.stars.append(m.id)
        }
      }
    }.padding(.horizontal, 9).frame(height: 42).background(
      .primary.opacity(cursor == i ? 0.065 : 0), in: .rect(cornerRadius: 10)
    ).onHover { if $0 { cursor = i } }
  }
}
