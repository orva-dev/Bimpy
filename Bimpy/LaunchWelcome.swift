import SwiftUI

struct LaunchWelcome: View {
  let finish: () -> Void
  @Environment(\.accessibilityReduceMotion) var reduced
  @Local var show = false
  var body: some View {
    GeometryReader { geo in
      ZStack {
        LinearGradient(
          colors: [Color(0xF9EEE2), Color(0xF3BAA4), Color(0xFFE2CD)], startPoint: .topLeading,
          endPoint: .bottomTrailing)
        Circle().strokeBorder(.white.opacity(0.46), lineWidth: 1).frame(
          width: geo.size.height * 1.1
        ).position(x: geo.size.width * 0.1, y: geo.size.height * 0.9)
        Circle().strokeBorder(.white.opacity(0.52), lineWidth: 1).frame(
          width: geo.size.height * 1.25
        ).position(x: geo.size.width * (show ? 0.88 : 1.2), y: geo.size.height * 0.15)
        VStack(spacing: 18) {
          Mark(size: 78).padding(28).background(.white.opacity(0.48), in: .rect(cornerRadius: 36))
            .rotationEffect(.degrees(show ? -6 : -20)).scaleEffect(show ? 1 : 0.72)
          Text("Bimpy").font(.system(size: 76, weight: .bold, design: .rounded)).tracking(-3)
          Text(isRussian ? "Добро пожаловать" : "Welcome").font(.system(size: 26, weight: .medium))
          Button(action: finish) {
            Text(isRussian ? "Начать работу" : "Get started").font(
              .system(size: 16, weight: .medium)
            ).padding(.horizontal, 30).frame(height: 48).background(Color(0x432820), in: .capsule)
              .foregroundStyle(.white)
          }
          .buttonStyle(.plain).keyboardShortcut(.defaultAction).padding(.top, 22)
        }.foregroundStyle(Color(0x432820)).opacity(show ? 1 : 0).offset(y: show ? 0 : 18)
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }.onAppear { withAnimation(reduced ? nil : .easeOut(duration: 1.0)) { show = true } }
  }
}
