import RingifyCore
import SwiftUI
import UniformTypeIdentifiers

struct AudioConversionView: View {
    @StateObject private var viewModel: AudioConversionViewModel
    @State private var showImporter = false
    init(service: any AudioConversionService) {
        _viewModel = StateObject(wrappedValue: AudioConversionViewModel(service: service))
    }
    var body: some View {
        Form {
            flowSection
            sourceSection
            outputSection
            if viewModel.isWorking {
                Section {
                    ProgressView("conversion.working")
                    Button("common.cancel", role: .cancel) { viewModel.cancel() }
                }
            } else if let result = viewModel.result {
                Section {
                    Text(result.url.lastPathComponent).textSelection(.enabled)
                    Text(result.duration.formatted(.number.precision(.fractionLength(1))) + " s · " + ByteCountFormatter.string(fromByteCount: result.byteCount, countStyle: .file))
                        .font(.subheadline).foregroundStyle(.secondary)
                } header: { Text("conversion.ready").textCase(nil) } footer: { Text("conversion.saveHint") }
            }
        }
        .navigationTitle("conversion.title")
        .navigationBarTitleDisplayMode(.inline)
        .ringifyBottomBar { bottomBar }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.mpeg4Movie, .mp3]) { result in
            do { viewModel.select(try result.get()) }
            catch { viewModel.error = error.localizedDescription }
        }
        .alert("conversion.failed", isPresented: Binding(get: { viewModel.error != nil }, set: { if !$0 { viewModel.error = nil } })) {
            Button("common.done") { viewModel.error = nil }
        } message: { Text(viewModel.error ?? "") }
        .onDisappear { viewModel.dispose() }
    }

    /// Input and output formats at a glance; the output side follows the picker.
    private var flowSection: some View {
        Section {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { flowItems }
                VStack(spacing: 8) { flowItems }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private var flowItems: some View {
        formatBadge("MP4 · MP3", systemImage: "film", isOutput: false)
        Image(systemName: "arrow.right")
            .font(.body.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityLabel(Text(verbatim: "→"))
        formatBadge(viewModel.format == .wav ? "WAV" : "M4A", systemImage: "waveform", isOutput: true)
    }

    private func formatBadge(_ title: String, systemImage: String, isOutput: Bool) -> some View {
        // An explicit HStack: inside a Form row a Label dropped its title.
        HStack(spacing: 6) {
            Image(systemName: systemImage)
            Text(verbatim: title)
        }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isOutput ? RingifyTheme.onAction : Color.primary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isOutput ? RingifyTheme.action : RingifyTheme.surface, in: Capsule())
            .overlay { Capsule().strokeBorder(RingifyTheme.hairline.opacity(isOutput ? 0 : 0.6), lineWidth: 0.5) }
    }

    private var sourceSection: some View {
        Section {
            Button { showImporter = true } label: {
                HStack(spacing: 14) {
                    RingifyIconTile(systemImage: viewModel.sourceURL == nil ? "doc.badge.plus" : "music.note", size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        sourceTitle
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        Text(viewModel.sourceURL == nil
                             ? LocalizedStringKey("conversion.choose.detail")
                             : LocalizedStringKey("conversion.choose.change"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let ext = viewModel.sourceURL?.pathExtension, !ext.isEmpty {
                        Text(verbatim: ext.uppercased())
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RingifyTheme.subtleFill, in: Capsule())
                    } else {
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .disabled(viewModel.isWorking)
            .accessibilityIdentifier("conversion.choose")
        } header: {
            Text("conversion.source").textCase(nil)
        } footer: { Text("conversion.limits") }
    }

    private var sourceTitle: Text {
        if let url = viewModel.sourceURL { return Text(url.lastPathComponent) }
        return Text("conversion.choose")
    }

    private var outputSection: some View {
        Section {
            TextField("conversion.filename", text: $viewModel.filename)
                .disabled(viewModel.isWorking || viewModel.result != nil)
                .accessibilityIdentifier("conversion.filename")
            Picker("conversion.format", selection: $viewModel.format) {
                Text("WAV / PCM 16-bit").tag(AudioConversionFormat.wav)
                Text("M4A / AAC").tag(AudioConversionFormat.m4a)
            }
            .disabled(viewModel.isWorking || viewModel.result != nil)
            .accessibilityIdentifier("conversion.format")
        } header: { Text("conversion.output").textCase(nil) }
    }

    // One primary action per state: convert before a result exists, share after.
    @ViewBuilder private var bottomBar: some View {
        if let result = viewModel.result {
            ShareLink(item: result.url) {
                Label("conversion.share", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .ringifyPrimaryAction()
            .accessibilityIdentifier("conversion.share")
        } else {
            // Keeps the bar populated while converting so the inset never collapses to an empty strip.
            RingifyPrimaryButton(
                title: viewModel.isWorking ? "conversion.working" : "conversion.start",
                systemImage: "arrow.left.arrow.right",
                isLoading: viewModel.isWorking,
                isDisabled: viewModel.sourceURL == nil || viewModel.filename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ) { viewModel.start() }
            .accessibilityIdentifier("conversion.start")
        }
    }
}
