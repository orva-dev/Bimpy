import SwiftUI

struct ProfileBar: View {
  @ObservedObject var store: Store
  @Binding var sheet: Sheet?
  @AppStorage("theme") private var theme = ""
  @Environment(\.openURL) private var openURL
  @Local private var hovered = false

  var body: some View {
    Menu {
      Button { sheet = .profile } label: {
        Label(tr("Profile"), systemImage: "person.crop.circle")
      }
      Menu {
        Picker(tr("Appearance"), selection: $theme) {
          Text(tr("System")).tag("")
          Text(tr("Light")).tag("light")
          Text(tr("Dark")).tag("dark")
        }.pickerStyle(.inline)
      } label: {
        Label(tr("Appearance"), systemImage: "circle.lefthalf.filled")
      }
      Button { sheet = .connections } label: {
        Label(tr("Connections"), systemImage: "link")
      }
      Button { sheet = .settings } label: {
        Label(tr("Settings"), systemImage: "gearshape")
      }.keyboardShortcut(",")
      Divider()
      Menu {
        Button { sheet = .onboarding } label: {
          Label(tr("First steps"), systemImage: "sparkle.magnifyingglass")
        }
        Button { sheet = .shortcuts } label: {
          Label(isRussian ? "Сочетания клавиш" : "Keyboard shortcuts", systemImage: "keyboard")
        }.keyboardShortcut("/")
        Button {
          openURL(URL(string: "https://github.com/orva-dev/Bimpy/releases")!)
        } label: {
          Label(isRussian ? "Что нового" : "What's new", systemImage: "gift")
        }
        Button {
          openURL(URL(string: isRussian
            ? "https://github.com/orva-dev/Bimpy/blob/main/README.ru.md"
            : "https://github.com/orva-dev/Bimpy/blob/main/README.md")!)
        } label: {
          Label(isRussian ? "Руководство" : "User guide", systemImage: "book.closed")
        }
        Divider()
        Button { sheet = .privacySettings } label: {
          Label(isRussian ? "Конфиденциальность" : "Privacy", systemImage: "lock.shield")
        }
      } label: {
        Label(isRussian ? "Справка" : "Help", systemImage: "questionmark.circle")
      }
      Divider()
      Button {
        store.flush()
        NSApp.terminate(nil)
      } label: {
        Label(tr("Quit Bimpy"), systemImage: "rectangle.portrait.and.arrow.right")
      }
    } label: {
      HStack(spacing: 10) {
        Image(systemName: "person.crop.circle").font(.system(size: 21, weight: .regular))
        Text(tr("Profile")).font(.bimpyMedium)
        Spacer()
        Image(systemName: "ellipsis").foregroundStyle(.secondary)
      }
      .padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: 40)
      .background(.primary.opacity(hovered ? 0.065 : 0), in: .rect(cornerRadius: 9))
      .contentShape(Rectangle())
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden)
    .onHover { hovered = $0 }
    .accessibilityLabel(isRussian ? "Профиль и настройки" : "Profile and settings")
  }
}

struct ShortcutReference: View {
  @AppStorage("hotkey") private var hotkey = 49
  @AppStorage("sendCommand") private var sendCommand = false
  @Environment(\.dismiss) private var dismiss
  var rows: [(String, String)] {
    [
      (tr("New chat"), "⌘ N"), (tr("New window"), "⇧ ⌘ N"),
      (isRussian ? "Поиск чатов" : "Search chats", "⌘ F"),
      (isRussian ? "Палитра команд" : "Command palette", "⌘ K"),
      (isRussian ? "Выбор модели" : "Switch model", "⇧ ⌘ M"),
      (isRussian ? "Боковая панель" : "Toggle sidebar", "⇧ ⌘ S"),
      (tr("Settings"), "⌘ ,"),
      (isRussian ? "Сочетания клавиш" : "Keyboard shortcuts", "⌘ /"),
      (isRussian ? "Отправить сообщение" : "Send message", sendCommand ? "⌘ Return" : "Return"),
      (tr("Quick chat"), [49: "⌥ Space", 11: "⌥ B", 38: "⌥ J"][hotkey] ?? tr("Off"))
    ]
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text(isRussian ? "Сочетания клавиш" : "Keyboard shortcuts").font(.system(size: 19, weight: .medium))
        Spacer()
        Tool("xmark", "Close") { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(.bottom, 16)
      ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
        HStack {
          Text(row.0)
          Spacer()
          Text(row.1).font(.system(size: 12, design: .monospaced))
            .foregroundStyle(.secondary)
        }.frame(height: 32)
        Divider()
      }
    }.font(.bimpy).padding(24).frame(width: 410)
  }
}
struct Profile: View {
  @ObservedObject var store: Store
  @Local private var date = Calendar.current.startOfDay(for: Date())
  var days: [Date: DayUsage] { store.data.activity ?? [:] }
  var body: some View {
    let totals = days.values.compactMap(\.tokens)
    let streak = Streak(days: days)
    let today = Calendar.current.startOfDay(for: Date())
    VStack(alignment: .leading, spacing: 22) {
      Text(isRussian ? "Активность за 24 недели" : "Activity over 24 weeks").font(.title2)
      HStack(spacing: 4) {
        ForEach(0..<24, id: \.self) { week in
          VStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { day in
              let d = Calendar.current.date(byAdding: .day, value: week * 7 + day - 167, to: today)!
              cell(d, peak: totals.max() ?? 1)
            }
          }
        }
      }
      HStack {
        Text(date.formatted(date: .abbreviated, time: .omitted))
        Spacer()
        Text((days[date]?.tokens?.formatted() ?? "–") + (isRussian ? " токенов" : " tokens"))
        Text("·  " + String(days[date]?.messages ?? 0) + (isRussian ? " сообщ." : " messages"))
      }.monospacedDigit()
      Divider()
      HStack(alignment: .top) {
        stat(totals.isEmpty ? "–" : totals.reduce(0, +).formatted(), "All-time tokens")
        stat(totals.max()?.formatted() ?? "–", "Best day in tokens")
        stat(String(streak.current), "Current streak, days")
      }
      Text(
        tr(
          "Counts start with this version. Only reported tokens are included. Temporary chats are excluded."
        )
      ).font(.caption).foregroundStyle(.secondary)
    }.padding(28)
  }
  func cell(_ d: Date, peak: Int) -> some View {
    let n = days[d]?.tokens ?? 0
    return Button {
      date = d
    } label: {
      RoundedRectangle(cornerRadius: 4).fill(
        n == 0
          ? Color.primary.opacity(0.06)
          : Color.clay.opacity(0.2 + 0.8 * sqrt(Double(n) / Double(max(1, peak))))
      ).aspectRatio(1, contentMode: .fit)
        .overlay {
          if date == d { RoundedRectangle(cornerRadius: 4).stroke(.primary, lineWidth: 1.5) }
        }
    }.buttonStyle(.plain).help(
      d.formatted(date: .abbreviated, time: .omitted) + " · "
        + (days[d]?.tokens?.formatted() ?? "–"))
  }
  func stat(_ value: String, _ title: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(value).font(.title.monospacedDigit())
      Text(tr(title)).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
