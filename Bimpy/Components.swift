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
struct GaugeRing: View {
  let fraction: Double?
  let size: CGFloat
  var body: some View {
    ZStack {
      Circle().stroke(.primary.opacity(0.12), lineWidth: 3)
      if let fraction {
        Circle().trim(from: 0, to: CGFloat(min(1, max(0, fraction)))).stroke(
          Color.clay, style: StrokeStyle(lineWidth: 3, lineCap: .round)
        ).rotationEffect(.degrees(-90))
      }
    }.frame(width: size, height: size).animation(.easeOut(duration: 0.35), value: fraction)
  }
}
struct SidebarQuota: View {
  @ObservedObject var store: Store
  let active: UUID?
  @AppStorage("quotaAuto") var auto = true
  var agents: [Connection] {
    [Brand.codex, .agy].compactMap { b in
      store.data.accounts.first { $0.brand == b && $0.id == active }
        ?? store.data.accounts.first { $0.brand == b }
    }
  }
  struct Window {
    let title: String
    let order: Int
    let fraction: Double?
    let percent: String?
    var line: String { quotaHoverLine(title, percentage: percent, russian: isRussian) }
  }
  func windows(_ account: Connection) -> [Window] {
    if account.brand == .agy {
      return parseAgyUsage(account.agentUsage).filter {
        $0.group.localizedCaseInsensitiveContains("gemini") || $0.id.hasPrefix("gemini-")
      }.map { row in
        let date = ISO8601DateFormatter().date(from: row.reset)
        let expired = date.map { $0 < Date() } ?? false
        let kind = quotaHoverLabel(row.label, russian: isRussian)
        return Window(
          title: kind.title, order: kind.order,
          fraction: expired ? nil : (row.fraction ?? Double(row.remaining) / 100),
          percent: expired ? nil : row.percentLabel)
      }.sorted { $0.order < $1.order }
    }
    return (account.quotas ?? []).map { q in
      let expired = (q.reset ?? .distantFuture) < Date()
      let kind = quotaHoverLabel(q.duration, minutes: q.minutes, russian: isRussian)
      return Window(
        title: kind.title, order: kind.order,
        fraction: expired ? nil : Double(100 - q.used) / 100,
        percent: expired ? nil : String(100 - q.used))
    }.sorted { $0.order < $1.order }
  }
  var body: some View {
    HStack(spacing: 12) {
      ForEach(agents) { c in
        let rows = windows(c)
        let tooltip =
          rows.isEmpty
          ? (isRussian ? "Нет данных о лимитах" : "No quota data")
          : rows.map(\.line).joined(separator: "\n")
        ZStack {
          GaugeRing(fraction: rows.first?.fraction ?? nil, size: 34)
          if rows.count > 1 {
            GaugeRing(fraction: rows[1].fraction, size: 26)
          }
          if store.checking.contains(c.id) {
            ProgressView().controlSize(.mini)
          } else {
            Logo(brand: c.brand == .agy ? .google : c.brand, size: 13)
          }
        }
        .frame(width: 40, height: 40)
        .contentShape(Rectangle())
        .background { QuotaHover(text: tooltip).accessibilityHidden(true) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(c.name)
        .accessibilityValue(tooltip)
      }
    }.frame(maxWidth: .infinity).task(id: agents.map { $0.id.uuidString }.joined() + String(auto)) {
      while auto && !Task.isCancelled {
        for c in agents { store.refreshQuota(c, quiet: true) }
        do { try await Task.sleep(for: .seconds(300)) } catch { return }
      }
    }
  }
}
struct ContextUsagePopover: View {
  @ObservedObject var store: Store
  let plan: ContextPlan
  let openInspector: () -> Void
  let openMemory: () -> Void

  @AppStorage("tokenTarget") var target = 32000
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Text(tr("Context window")).font(.system(size: 14, weight: .semibold))
        let ratio = Double(plan.approximateTextTokens) / Double(max(1, target))
        HStack(spacing: 16) {
          GaugeRing(fraction: ratio, size: 52).overlay {
            Text(ratio.formatted(.percent.precision(.fractionLength(0)))).font(
              .caption.monospacedDigit())
          }
          VStack(alignment: .leading, spacing: 4) {
            Text("≈ " + plan.approximateTextTokens.formatted() + " / " + target.formatted()).font(
              .title3.monospacedDigit())
            Text(isRussian ? "Ориентир из настроек" : "Target set in preferences").foregroundStyle(
              .secondary)
          }
        }.padding(.vertical, 8)
        Text(tr("Image tokens and provider overhead are not included.")).font(.caption)
          .foregroundStyle(.secondary)
        Divider()
        HStack {
          Text(isRussian ? "Включено блоков" : "Included blocks")
          Spacer()
          Text(String(plan.entries.filter { $0.included }.count))
        }
        HStack {
          Text(isRussian ? "Изображения" : "Images")
          Spacer()
          Text(String(plan.imageCount))
        }
        Divider()
        Button(tr("Context Inspector"), action: openInspector).buttonStyle(.link)
        Button(tr("Memory Center"), action: openMemory).buttonStyle(.link)
      }.padding(20)
    }.frame(width: 340, height: 316)
  }
}
