import SwiftUI

/// The caller owns persistence and routes these actions to the real workspace destinations.
struct BimpyOnboarding: View {
  let hasProvider: Bool
  let hasModel: Bool
  let hasSkill: Bool
  var animateIntro = true
  let openProvider: () -> Void
  let openModel: () -> Void
  let openSkills: () -> Void
  let finish: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var scheme
  @Local private var revealed = false

  static func shouldOffer(
    seen: Bool, quick: Bool, hasAccounts: Bool, hasHistory: Bool, hasProjects: Bool
  ) -> Bool {
    !seen && !quick
  }

  private var motion: Bool { animateIntro && !reduceMotion }
  private var ready: Bool { revealed || !motion }
  private var dark: Bool { scheme == .dark }
  private var progress: Int { [hasProvider, hasModel, hasSkill].filter { $0 }.count }

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
              Text(tr("First steps")).font(.system(size: 21, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
              Spacer()
              ProgressView(value: Double(progress), total: 3)
                .tint(Color.clay).frame(width: 56)
                .accessibilityLabel(tr("Setup progress"))
              Text("\(progress)/3")
                .monospacedDigit().foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
            step(
              "01", "link", "Connect your first provider",
              "Use an account you already have or connect a local model.",
              complete: hasProvider, action: openProvider)
            step(
              "02", "sparkle.magnifyingglass", "Choose a model",
              hasProvider
                ? "Pick a default for this chat. You can switch later."
                : "Connect a provider to see its available models.",
              complete: hasModel, available: hasProvider, action: openModel)
            step(
              "03", "square.stack.3d.up", "Add your first skill",
              "Save instructions you want to reuse across chats.",
              complete: hasSkill, action: openSkills)
          }
          .padding(.horizontal, 2).opacity(ready ? 1 : 0).offset(y: ready ? 0 : 22)
        }
        .padding(22)
      }
      Divider()
      HStack {
        if progress < 3 {
          Button(tr("Skip for now"), action: finish)
            .buttonStyle(.borderless)
            .keyboardShortcut(.cancelAction)
        }
        Spacer()
        Button(tr("Open workspace"), action: finish)
          .buttonStyle(.borderedProminent)
          .tint(dark ? Color(0xAC4B35) : Color(0xA7442E))
          .keyboardShortcut(.defaultAction)
      }
      .padding(.horizontal, 24)
      .padding(.vertical, 16)
    }
    .frame(minWidth: 480, idealWidth: 580, minHeight: 470, idealHeight: 580)
    .onAppear {
      if motion {
        withAnimation(.easeOut(duration: 1.15).delay(0.18)) { revealed = true }
      } else {
        revealed = true
      }
    }
  }

  private var hero: some View {
    VStack(spacing: 11) {
      ZStack {
        RoundedRectangle(cornerRadius: 24)
          .fill(.white.opacity(dark ? 0.1 : 0.66))
          .overlay {
            RoundedRectangle(cornerRadius: 24)
              .strokeBorder(.white.opacity(dark ? 0.18 : 0.66), lineWidth: 1)
          }
          .frame(width: 78, height: 74)
          .rotationEffect(.degrees(ready ? -6 : -21))
        Mark(size: 41)
      }
      .scaleEffect(ready ? 1 : 0.72)
      .offset(y: ready ? 0 : 19)
      .padding(.bottom, 1)
      .accessibilityHidden(true)

      Text("Bimpy")
        .font(.system(size: 44, weight: .bold, design: .rounded))
        .tracking(-1.6).opacity(ready ? 1 : 0).offset(y: ready ? 0 : 14)
        .accessibilityAddTraits(.isHeader)
      Text(isRussian ? "Добро пожаловать" : "Welcome")
        .font(.system(size: 17, weight: .medium))
        .multilineTextAlignment(.center)
    }
    .foregroundStyle(dark ? Color(0xFFEBDE) : Color(0x46271F))
    .padding(.horizontal, 22)
    .padding(.vertical, 28)
    .frame(maxWidth: .infinity)
    .background {
      GeometryReader { geo in
        let w = geo.size.width
        let h = geo.size.height
        ZStack {
          LinearGradient(
            colors: dark
              ? [Color(0x3A2D2A), Color(0x5D332B), Color(0x362623)]
              : [Color(0xF9EEE2), Color(0xF3BAA4), Color(0xFFE2CD)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
          RadialGradient(
            colors: [Color(0xEA7652).opacity(dark ? 0.43 : 0.34), .clear],
            center: ready ? .topTrailing : .bottomLeading,
            startRadius: 8, endRadius: w * 0.63)
          Circle().strokeBorder(.white.opacity(dark ? 0.12 : 0.29), lineWidth: 1)
            .frame(width: h * 1.18, height: h * 1.18)
            .position(x: ready ? w * 0.87 : w * 0.97, y: h * 0.29)
          Circle().strokeBorder(.white.opacity(dark ? 0.13 : 0.43), lineWidth: 1)
            .frame(width: h * 0.83, height: h * 0.83)
            .position(x: ready ? w * 0.13 : w * 0.03, y: h * 0.91)
        }
      }
      .accessibilityHidden(true)
    }
    .clipShape(.rect(cornerRadius: 24))
  }

  private func step(
    _ index: String, _ symbol: String, _ title: String, _ description: String,
    complete: Bool, available: Bool = true, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: complete ? "checkmark" : symbol)
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(complete ? Color.primary : Color.clay)
          .frame(width: 36, height: 36)
          .background(.primary.opacity(0.055), in: .rect(cornerRadius: 10))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text(tr(title)).font(.system(size: 14, weight: .semibold))
          Text(tr(description)).font(.system(size: 12))
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 4)
        Text(index).font(.system(size: 11, design: .monospaced))
          .foregroundStyle(.secondary).accessibilityHidden(true)
        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
          .foregroundStyle(.secondary).accessibilityHidden(true)
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 8)
      .background(.primary.opacity(0.026), in: .rect(cornerRadius: 13))
      .contentShape(.rect(cornerRadius: 13))
    }
    .buttonStyle(.plain)
    .disabled(!available)
    .opacity(available ? 1 : 0.65)
    .accessibilityLabel(tr(title))
    .accessibilityHint(tr(description))
    .accessibilityValue(complete ? tr("Completed") : tr("Not completed"))
  }
}
