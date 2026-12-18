import PDFKit
import SwiftUI

extension Color {
  init(_ hex: Int) {
    self.init(
      red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
      blue: Double(hex & 255) / 255)
  }
  static let clay = Color(0xE5653D)
}
struct Mark: View {
  var size: CGFloat = 52
  var body: some View {
    ZStack(alignment: .bottomLeading) {
      Capsule().frame(width: size * 0.36, height: size)
      RoundedRectangle(cornerRadius: size * 0.39).frame(width: size * 0.96, height: size * 0.78)
      HStack(spacing: size * 0.12) {
        ForEach(0..<2) { _ in Capsule().fill(.white).frame(width: size * 0.13, height: size * 0.24)
        }
      }.offset(x: size * 0.36, y: -size * 0.25)
    }.foregroundStyle(Color.clay).accessibilityHidden(true)
  }
}
struct Tool: View {
  let symbol: String, key: String, action: () -> Void
  init(_ symbol: String, _ key: String, _ action: @escaping () -> Void) {
    self.symbol = symbol
    self.key = key
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      Image(systemName: symbol).frame(width: 30, height: 30).contentShape(Rectangle())
    }.buttonStyle(.borderless).help(tr(key)).accessibilityLabel(tr(key))
  }
}
func copyText(_ value: String) {
  NSPasteboard.general.clearContents()
  NSPasteboard.general.setString(value, forType: .string)
}
extension Attachment {
  static func load(_ url: URL) throws -> Attachment {
    let name = url.lastPathComponent
    guard let length = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, length < 10_000_000
    else { throw Issue.message("File too large") }
    let data = try Data(contentsOf: url)
    if url.pathExtension.lowercased() == "pdf", let pdf = PDFDocument(data: data),
      let text = pdf.string, !text.isEmpty
    {
      return Attachment(name: name, body: text)
    }
    if let text = String(data: data, encoding: .utf8), !text.contains("\0") {
      return Attachment(name: name, body: text)
    }
    if let image = NSBitmapImageRep(data: data),
      let png = image.representation(using: .png, properties: [:]), png.count < 10_000_000
    {
      return Attachment(name: name, body: png.base64EncodedString(), image: true)
    }
    throw Issue.message("Use text, PDF or an image under 10 MB")
  }
  var preview: NSImage? { image ? Data(base64Encoded: body).flatMap { NSImage(data: $0) } : nil }
}
typealias Local<Value> = SwiftUI.State<Value>

