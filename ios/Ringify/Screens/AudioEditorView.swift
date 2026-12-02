import Foundation
import RingifyCore
import SwiftUI

struct AudioEditorView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var router: AppRouter
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .caption2) private var rulerHeight: CGFloat = 16
    // The inline layout at accessibility sizes grows its round controls so the
    // scaled symbols stay inside them. The bottom bar keeps 56 and 44.
    @ScaledMetric(relativeTo: .title2) private var inlinePlayDiameter: CGFloat = 56
    @ScaledMetric(relativeTo: .body) private var inlineControlDiameter: CGFloat = 44
    @State private var selection = EditSelection(start: 0, end: 1)
    @State private var zoom = 1.0
    @GestureState private var pinchStartZoom: Double? = nil
    @State private var editingFeedback = false
    @State private var loadedProjectID: UUID?
    @State private var loopPlayback = false
    @State private var hasLoadedPlayback = false
    @State private var showMarkers = false
    @State private var showSuggestions = false
    @State private var history = EditorHistory(
        initial: EditorSnapshot(selection: EditSelection(start: 0, end: 1), effects: .neutral)
    )

    var body: some View {
        screen
            .onAppear { resetFromProject() }
            // A panel belongs to one project. Closing it here also stops a stale
            // flag from reopening the sheet for the next project.
            .onChange(of: model.currentProject?.id) { _, _ in resetFromProject(); closePanels() }
            .onChange(of: selection) { _, _ in stopPlayback() }
            .onChange(of: loopPlayback) { _, _ in refreshLoopPlayback() }
            .onChange(of: scenePhase) { _, phase in
                guard phase != .active else { return }
                _ = persistSelection()
                if model.container.playback.isPlaying { model.container.playback.pause() }
            }
            .onDisappear { _ = persistSelection(); stopPlayback() }
            .sensoryFeedback(.selection, trigger: editingFeedback)
    }

    private var screen: some View {
        Group {
            if let project = model.currentProject {
                studio(project)
            } else {
                emptyStudio
            }
        }
        .background(RingifyTheme.background)
        .navigationTitle(studioTitle)
        .navigationBarTitleDisplayMode(.inline)
        .ringifyNavigationSubtitle(model.currentProject?.name ?? "")
        .toolbar {
            if let project = model.currentProject {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("editor.undo", systemImage: "arrow.uturn.backward", action: undo)
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        .disabled(!history.canUndo)
                        .accessibilityIdentifier("studio.undo")
                    Button("editor.redo", systemImage: "arrow.uturn.forward", action: redo)
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        .disabled(!history.canRedo)
                        .accessibilityIdentifier("studio.redo")
                }
                // The next step sits where Apple puts forward progress, top trailing,
                // so the bottom keeps a single control layer above the tab bar.
                ToolbarItem(placement: .topBarTrailing) {
                    continueButton(project)
                }
            }
        }
        .sheet(isPresented: $showMarkers) { markersSheet }
        .sheet(isPresented: $showSuggestions) { suggestionsSheet }
    }

    /// With undo, redo and Effects in the bar, a long project name was cut to a
    /// few letters. On iOS 26 the title is short and the name moves to the subtitle.
    private var studioTitle: String {
        guard let project = model.currentProject else { return model.uiText("Ses Stüdyosu", "Audio Studio") }
        // Before iOS 26 there is no subtitle, so the name stays the title.
        return RingifyNavigation.supportsSubtitle ? model.uiText("Stüdyo", "Studio") : project.name
    }

    @ViewBuilder private func studio(_ project: RingtoneProject) -> some View {
        if typeSize.isAccessibilitySize {
            // Keep transport reachable at large Dynamic Type; a fixed footer
            // must not consume the entire available editor viewport.
            ScrollView {
                VStack(spacing: 20) {
                    workspace(project)
                    inlinePlaybackControls(project)
                }
                .padding(RingifyTheme.horizontalPadding)
            }
        } else {
            ScrollView {
                workspace(project)
                    .padding(RingifyTheme.horizontalPadding)
            }
            .ringifyBottomBar {
                transportBar(project)
            }
        }
    }

    // MARK: - Empty state

    @ViewBuilder private var emptyStudio: some View {
        if typeSize.isAccessibilitySize {
            ScrollView { emptyStudioContent }
        } else {
            emptyStudioContent
        }
    }

    // The same trim scene as onboarding shows what the studio does before any
    // audio exists, instead of a lone symbol on an empty page.
    private var emptyStudioContent: some View {
        VStack(spacing: 28) {
            if typeSize.isAccessibilitySize {
                Image(systemName: "waveform")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            } else {
                OnboardingScene(page: 1)
            }
            VStack(spacing: 8) {
                Text(model.uiText("Stüdyon hazır", "Your studio is ready"))
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(model.uiText("Düzenlemek için bir ses ekle veya kayıtlı projeni aç.", "Add audio to edit, or open one of your saved projects."))
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                Button { router.push(.importSource) } label: {
                    Label(model.uiText("Ses ekle", "Add audio"), systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .ringifyPrimaryAction()
                .accessibilityIdentifier("studio.import")
                Button { router.selectedTab = .library } label: {
                    Label(model.uiText("Kütüphaneyi aç", "Open library"), systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .ringifySecondaryAction()
                .accessibilityIdentifier("studio.library")
            }
            .frame(maxWidth: 320)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Workspace

    private func workspace(_ project: RingtoneProject) -> some View {
        VStack(spacing: 16) {
            waveformCard(project)
            if !isSelectionValid(project) {
                durationRuleNotice
            }
            zoomControl
            supportActions(project)
        }
    }

    // The scroller runs edge to edge inside the card so a handle at the very
    // start or end keeps its full 44 pt target. Everything else takes the margin.
    private func waveformCard(_ project: RingtoneProject) -> some View {
        VStack(spacing: 16) {
            playbackHeader
                .padding(.horizontal, RingifyTheme.horizontalPadding)
            waveformEditor(project)
            Divider()
                .padding(.horizontal, RingifyTheme.horizontalPadding)
            timeSummary
                .padding(.horizontal, RingifyTheme.horizontalPadding)
        }
        .padding(.vertical, RingifyTheme.horizontalPadding)
        .ringifyCard(padding: 0)
    }

    /// Elapsed time inside the selection, large and on one line, like Voice Memos.
    /// It used to share the transport row and wrapped there.
    private var playbackHeader: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let elapsed = DurationText.formatted(max(0, playhead - selection.start))
            let total = DurationText.formatted(selection.duration)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(elapsed)
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                Text("/ " + total)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if loopPlayback {
                    Label("editor.loop", systemImage: "repeat")
                        .labelStyle(.iconOnly)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RingifyTheme.violet)
                        .accessibilityHidden(true)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.uiText("Oynatma süresi", "Playback time"))
            .accessibilityValue(elapsed + " / " + total)
        }
    }

    private var durationRuleNotice: some View {
        Label {
            Text("editor.durationRule")
        } icon: {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(RingifyTheme.warning)
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var timeSummary: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return layout {
            selectionMetric(model.uiText("Başlangıç", "Start"), seconds: selection.start)
            selectionMetric(model.uiText("Seçili bölüm", "Selection"), seconds: selection.duration, emphasized: true)
            selectionMetric(model.uiText("Bitiş", "End"), seconds: selection.end)
        }
    }

    private func selectionMetric(_ title: String, seconds: TimeInterval, emphasized: Bool = false) -> some View {
        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .center, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(DurationText.formatted(seconds)).font(.headline.monospacedDigit())
                .foregroundStyle(emphasized ? RingifyTheme.violet : Color.primary)
        }
        .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .center)
        .frame(maxWidth: .infinity, alignment: typeSize.isAccessibilitySize ? .leading : .center)
        .accessibilityElement(children: .combine)
    }

    private var rulerIntervals: Int { typeSize.isAccessibilitySize ? 1 : (typeSize >= .xLarge ? 2 : 4) }

    private func waveformEditor(_ project: RingtoneProject) -> some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            GeometryReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(spacing: EditorWaveformMetrics.rulerSpacing) {
                        EditorTimelineRuler(duration: project.sourceDuration, inset: EditorWaveformMetrics.laneInset, intervals: rulerIntervals)
                            .frame(height: rulerHeight)
                        EditorWaveformSelectionView(
                            samples: project.waveformSamples,
                            duration: project.sourceDuration,
                            selection: $selection,
                            playhead: playhead,
                            inset: EditorWaveformMetrics.laneInset,
                            onEditingEnded: { commitSelection(for: project.id) }
                        )
                        .frame(height: EditorWaveformMetrics.laneHeight)
                    }
                    .frame(width: max(proxy.size.width, proxy.size.width * zoom))
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .simultaneousGesture(
                    MagnifyGesture()
                        .updating($pinchStartZoom) { _, origin, _ in
                            // GestureState also resets when the system cancels
                            // a gesture, rather than only on normal completion.
                            if origin == nil { origin = zoom }
                        }
                        .onChanged { value in
                            zoom = StudioZoomRules.proposed(start: pinchStartZoom ?? zoom,
                                magnification: Double(value.magnification))
                        }
                        .onEnded { value in
                            if let origin = pinchStartZoom {
                                zoom = StudioZoomRules.proposed(start: origin,
                                    magnification: Double(value.magnification))
                            }
                        }
                )
            }
            .frame(height: rulerHeight + EditorWaveformMetrics.rulerSpacing + EditorWaveformMetrics.laneHeight)
        }
        .id(project.id)
    }

    private var zoomControl: some View {
        HStack(spacing: 12) {
            Image(systemName: "minus.magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Slider(value: $zoom, in: StudioZoomRules.range)
                .frame(minHeight: 44)
                .accessibilityLabel("editor.zoom")
                .accessibilityIdentifier("studio.zoom")
            Image(systemName: "plus.magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Reset, markers, suggestions

    // Three equal tool tiles, symbol over a short title, like the Photos editor.
    // At accessibility sizes they become full-width rows so titles never clip.
    @ViewBuilder private func supportActions(_ project: RingtoneProject) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            supportButton(Text("editor.reset"), systemImage: "arrow.counterclockwise") { resetSelection(project) }
                .accessibilityIdentifier("studio.reset")
            supportButton(Text(model.uiText("İşaretler", "Markers")), systemImage: "flag",
                badge: project.markers.isEmpty ? nil : project.markers.count) { showMarkers = true }
                .accessibilityIdentifier("studio.markers")
            supportButton(Text(model.uiText("Öneriler", "Suggestions")), systemImage: "sparkles") { showSuggestions = true }
                .accessibilityIdentifier("studio.suggestions")
        }
    }

    private func supportButton(_ title: Text, systemImage: String, badge: Int? = nil,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(HStackLayout(spacing: 12))
                : AnyLayout(VStackLayout(spacing: 6))
            layout {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .overlay(alignment: .topTrailing) {
                        if let badge {
                            Text(badge, format: .number)
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(RingifyTheme.onAction)
                                .padding(.horizontal, 4)
                                .frame(minWidth: 16, minHeight: 16)
                                .background(RingifyTheme.action, in: Capsule())
                                .offset(x: 12, y: -8)
                        }
                    }
                title
                    .font(.footnote.weight(.medium))
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 60,
                   alignment: typeSize.isAccessibilitySize ? .leading : .center)
            .padding(.horizontal, typeSize.isAccessibilitySize ? 16 : 4)
            .background(RingifyTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(RingifyTheme.hairline.opacity(0.6), lineWidth: 0.5)
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(RingifyPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(badge.map { model.uiText("\($0) işaret", "\($0) markers") } ?? "")
    }

    private var markersSheet: some View {
        panelSheet(title: model.uiText("İşaretler", "Markers")) {
            if let project = model.currentProject {
                AudioProjectMarkersPanel(project: project, currentTime: { playhead }) { marker in
                    guard loadedProjectID == project.id, model.currentProject?.id == project.id else { return }
                    do {
                        selection = try AudioMarkers.selection(for: marker, sourceDuration: project.sourceDuration, preferredDuration: selection.duration)
                        commitSelection(for: project.id)
                    } catch { model.present(error) }
                }
            }
        }
    }

    private var suggestionsSheet: some View {
        panelSheet(title: model.uiText("Öneriler", "Suggestions")) {
            if let project = model.currentProject {
                AudioSegmentSuggestionsPanel(project: project, service: model.container.segments) { next in
                    guard loadedProjectID == project.id, model.currentProject?.id == project.id else { return }
                    selection = next
                    commitSelection(for: project.id)
                }
            }
        }
    }

    private func panelSheet<Panel: View>(title: String, @ViewBuilder panel: () -> Panel) -> some View {
        let content = panel()
        return NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("common.done") { closePanels() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }

    private func closePanels() {
        showMarkers = false
        showSuggestions = false
    }

    // MARK: - Transport

    // One symmetric group centered above the tab bar: loop, play, stop. On iOS 26
    // the three glass circles share a container, so they blend as one control.
    // The period polls because playback is not observable.
    private func transportBar(_ project: RingtoneProject) -> some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            RingifyGlassGroup(spacing: 24) {
                HStack(spacing: 24) {
                    loopButton(diameter: 48)
                    playButton(project, diameter: 64)
                    stopButton(diameter: 48)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func inlinePlaybackControls(_ project: RingtoneProject) -> some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            RingifyGlassGroup(spacing: 24) {
                HStack(spacing: 24) {
                    loopButton(diameter: min(80, inlineControlDiameter))
                    playButton(project, diameter: min(96, inlinePlayDiameter))
                    stopButton(diameter: min(80, inlineControlDiameter))
                }
            }
        }
    }

    private func playButton(_ project: RingtoneProject, diameter: CGFloat) -> some View {
        RingifyCircleButton(
            title: model.uiText(model.container.playback.isPlaying ? "Duraklat" : "Oynat", model.container.playback.isPlaying ? "Pause" : "Play"),
            systemImage: model.container.playback.isPlaying ? "pause.fill" : "play.fill",
            emphasis: .prominent,
            diameter: diameter
        ) { togglePlayback(project) }
        .accessibilityIdentifier("studio.playback")
        .disabled(!isSelectionValid(project))
    }

    private func loopButton(diameter: CGFloat) -> some View {
        RingifyCircleButton(
            title: model.localized("editor.loop"),
            systemImage: "repeat",
            diameter: diameter,
            isSelected: loopPlayback
        ) { loopPlayback.toggle() }
        .accessibilityIdentifier("studio.loop")
    }

    private func stopButton(diameter: CGFloat) -> some View {
        RingifyCircleButton(title: model.uiText("Durdur", "Stop"), systemImage: "stop.fill", diameter: diameter) { stopPlayback() }
            .accessibilityIdentifier("studio.stop")
    }

    private func continueButton(_ project: RingtoneProject) -> some View {
        Button {
            if persistSelection() {
                router.push(.effects)
            }
        } label: {
            Text("editor.effects")
        }
        .ringifyToolbarProminent()
        .disabled(!isSelectionValid(project))
        .accessibilityLabel("editor.continue")
        .accessibilityIdentifier("studio.continue")
    }

    // MARK: - Editing logic

    private var playhead: TimeInterval {
        guard hasLoadedPlayback else { return selection.start }
        return min(selection.end, max(selection.start, model.container.playback.currentTime))
    }

    private func isSelectionValid(_ project: RingtoneProject) -> Bool {
        if case .success = RingtoneRules().validate(selection: selection, sourceDuration: project.sourceDuration) { return true }
        return false
    }

    private func togglePlayback(_ project: RingtoneProject) {
        do {
            if model.container.playback.isPlaying {
                model.container.playback.pause()
            } else {
                try model.container.playback.load(url: project.sourceURL)
                try model.container.playback.play(selection: selection, loop: loopPlayback)
                hasLoadedPlayback = true
            }
        } catch { model.present(error) }
    }

    private func stopPlayback() {
        model.container.playback.stop()
        hasLoadedPlayback = false
    }

    private func refreshLoopPlayback() {
        guard hasLoadedPlayback, model.container.playback.isPlaying else { return }
        do {
            // Apply the selected loop state to the existing player immediately;
            // the service retains its current position inside this selection.
            try model.container.playback.play(selection: selection, loop: loopPlayback)
        } catch {
            stopPlayback()
            model.present(error)
        }
    }

    private func undo() {
        guard let projectID = loadedProjectID, model.currentProject?.id == projectID else { return }
        if let snapshot = history.undo() {
            selection = snapshot.selection
            _ = persistSelection()
            editingFeedback.toggle()
        }
    }

    private func redo() {
        guard let projectID = loadedProjectID, model.currentProject?.id == projectID else { return }
        if let snapshot = history.redo() {
            selection = snapshot.selection
            _ = persistSelection()
            editingFeedback.toggle()
        }
    }

    private func resetSelection(_ project: RingtoneProject) {
        let reset = RingtoneRules().clampedSelection(
            start: 0,
            end: min(project.sourceDuration, RingtoneRules.maximumDuration),
            sourceDuration: project.sourceDuration
        )
        guard loadedProjectID == project.id,
            StudioSelectionPersistence.commit(reset, expectedProjectID: project.id, model: model) else { return }
        if selection != reset { editingFeedback.toggle() }
        history.commit(EditorSnapshot(selection: reset, effects: project.effects))
        selection = reset
    }

    private func resetFromProject() {
        hasLoadedPlayback = false
        zoom = StudioZoomRules.range.lowerBound
        loadedProjectID = model.currentProject?.id
        guard let project = model.currentProject else { return }
        selection = project.selection
        history.reset(to: EditorSnapshot(selection: project.selection, effects: project.effects))
    }

    private func persistSelection() -> Bool {
        guard let projectID = loadedProjectID else { return false }
        return StudioSelectionPersistence.commit(selection, expectedProjectID: projectID, model: model)
    }

    private func commitSelection(for projectID: UUID) {
        guard loadedProjectID == projectID, persistSelection() else { return }
        let effects = model.currentProject?.effects ?? .neutral
        if history.current.selection != selection { editingFeedback.toggle() }
        history.commit(EditorSnapshot(selection: selection, effects: effects))
    }
}

// MARK: - Waveform editor

private enum EditorWaveformMetrics {
    static let laneHeight: CGFloat = 200
    static let laneCornerRadius: CGFloat = 6
    static let rulerSpacing: CGFloat = 8
    static let frameEdge: CGFloat = 2.5
    static let handleWidth: CGFloat = 14
    static let handleCornerRadius: CGFloat = 6
    static let minimumTargetWidth: CGFloat = 44
    /// Card margin plus handle width, so a handle's outer edge lines up with the
    /// divider and the summary, and its 44 pt target stays inside the scroller.
    static let laneInset: CGFloat = RingifyTheme.horizontalPadding + handleWidth
}

private struct EditorTimelineRuler: View {
    let duration: TimeInterval
    let inset: CGFloat
    let intervals: Int

    private var total: TimeInterval { max(0, duration.isFinite ? duration : 0) }

    // Labels show whole seconds, so a source shorter than the interval count
    // would repeat them. At most one label per second.
    private var tickCount: Int { max(1, Int(min(Double(intervals), total))) }

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width - inset * 2)
            ForEach(0...tickCount, id: \.self) { tick in
                let fraction = Double(tick) / Double(tickCount)
                let isEdge = tick == 0 || tick == tickCount
                // The edge labels share the lane's frame and align to its ends,
                // so neither one can leave the card.
                Text(DurationText.ruler(total * fraction))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .frame(width: width, alignment: labelAlignment(tick))
                    .position(x: inset + width * CGFloat(isEdge ? 0.5 : fraction), y: proxy.size.height / 2)
            }
        }
        .accessibilityHidden(true)
    }

    private func labelAlignment(_ tick: Int) -> Alignment {
        if tick == 0 { return .leading }
        return tick == tickCount ? .trailing : .center
    }
}

private struct EditorWaveformSelectionView: View {
    let samples: [Float]
    let duration: TimeInterval
    @Binding var selection: EditSelection
    let playhead: TimeInterval
    let inset: CGFloat
    let onEditingEnded: () -> Void
    @State private var dragStartSelection: TimeInterval?
    @State private var dragEndSelection: TimeInterval?

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width - inset * 2)
            let safeDuration = duration.isFinite && duration > 0 ? duration : 1
            let start = min(safeDuration, max(0, selection.start.isFinite ? selection.start : 0))
            let end = min(safeDuration, max(start, selection.end.isFinite ? selection.end : start))
            let startX = CGFloat(start / safeDuration) * width
            let endX = CGFloat(end / safeDuration) * width
            let isNarrow = endX - startX < EditorWaveformMetrics.minimumTargetWidth
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: EditorWaveformMetrics.laneCornerRadius, style: .continuous)
                    .fill(RingifyTheme.subtleFill)
                    .frame(width: width)
                    .offset(x: inset)
                    .allowsHitTesting(false)
                WaveformView(
                    samples: samples,
                    tint: RingifyTheme.violet,
                    dimmedTint: Color(uiColor: .tertiaryLabel),
                    selection: (start / safeDuration)...(end / safeDuration)
                )
                .frame(width: width)
                .offset(x: inset)
                selectionFrame
                    .frame(width: max(2, endX - startX))
                    .offset(x: inset + startX)
                    .allowsHitTesting(false)
                trimHandle(.start)
                    .offset(x: inset + startX - EditorWaveformMetrics.handleWidth)
                trimHandle(.end)
                    .offset(x: inset + endX)
                Capsule().fill(Color.primary)
                    .frame(width: 2)
                    .offset(x: inset + CGFloat(min(safeDuration, max(0, playhead.isFinite ? playhead : start)) / safeDuration) * width)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                // The targets are separate from the handles they serve. When the
                // selection is narrow each takes one half of the lane, so both stay
                // grabbable. `.position` must stay before `.gesture`: the drag then
                // measures in the lane's space, which does not move under the finger.
                trimTarget(laneHeight: proxy.size.height, isNarrow: isNarrow)
                    .position(x: inset + startX - EditorWaveformMetrics.handleWidth / 2, y: proxy.size.height * (isNarrow ? 0.25 : 0.5))
                    .gesture(startDrag(width: width))
                    .focusable(interactions: .edit)
                    .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                        handleKey(press, boundary: .start)
                    }
                    .accessibilityElement()
                    .accessibilityIdentifier("studio.trim.start")
                    .accessibilityLabel("editor.trimStart")
                    .accessibilityValue(DurationText.formatted(selection.start))
                    .accessibilityAdjustableAction { direction in
                        adjust(.start, by: direction == .increment ? 0.1 : -0.1)
                    }
                trimTarget(laneHeight: proxy.size.height, isNarrow: isNarrow)
                    .position(x: inset + endX + EditorWaveformMetrics.handleWidth / 2, y: proxy.size.height * (isNarrow ? 0.75 : 0.5))
                    .gesture(endDrag(width: width))
                    .focusable(interactions: .edit)
                    .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                        handleKey(press, boundary: .end)
                    }
                    .accessibilityElement()
                    .accessibilityIdentifier("studio.trim.end")
                    .accessibilityLabel("editor.trimEnd")
                    .accessibilityValue(DurationText.formatted(selection.end))
                    .accessibilityAdjustableAction { direction in
                        adjust(.end, by: direction == .increment ? 0.1 : -0.1)
                    }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("editor.waveform")
        .accessibilityIdentifier("studio.waveform")
        .accessibilityValue("\(DurationText.formatted(selection.start)) – \(DurationText.formatted(selection.end))")
    }

    private func handleKey(_ press: KeyPress, boundary: StudioTrimRules.Boundary) -> KeyPress.Result {
        let backward = press.key == .leftArrow || press.key == .downArrow
        let step = press.modifiers.contains(.shift) ? 1.0 : 0.1
        adjust(boundary, by: backward ? -step : step)
        return .handled
    }

    private func adjust(_ boundary: StudioTrimRules.Boundary, by delta: Double) {
        let next = StudioTrimRules.adjustedSelection(selection, boundary: boundary,
            delta: delta, sourceDuration: duration)
        guard next != selection else { return }
        selection = next
        onEditingEnded()
    }

    /// Photos-style frame: tinted inside, solid along the top and bottom edges.
    private var selectionFrame: some View {
        Rectangle()
            .fill(RingifyTheme.violet.opacity(0.10))
            .overlay(alignment: .top) {
                Rectangle().fill(Color.primary).frame(height: EditorWaveformMetrics.frameEdge)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.primary).frame(height: EditorWaveformMetrics.frameEdge)
            }
    }

    private func trimHandle(_ boundary: StudioTrimRules.Boundary) -> some View {
        let radius = EditorWaveformMetrics.handleCornerRadius
        let shape = boundary == .start
            ? UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: radius, style: .continuous)
            : UnevenRoundedRectangle(bottomTrailingRadius: radius, topTrailingRadius: radius, style: .continuous)
        return shape
            // Monochrome handles: black in Light, white in Dark, like the selection frame.
            .fill(Color.primary)
            .overlay {
                Image(systemName: boundary == .start ? "chevron.compact.left" : "chevron.compact.right")
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.bold)
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .frame(width: 7, height: 20)
            }
            .frame(width: EditorWaveformMetrics.handleWidth)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func trimTarget(laneHeight: CGFloat, isNarrow: Bool) -> some View {
        Color.clear
            .frame(width: EditorWaveformMetrics.minimumTargetWidth, height: isNarrow ? laneHeight / 2 : laneHeight)
            .contentShape(Rectangle())
    }

    private func startDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStartSelection == nil { dragStartSelection = selection.start }
                let proposed = (dragStartSelection ?? selection.start)
                    + Double(value.translation.width / width) * duration
                selection = StudioTrimRules.adjustedSelection(selection, boundary: .start,
                    delta: proposed - selection.start, sourceDuration: duration)
            }
            .onEnded { _ in
                dragStartSelection = nil
                onEditingEnded()
            }
    }

    private func endDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragEndSelection == nil { dragEndSelection = selection.end }
                let proposed = (dragEndSelection ?? selection.end)
                    + Double(value.translation.width / width) * duration
                selection = StudioTrimRules.adjustedSelection(selection, boundary: .end,
                    delta: proposed - selection.end, sourceDuration: duration)
            }
            .onEnded { _ in
                dragEndSelection = nil
                onEditingEnded()
            }
    }
}
