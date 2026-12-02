import SwiftUI

/// Small illustrated scenes for the three onboarding pages, drawn on the same
/// dark canvas as the Home signature card. Each one previews the part of the app
/// the page describes. Decoration only: the page title and message carry the
/// meaning, so VoiceOver skips the scene.
struct OnboardingScene: View {
    @EnvironmentObject private var model: AppModel
    let page: Int

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        Group {
            switch page {
            case 0: importScene
            case 1: editScene
            default: readyScene
            }
        }
        .padding(20)
        .frame(maxWidth: 320)
        .frame(height: 220)
        .background {
            ZStack {
                RingifyTheme.heroCanvas
                HomeGridPattern().foregroundStyle(.white.opacity(0.05))
                RadialGradient(colors: [RingifyTheme.violet.opacity(0.38), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 240)
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.1), lineWidth: 1) }
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }

    // MARK: Page 1 · sources

    private var importScene: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                sourceTile(model.uiText("Fotoğraflar", "Photos"), systemImage: "photo.on.rectangle")
                sourceTile(model.uiText("Dosyalar", "Files"), systemImage: "folder", isFeatured: true)
                    .offset(y: -10)
                sourceTile(model.uiText("Mikrofon", "Microphone"), systemImage: "mic")
            }
            Text(verbatim: "MP4 · MP3 · M4A · WAV")
                .font(.system(size: 12, weight: .semibold).monospaced())
                .foregroundStyle(.white.opacity(0.6))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.white.opacity(0.08), in: Capsule())
        }
    }

    private func sourceTile(_ title: String, systemImage: String, isFeatured: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(isFeatured ? Color.black : .white)
                .frame(width: 44, height: 44)
                .background(isFeatured ? Color.white : .white.opacity(0.1),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(width: 84, height: 100)
        .background(.white.opacity(isFeatured ? 0.12 : 0.06), in: shape)
        .overlay {
            shape.strokeBorder(isFeatured ? RingifyTheme.violet.opacity(0.9) : .white.opacity(0.1),
                               lineWidth: isFeatured ? 1.5 : 1)
        }
    }

    // MARK: Page 2 · trim

    private static let illustrationPeaks: [Float] = (0..<56).map { index in
        let x = Double(index)
        let shape = abs(sin(x * 0.42)) * 0.55 + abs(sin(x * 0.11 + 0.6)) * 0.4
        return Float(min(1, 0.12 + shape))
    }

    private var editScene: some View {
        VStack(spacing: 16) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let start = width * 0.28
                let end = width * 0.7
                ZStack(alignment: .leading) {
                    WaveformView(samples: Self.illustrationPeaks,
                                 tint: RingifyTheme.violet,
                                 dimmedTint: .white.opacity(0.22),
                                 selection: 0.28...0.7,
                                 barWidth: 3,
                                 barGap: 2)
                    Rectangle()
                        .fill(RingifyTheme.violet.opacity(0.12))
                        .overlay(alignment: .top) { Rectangle().fill(.white).frame(height: 2.5) }
                        .overlay(alignment: .bottom) { Rectangle().fill(.white).frame(height: 2.5) }
                        .frame(width: end - start)
                        .offset(x: start)
                    handle(leading: true).offset(x: start - 12)
                    handle(leading: false).offset(x: end)
                }
            }
            .frame(height: 110)
            HStack(spacing: 8) {
                Image(systemName: "scissors")
                    .font(.system(size: 12, weight: .semibold))
                Text(verbatim: "00:18.4")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.white.opacity(0.1), in: Capsule())
        }
    }

    private func handle(leading: Bool) -> some View {
        let radius: CGFloat = 5
        let shape = leading
            ? UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: radius, style: .continuous)
            : UnevenRoundedRectangle(bottomTrailingRadius: radius, topTrailingRadius: radius, style: .continuous)
        return shape
            .fill(.white)
            .overlay {
                Image(systemName: leading ? "chevron.compact.left" : "chevron.compact.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.black)
            }
            .frame(width: 12)
    }

    // MARK: Page 3 · ready

    private var readyScene: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(RingifyTheme.violet.opacity(0.22))
                    .frame(width: 86, height: 86)
                Circle()
                    .fill(.white)
                    .frame(width: 60, height: 60)
                Image(systemName: "bell.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.black)
            }
            HStack(spacing: 12) {
                Image(systemName: "music.note")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Ringify.m4a")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(verbatim: "00:18.4 · AAC")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 8)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(RingifyTheme.success)
            }
            .padding(10)
            .frame(maxWidth: 240)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}
