import Foundation

struct AgyQuotaEntry: Identifiable {
  let id: String
  let group: String
  let label: String
  let remaining: Int
  var fraction: Double? = nil
  let reset: String
  var percentLabel: String {
    let value = (fraction ?? Double(remaining) / 100) * 100
    return value > 0 && value < 1 ? String(format: "%.2f%%", value) : String(remaining) + "%"
  }
}

func parseAgyUsage(_ report: String?) -> [AgyQuotaEntry] {
  guard let report, !report.isEmpty else { return [] }
  var entries: [AgyQuotaEntry] = []
  if let root = try? JSONSerialization.jsonObject(with: Data(report.utf8)) {
    if let envelope = root as? [String: Any],
      let command = envelope["command"] as? [String: Any],
      let data = command["data"] as? [String: Any],
      let groups = data["groups"] as? [[String: Any]]
    {
      for group in groups {
        guard let name = group["name"] as? String else { continue }
        for bucket in group["buckets"] as? [[String: Any]] ?? [] {
          guard let f = bucket["remaining_fraction"] as? Double, f.isFinite, (0...1).contains(f)
          else { continue }
          entries.append(
            .init(
              id: bucket["id"] as? String ?? String(entries.count), group: name,
              label: bucket["name"] as? String ?? bucket["window"] as? String ?? "",
              remaining: Int((f * 100).rounded()), fraction: f,
              reset: bucket["reset_time"] as? String ?? ""))
        }
      }
      return entries
    }
    func walk(_ node: Any, group: String, label: String) {
      if let list = node as? [Any] {
        for child in list { walk(child, group: group, label: label) }
        return
      }
      guard let dict = node as? [String: Any] else { return }
      var fields = [String: Any]()
      for (key, value) in dict {
        fields[key.lowercased().replacingOccurrences(of: "_", with: "")] = value
      }
      let title =
        fields["displayname"] as? String ?? fields["name"] as? String ?? fields["model"] as? String
        ?? fields["group"] as? String
        ?? group
      let window = fields["label"] as? String ?? fields["window"] as? String ?? label
      for key in [
        "remainingfraction", "remainingpercent", "remainingpercentage", "percentremaining",
        "usedpercent", "usedpercentage",
      ] {
        guard let raw = fields[key],
          let n = Double(String(describing: raw).replacingOccurrences(of: "%", with: "")),
          n.isFinite
        else { continue }
        let left = key.hasPrefix("used") ? 100 - n : key.hasSuffix("fraction") ? n * 100 : n
        guard (0...100).contains(left) else { continue }
        entries.append(
          .init(
            id: String(entries.count), group: title, label: window, remaining: Int(left.rounded()),
            fraction: left / 100,
            reset: fields["resettime"] as? String ?? fields["resetat"] as? String ?? ""))
        break
      }
      for key in dict.keys.sorted() {
        if let value = dict[key] {
          walk(value, group: title, label: key.lowercased().contains("quota") ? window : key)
        }
      }
    }
    walk(root, group: "Antigravity", label: "")
    return entries
  }
  for rawLine in report.components(separatedBy: .newlines) {
    let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !line.isEmpty, !line.lowercased().hasPrefix("quota:") else { continue }
    let pattern = #"^(.+?)(?:\s{2,}|\s+)(.*?)\s*(\d{1,3})\s*%(?:\s+(.+))?$"#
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
    let used = line.lowercased().contains("% used")
    entries.append(
      AgyQuotaEntry(
        id: "\(group)-\(label)-\(entries.count)",
        group: group, label: label, remaining: max(0, min(100, used ? 100 - pct : pct)),
        reset: reset))
  }
  return entries
}

func quotaHoverLabel(_ label: String, minutes: Int? = nil, russian: Bool) -> (
  title: String, order: Int
) {
  let key = label.lowercased()
  if minutes == 300 || key.contains("five hour") || key.contains("5-hour")
    || key == "5h" || key.contains("5 hours") || key.contains("5-час") || key.contains("5 час")
  {
    return (russian ? "5-часовой лимит" : "5-hour limit", 0)
  }
  if minutes == 10080 || key.contains("week") || key.contains("недел")
    || key.contains("7 days") || key.contains("7 д")
  {
    return (russian ? "Недельный лимит" : "Weekly limit", 1)
  }
  return (label.isEmpty ? (russian ? "Лимит" : "Limit") : label, 2)
}

func quotaHoverLine(_ title: String, percentage: String?, russian: Bool) -> String {
  guard let percentage else {
    return title + (russian ? " · нет данных" : " · unavailable")
  }
  let value = percentage.replacingOccurrences(of: "%", with: "").trimmingCharacters(
    in: .whitespaces)
  return title + (russian ? " · осталось " : " · remaining ") + value + " %"
}
