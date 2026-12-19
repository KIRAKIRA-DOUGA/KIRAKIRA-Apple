import SwiftUI

struct VideoPlaybackControls: View {
    @ScaledMetric(relativeTo: .title) private var playGlyphSize: CGFloat = 37.5
    @ScaledMetric(relativeTo: .title3) private var skipGlyphSize: CGFloat = 30
    @Environment(VideoPullDismissal.self) private var pull
    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    @Environment(\.overlayArrangementZIndex) private var overlayZIndex
    @State private var settings: PlayerSettings?
    @Binding var danmakuVisible: Bool
    @Bindable var model: VideoPlaybackModel
    @Environment(PictureInPictureCoordinator.self) private var pip
    let isFullscreen: Bool
    let toggleFullscreen: () -> Void
    let onClose: () -> Void

    private var isTabletopDeck: Bool {
        isFullscreen && overlayZIndex == 0
    }

    private var backActionTitle: LocalizedStringResource {
        if isFullscreen { return .videoPlaybackExitFullscreen }
        return pip.showsCollapseButton ? .playbackCollapse : .close
    }

    var body: some View {
        Group {
            if isTabletopDeck {
                tabletopControls
            } else {
                overlayControls
                    .opacity(model.controlsVisible ? 1 : 0)
                    .allowsHitTesting(model.controlsVisible)
                    .accessibilityHidden(!model.controlsVisible)
            }
        }
        .environment(\.colorScheme, .dark)
        .onChange(of: settings != nil) { if settings != nil { pull.cancel() } }
        .sheet(item: $settings) { destination in
            NavigationStack {
                Group {
                    switch destination {
                    case .danmaku: SettingsDanmakuView(title: destination.title, showsPreview: false)
                    case .player: SettingsPlayerView(title: destination.title)
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { settings = nil }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var overlayControls: some View {
        ZStack {
            GeometryReader { geometry in
                // Leave room for the two 44 pt control rows and their outer padding.
                let available = max(44, geometry.size.height - 2 * (44 + 12))
                transportControls(
                    spacing: transportSpacing(width: geometry.size.width),
                    playSize: min(72, available),
                    skipSize: min(52, available)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            VStack {
                HStack {
                    if isFullscreen || verticalEdge == nil {
                        VideoCloseButton(title: backActionTitle, onClose: onClose)
                            .disabled(!isFullscreen && pip.transitioning && !pull.isLeaving)
                    }
                    Spacer()
                    playbackOptions
                }
                .padding([.top, .horizontal], 12)
                .containerCornerOffset(.leading, sizeToFit: true)

                Spacer()

                HStack(spacing: 8) {
                    VideoPlaybackTimeline(
                        progress: $model.progress,
                        isScrubbing: $model.isScrubbing,
                        elapsedText: model.elapsedText,
                        remainingText: model.remainingText,
                        duration: model.duration,
                        canSeek: model.canSeek,
                        height: 44
                    )

                    Button(action: toggleFullscreen) {
                        Label(
                            isFullscreen ? .videoPlaybackExitFullscreen : .videoPlaybackEnterFullscreen,
                            systemImage: isFullscreen
                                ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                        )
                        .labelStyle(.iconOnly)
                        .font(.body)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(width: 44, height: 44)
                }
                .padding([.bottom, .horizontal], 12)
            }
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .buttonSizing(.flexible)
        .background {
            Color.black.opacity(0.35)
                .ignoresSafeArea(isFullscreen ? .all : [])
                .allowsHitTesting(false)
        }
    }

    // Match the measured AVKit gaps from compact inline video through landscape fullscreen.
    private func transportSpacing(width: CGFloat) -> CGFloat {
        let compact = min(1, max(0, (width - 359) / 49))
        let wide = min(1, max(0, (width - 408) / 208))
        return 20 + 18 * compact + 30 * wide
    }

    private func transportControls(spacing: CGFloat, playSize: CGFloat? = nil, skipSize: CGFloat? = nil) -> some View {
        let skipIconSize = isTabletopDeck ? playGlyphSize : min(skipGlyphSize, 36)
        let playing = model.isPlaying

        return HStack(spacing: spacing) {
            SkipButton(forward: false, iconSize: skipIconSize) { model.skip(by: -10) }
                .frame(width: skipSize, height: skipSize)
                .disabled(!model.canSeek)

            Button {
                model.isPlaying.toggle()
            } label: {
                PlayPauseIcon(playing: playing, visible: isTabletopDeck || model.controlsVisible)
                    .frame(width: min(playGlyphSize, 44), height: min(playGlyphSize, 44))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .accessibilityLabel(playing ? .videoPlaybackPause : .videoPlaybackPlay)
            .frame(width: playSize, height: playSize)
            .disabled(!model.canPlay)

            SkipButton(forward: true, iconSize: skipIconSize) { model.skip(by: 10) }
                .frame(width: skipSize, height: skipSize)
                .disabled(!model.canSeek)
        }
    }

    private var playbackOptions: some View {
        HStack(spacing: 0) {
            Toggle(isOn: $danmakuVisible) {
                Label {
                    Text(.danmakuVisible)
                } icon: {
                    if danmakuVisible {
                        Image(systemName: "text.bubble.fill")
                    } else {
                        danmakuOffIcon
                    }
                }
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
            }
            .toggleStyle(.button)
            .onChange(of: danmakuVisible) { model.showControls() }

            Menu {
                ForEach(PlayerSettings.allCases) { destination in
                    Button(destination.title, systemImage: destination.symbol) { settings = destination }
                }
            } label: {
                Label(.settings, systemImage: "gearshape")
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
        }
        .font(.body)
        .buttonStyle(.plain)
        .glassEffect(.regular, in: .capsule)
    }

    // SF Symbols has no text.bubble.slash. Leave a transparent gap around the diagonal.
    private var danmakuOffIcon: some View {
        let slash = Image(systemName: "line.diagonal").font(.title).scaleEffect(x: -1, y: 1)
        return Image(systemName: "text.bubble")
            .mask {
                Rectangle()
                    .overlay { slash.fontWeight(.heavy).blendMode(.destinationOut) }
                    .compositingGroup()
            }
            .overlay { slash.fontWeight(.light) }
            .accessibilityHidden(true)
    }

    private var tabletopControls: some View {
        VStack(spacing: 12) {
            VideoPlaybackTimeline(
                progress: $model.progress,
                isScrubbing: $model.isScrubbing,
                elapsedText: model.elapsedText,
                remainingText: model.remainingText,
                duration: model.duration,
                canSeek: model.canSeek,
                height: 44
            )

            transportControls(spacing: 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button(action: toggleFullscreen) {
                Label(.videoPlaybackExitFullscreen, systemImage: "arrow.down.right.and.arrow.up.left")
                    .font(.headline)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(height: 52)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .buttonSizing(.flexible)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }
}

/// Keep a stable back chevron while VoiceOver describes the current action.
struct VideoCloseButton: View {
    var title: LocalizedStringResource = .close
    let onClose: () -> Void

    var body: some View {
        Button(action: onClose) {
            Label(title, systemImage: "chevron.backward")
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 44, height: 44)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .buttonSizing(.flexible)
    }
}

private struct PlayPauseIcon: UIViewRepresentable {
    let playing: Bool
    let visible: Bool

    func makeUIView(context: Context) -> PlayPauseGlyph {
        let icon = PlayPauseGlyph()
        icon.setPlaying(playing, animated: false)
        return icon
    }

    func updateUIView(_ icon: PlayPauseGlyph, context: Context) {
        icon.setPlaying(playing, animated: visible && !context.environment.accessibilityReduceMotion)
    }
}

private struct SkipIcon: UIViewRepresentable {
    let forward: Bool
    let trigger: Int

    func makeUIView(context: Context) -> SkipGlyph {
        SkipGlyph(forward: forward)
    }

    func updateUIView(_ icon: SkipGlyph, context: Context) {
        icon.update(trigger: trigger)
    }
}

private struct SkipButton: View {
    let forward: Bool
    let iconSize: CGFloat
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var trigger = 0

    var body: some View {
        Button {
            action()
            if !reduceMotion { trigger += 1 }
        } label: {
            SkipIcon(forward: forward, trigger: trigger)
                .frame(width: iconSize, height: iconSize)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityLabel(forward ? .videoPlaybackSkipForward : .videoPlaybackSkipBackward)
    }
}

private enum PlayerSettings: CaseIterable, Identifiable {
    case danmaku, player

    var id: Self { self }
    var title: LocalizedStringResource {
        switch self {
        case .danmaku: .videoDanmakuSettings
        case .player: .videoPlaybackSettings
        }
    }

    var symbol: String {
        switch self {
        case .danmaku: "text.bubble"
        case .player: "play.rectangle"
        }
    }
}