extension Font {
  static let bimpy = Font.system(size: 14)
  static let bimpyMedium = Font.system(size: 14, weight: .medium)
  static let bimpyMono = Font.system(size: 14, design: .monospaced)
}
extension Quota {
  var duration: String {
    guard let m = minutes, m > 0 else {
      return tr(id == "primary" ? "Primary limit" : "Secondary limit")
    }
    if m % 1440 == 0 { return String(m / 1440) + " " + tr("days") }
    if m % 60 == 0 { return String(m / 60) + " " + tr("hours") }
    return String(m) + " " + tr("min")
  }
}
struct SidebarQuota: View {
  @ObservedObject var store: Store
  let active: UUID?
  @Binding var sheet: Sheet?
  @Environment(\.colorScheme) var scheme
  var provider: Connection? {
    let agents = store.data.accounts.filter { $0.brand.agent }
    return agents.first { $0.id == active && $0.quotas?.isEmpty == false } ?? agents.first {
      $0.quotas?.isEmpty == false
    } ?? agents.first
  }
  var body: some View {
    if let account = provider {
      VStack(spacing: 4) {
        HStack(spacing: 6) {
          Button {
            sheet = .usage
          } label: {
            HStack(spacing: 8) {
              Logo(brand: account.brand, size: 17)
              Text(tr("Usage limits")).font(.bimpyMedium)
              Spacer(minLength: 0)
            }.contentShape(Rectangle())
          }.buttonStyle(.plain).help(account.name)
          if store.checking.contains(account.id) {
            ProgressView().controlSize(.small).frame(width: 30, height: 30)
          } else if account.brand.agent {
            Tool("arrow.clockwise", "Refresh") { store.refreshQuota(account) }.foregroundStyle(
              .secondary)
          } else {
            Tool("chevron.right", "Usage") { sheet = .usage }
          }
        }
        if let quotas = account.quotas, !quotas.isEmpty {
          Button {
            sheet = .usage
          } label: {
            VStack(spacing: 8) {
              ForEach(quotas) { q in
                let left = 100 - q.used
                let expired = (q.reset ?? .distantFuture) <= Date()
                HStack(spacing: 10) {
                  Text(q.duration).frame(minWidth: 46, alignment: .leading).fixedSize()
                  GeometryReader { g in
                    ZStack(alignment: .leading) {
                      Capsule().fill(.primary.opacity(0.09))
                      if !expired {
                        Capsule().fill(
                          left < 15
                            ? Color.red : (scheme == .dark ? Color(0xF28E6C) : Color(0xD97757))
                        ).frame(width: g.size.width * CGFloat(left) / 100)
                      }
                    }
                  }.frame(height: 5)
                  Text(expired ? "–" : "\(left)%").monospacedDigit().frame(
                    width: 46, alignment: .trailing)
                }.accessibilityElement(children: .combine).accessibilityHint(tr("remaining"))
                  .help(
                    expired
                      ? tr("Refresh")
                      : tr("remaining") + " · "
                        + (q.reset.map { tr("Resets") + " " + $0.formatted() } ?? account.name))
              }
            }.contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
      }.font(.bimpy).padding(.bottom, 10).padding(.horizontal, 4)
    }
  }
}

struct AgyQuotaEntry: Identifiable {
  let id: String
  let group: String
  let label: String
  let remaining: Int
  let reset: String
}

func parseAgyUsage(_ report: String?) -> [AgyQuotaEntry] {
  guard let report, !report.isEmpty else { return [] }
  var entries: [AgyQuotaEntry] = []
  for rawLine in report.components(separatedBy: .newlines) {
    let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !line.isEmpty, !line.lowercased().hasPrefix("quota:") else { continue }
    let pattern = #"^(.+?)\s{2,}(.+?)\s+(\d{1,3})%(?:\s+(.+))?$"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
      let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
      let gRange = Range(match.range(at: 1), in: line),
      let lRange = Range(match.range(at: 2), in: line),
      let pRange = Range(match.range(at: 3), in: line),
      let pct = Int(line[pRange])
    else { continue }
    let group = String(line[gRange]).trimmingCharacters(in: .whitespaces)
    let label = String(line[lRange]).trimmingCharacters(in: .whitespaces)
    let reset: String
    if let rRange = Range(match.range(at: 4), in: line) {
      reset = String(line[rRange]).trimmingCharacters(in: .whitespaces)
    } else {
      reset = ""
    }
    entries.append(
      AgyQuotaEntry(
        id: "\(group)-\(label)-\(entries.count)",
        group: group, label: label, remaining: max(0, min(100, pct)), reset: reset))
  }
  return entries
}

struct ContextUsagePopover: View {
  @ObservedObject var store: Store
  let chat: Chat
  let current: Choice?
  let openMemory: () -> Void
  @Environment(\.colorScheme) var scheme

  private var maxTokens: Int {
    let model = current?.model.lowercased() ?? ""
    if model.contains("gemini") { return 512_000 }
    if model.contains("claude") { return 200_000 }
    if model.contains("gpt") || model.contains("codex") { return 256_000 }
    return 200_000
  }

  private var instructionTokens: Int {
    let project = store.data.projects.first { $0.id == chat.project }
    let chars =
      (project?.instructions.count ?? 0)
      + chat.summary.count
      + (project?.files.reduce(0) { $0 + $1.body.count } ?? 0)
      + chat.files.reduce(0) { $0 + ($1.image ? 1600 : $1.body.count) }
    return max(0, chars / 4)
  }

  private var dialogTokens: Int {
    let chars =
      chat.messages.reduce(0) {
        $0 + $1.text.count + $1.files.reduce(0) { $0 + ($1.image ? 1600 : $1.body.count) }
      } + chat.draft.count
    return max(0, chars / 4)
  }

  private var usedTokens: Int { min(maxTokens, instructionTokens + dialogTokens) }
  private var freeTokens: Int { max(0, maxTokens - usedTokens) }
  private var usedFraction: Double { Double(usedTokens) / Double(max(1, maxTokens)) }
  private var usedPercent: Int { Int((usedFraction * 100).rounded()) }

  private func fmtTokens(_ count: Int) -> String {
    if count >= 1_000 {
      let k = Double(count) / 1_000.0
      return k >= 100 ? "\(Int(k.rounded()))K" : String(format: "%.1fK", k)
    }
    return "\(count)"
  }

  private var statusInfo: (title: String, color: Color) {
    if usedPercent >= 85 { return (tr("Full"), .red) }
    if usedPercent >= 65 { return (tr("High load"), .orange) }
    return (tr("Normal"), Color(0x2EA8FF))
  }

  private func ringColor(remaining: Int) -> Color {
    if remaining <= 15 { return Color(0xD96B27) }
    if remaining <= 40 { return Color(0xD9A21B) }
    return Color(0x4E9A47)
  }

  private func localizedAgyGroup(_ raw: String) -> String {
    let l = raw.lowercased()
    if l.contains("gemini") { return tr("Gemini Models") }
    if l.contains("claude") { return tr("Claude and GPT") }
    return raw
  }

  private func localizedAgyLabel(_ raw: String) -> String {
    let l = raw.lowercased()
    if l.contains("weekly") { return tr("Weekly limit") }
    if l.contains("five hour") || l.contains("5") { return tr("5-hour limit") }
    return raw
  }

  private func resetString(_ date: Date) -> String {
    let diff = Int(date.timeIntervalSinceNow)
    if diff <= 0 { return tr("Resetting soon") }
    let days = diff / 86400
    let hours = (diff % 86400) / 3600
    let mins = (diff % 3600) / 60
    if isRussian {
      if days > 0 { return hours > 0 ? "Сброс через \(days) д \(hours) ч" : "Сброс через \(days) д" }
      if hours > 0 { return mins > 0 ? "Сброс через \(hours) ч \(mins) мин" : "Сброс через \(hours) ч" }
      return "Сброс через \(max(1, mins)) мин"
    } else {
      if days > 0 { return hours > 0 ? "Resets in \(days)d \(hours)h" : "Resets in \(days)d" }
      if hours > 0 { return mins > 0 ? "Resets in \(hours)h \(mins)m" : "Resets in \(hours)h" }
      return "Resets in \(max(1, mins))m"
    }
  }

  private func quotaRow(title: String, subtitle: String, remaining: Int) -> some View {
    let color = ringColor(remaining: remaining)
    return HStack(alignment: .center, spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 13))
        if !subtitle.isEmpty {
          Text(subtitle).font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
      }
      Spacer(minLength: 8)
      Text("\(remaining)% " + tr("left"))
        .font(.system(size: 12.5, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(remaining <= 15 ? color : .secondary)
      ZStack {
        Circle().stroke(.primary.opacity(0.14), lineWidth: 2.5)
        Circle()
          .trim(from: 0, to: CGFloat(remaining) / 100.0)
          .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
          .rotationEffect(.degrees(-90))
      }.frame(width: 17, height: 17)
    }
  }

  private var agents: [Connection] {
    store.data.accounts.filter { $0.brand.agent }
  }

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      VStack(spacing: 14) {
        HStack {
          Text(fmtTokens(maxTokens)).font(.system(size: 12)).foregroundStyle(.secondary)
          Spacer()
          Text("\(usedPercent)%").font(.system(size: 14, weight: .semibold)).monospacedDigit()
        }
        Spacer(minLength: 4)
        HStack(spacing: 10) {
          GeometryReader { g in
            let fillH = max(14, g.size.height * CGFloat(usedFraction))
            ZStack(alignment: .bottom) {
              Capsule()
                .fill(scheme == .dark ? Color(0x333330) : Color(0xE6E4DD))
                .overlay {
                  Capsule().stroke(.primary.opacity(0.12), lineWidth: 1)
                }
              Capsule()
                .fill(
                  LinearGradient(
                    colors: usedPercent >= 85
                      ? [Color.red.opacity(0.85), Color.red]
                      : usedPercent >= 65
                        ? [Color.orange.opacity(0.8), Color.clay]
                        : [Color(0x52C7FF), Color(0x1E6BFF)],
                    startPoint: .top, endPoint: .bottom))
                .frame(height: min(g.size.height - 6, fillH))
                .padding(3)
            }
          }.frame(width: 34, height: 168)

          VStack(alignment: .leading) {
            Text(fmtTokens(maxTokens * 3 / 4))
            Spacer()
            Text(fmtTokens(maxTokens / 2))
            Spacer()
            Text(fmtTokens(maxTokens / 4))
          }
          .font(.system(size: 10.5))
          .monospacedDigit()
          .foregroundStyle(.secondary)
          .frame(height: 150)
        }
        Spacer(minLength: 4)
        Text(statusInfo.title.uppercased())
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(statusInfo.color)
          .padding(.horizontal, 12)
          .padding(.vertical, 5)
          .background(statusInfo.color.opacity(0.14), in: Capsule())
      }
      .padding(16)
      .frame(width: 124)

      Divider()

      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Text(tr("Context window")).font(.system(size: 14, weight: .semibold))
            Spacer()
            Text("\(fmtTokens(usedTokens)) / \(fmtTokens(maxTokens))")
              .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
          }

          GeometryReader { g in
            let w = g.size.width
            let instrW = w * CGFloat(Double(instructionTokens) / Double(max(1, maxTokens)))
            let dialogW = w * CGFloat(Double(dialogTokens) / Double(max(1, maxTokens)))
            ZStack(alignment: .leading) {
              Capsule().fill(.primary.opacity(0.1))
              HStack(spacing: 0) {
                Rectangle().fill(Color(0x32C0FF)).frame(width: min(w, max(instructionTokens > 0 ? 4 : 0, instrW)))
                Rectangle().fill(Color(0x4E91FF)).frame(width: min(max(0, w - instrW), max(dialogTokens > 0 ? 4 : 0, dialogW)))
              }.clipShape(Capsule())
            }
          }.frame(height: 6)

          VStack(spacing: 6) {
            breakdownRow(Color(0x32C0FF), tr("Instructions & files"), fmtTokens(instructionTokens))
            breakdownRow(Color(0x4E91FF), tr("Conversation"), fmtTokens(dialogTokens))
            breakdownRow(.secondary.opacity(0.45), tr("Free"), fmtTokens(freeTokens))
          }

          HStack {
            Button(tr("Context summary")) { openMemory() }
              .buttonStyle(.link).font(.system(size: 12))
            Spacer()
          }

          if !agents.isEmpty {
            Divider()
            HStack {
              Text(tr("Usage")).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
              Spacer()
              let busy = agents.contains { store.checking.contains($0.id) }
              if busy {
                ProgressView().controlSize(.mini)
              } else {
                Button {
                  for a in agents { store.refreshQuota(a, quiet: true) }
                } label: {
                  Image(systemName: "arrow.clockwise").font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                }.buttonStyle(.plain).help(tr("Refresh"))
              }
            }

            ForEach(agents) { account in
              if account.brand == .agy {
                let entries = parseAgyUsage(account.agentUsage)
                if entries.isEmpty {
                  HStack {
                    Text(account.name).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(tr("No quota reported. Refresh to check."))
                      .font(.system(size: 11.5)).foregroundStyle(.secondary)
                  }
                } else {
                  let groups = Array(NSOrderedSet(array: entries.map(\.group))) as? [String] ?? []
                  ForEach(groups, id: \.self) { g in
                    VStack(alignment: .leading, spacing: 8) {
                      Text(localizedAgyGroup(g)).font(.system(size: 13, weight: .semibold))
                      ForEach(entries.filter { $0.group == g }) { entry in
                        quotaRow(
                          title: localizedAgyLabel(entry.label),
                          subtitle: entry.reset.isEmpty ? "" : (tr("Resets") + " " + entry.reset),
                          remaining: entry.remaining)
                      }
                    }.padding(.top, 2)
                  }
                }
              } else if account.brand == .codex {
                VStack(alignment: .leading, spacing: 8) {
                  Text(account.name).font(.system(size: 13, weight: .semibold))
                  if let quotas = account.quotas, !quotas.isEmpty {
                    ForEach(quotas) { q in
                      let left = max(0, min(100, 100 - q.used))
                      quotaRow(
                        title: q.duration,
                        subtitle: q.reset.map(resetString) ?? "",
                        remaining: left)
                    }
                  } else {
                    Text(tr("No quota reported. Refresh to check."))
                      .font(.system(size: 11.5)).foregroundStyle(.secondary)
                  }
                }.padding(.top, 2)
              }
            }
          }
        }
        .padding(16)
      }
      .frame(width: 300)
    }
    .frame(maxHeight: 420)
    .onAppear {
      for a in agents {
        let stale = a.measured.map { Date().timeIntervalSince($0) > 120 } ?? true
        if stale { store.refreshQuota(a, quiet: true) }
      }
    }
  }

  private func breakdownRow(_ color: Color, _ label: String, _ value: String) -> some View {
    HStack(spacing: 8) {
      Circle().fill(color).frame(width: 7, height: 7)
      Text(label).font(.system(size: 12.5)).foregroundStyle(.secondary)
      Spacer()
      Text(value).font(.system(size: 12.5, weight: .medium)).monospacedDigit()
    }
  }
}
