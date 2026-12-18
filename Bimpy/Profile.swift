import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct Avatar: View {
  let size: CGFloat
  @AppStorage("avatar") var data = Data()
  @AppStorage("profileName") var name = NSFullUserName()
  var body: some View {
    Group {
      if let image = NSImage(data: data) {
        Image(nsImage: image).resizable().scaledToFill()
      } else {
        ZStack {
          Circle().fill(Color.clay.opacity(0.16))
          Text(String(name.prefix(1)).uppercased()).font(
            .system(size: size * 0.46, weight: .medium, design: .serif)
          ).foregroundStyle(Color.clay)
        }
      }
    }.frame(width: size, height: size).clipShape(Circle())
  }
}
struct ProfileBar: View {
  @ObservedObject var store: Store
  @Binding var sheet: Sheet?
  @AppStorage("profileName") var name = NSFullUserName()
  @AppStorage("profileHandle") var handle = ""
  @Local var show = false
  var body: some View {
    Button {
      show.toggle()
    } label: {
      HStack(spacing: 10) {
        Avatar(size: 32)
        Text(name.isEmpty ? NSFullUserName() : name).font(.bimpyMedium).lineLimit(1)
        Spacer()
        Image(systemName: "chevron.up.chevron.down").font(.bimpy).foregroundStyle(.secondary)
      }.frame(height: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).popover(isPresented: $show, arrowEdge: .top) {
      VStack(alignment: .leading, spacing: 2) {
        HStack {
          Avatar(size: 34)
          VStack(alignment: .leading) {
            Text(name).fontWeight(.medium)
            if !handle.isEmpty { Text("@" + handle).foregroundStyle(.secondary) }
          }
        }.padding(8)
        Divider()
        item("Profile", "person", .profile)
        item("Usage", "gauge.with.dots.needle.67percent", .usage)
        item("Connections", "link", .connections)
        item("Models", "square.stack.3d.up", .models)
        Divider()
        item("Settings", "gearshape", .settings)
      }.padding(8).font(.bimpy).frame(width: 244)
    }
  }
  func item(_ key: String, _ icon: String, _ page: Sheet) -> some View {
    Button {
      show = false
      DispatchQueue.main.async { sheet = page }
    } label: {
      Label(tr(key), systemImage: icon).frame(maxWidth: .infinity, alignment: .leading).padding(
        .horizontal, 10
      ).frame(height: 35).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}
struct Profile: View {
  @ObservedObject var store: Store
  @AppStorage("profileName") var name = NSFullUserName()
  @AppStorage("profileHandle") var handle = ""
  @AppStorage("avatar") var photo = Data()
  @Local var editing = false
  @Local var draftName = ""
  @Local var draftHandle = ""
  @Local var draftPhoto = Data()
  @Local var error = ""
  var body: some View {
    VStack(spacing: 12) {
      Avatar(size: 92)
      Text(name).font(.bimpyMedium)
      if !handle.isEmpty { Text("@" + handle).font(.bimpy).foregroundStyle(.secondary) }
      Button(tr("Edit profile")) {
        draftName = name
        draftHandle = handle
        draftPhoto = photo
        editing = true
      }.controlSize(.large)
      let days = store.data.activity ?? [:]
      let totals = days.values.compactMap(\.tokens)
      let streak = Streak(days: days)
      HStack(alignment: .top, spacing: 0) {
        stat(totals.isEmpty ? "–" : totals.reduce(0, +).formatted(), "All-time tokens")
        Divider()
        stat(totals.max()?.formatted() ?? "–", "Best day in tokens")
        Divider()
        stat(String(streak.longest), "Longest streak, days")
        Divider()
        stat(String(streak.current), "Current streak, days")
      }.fixedSize(horizontal: false, vertical: true).padding(.vertical, 16).overlay {
        RoundedRectangle(cornerRadius: 16).stroke(.secondary.opacity(0.2))
      }.padding(.top, 16)
      Image(systemName: "info.circle").foregroundStyle(.secondary).help(
        tr(
          "Counts start with this version. Only reported tokens are included. Temporary chats are excluded."
        )
      ).accessibilityLabel(
        tr(
          "Counts start with this version. Only reported tokens are included. Temporary chats are excluded."
        ))
    }.padding(24).frame(maxWidth: .infinity).sheet(isPresented: $editing) { editor }
  }
  func stat(_ n: String, _ key: String) -> some View {
    VStack(spacing: 6) {
      Text(n).font(.bimpyMedium).monospacedDigit()
      Text(tr(key)).font(.bimpy).foregroundStyle(.secondary).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }.padding(.horizontal, 6).frame(maxWidth: .infinity)
  }
  var editor: some View {
    VStack(spacing: 16) {
      if let img = NSImage(data: draftPhoto) {
        Image(nsImage: img).resizable().scaledToFill().frame(width: 80, height: 80).clipShape(
          Circle())
      }
      HStack {
        Button(tr("Choose photo")) { choose() }
        if !draftPhoto.isEmpty { Button(tr("Remove")) { draftPhoto = Data() } }
      }
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      TextField(tr("Display name"), text: $draftName)
      HStack {
        Text("@")
        TextField(tr("Username"), text: $draftHandle)
      }
      HStack {
        Button(tr("Cancel")) { editing = false }.keyboardShortcut(.cancelAction)
        Spacer()
        Button(tr("Save")) {
          name = String(draftName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(50))
          handle = String(draftHandle.filter { !$0.isWhitespace && $0 != "@" }.prefix(40))
          photo = draftPhoto
          editing = false
        }.keyboardShortcut(.defaultAction).disabled(
          draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }.textFieldStyle(.roundedBorder).padding(24).frame(width: 360)
  }
  func choose() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image]
    panel.begin { result in
      guard result == .OK, let url = panel.url else { return }
      Task {
        let data = await Task.detached(priority: .userInitiated) { Self.thumbnail(url) }.value
        if let data {
          draftPhoto = data
          error = ""
        } else {
          error = tr("Operation failed")
        }
      }
    }
  }
  nonisolated static func thumbnail(_ url: URL) -> Data? {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 320,
    ]
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let img = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return nil }
    let data = NSMutableData()
    guard
      let output = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(output, img, nil)
    guard CGImageDestinationFinalize(output) else { return nil }
    return data as Data
  }
}
