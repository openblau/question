import AppKit
import SwiftUI

struct ChatView: View {
    let session: ChatSession
    let onHide: () -> Void
    let onEndSession: () -> Void
    let onHeightChange: (CGFloat) -> Void

    var body: some View {
        VStack(spacing: 0) {
            InputBar(session: session)
                .id(session.generation)
            if !session.turns.isEmpty {
                Transcript(
                    turns: session.turns, backend: session.backend,
                    onNewChat: session.end, onHide: onHide, onEndSession: onEndSession)
            }
        }
        // Ask for the natural height of short replies. Only the transcript compresses at the cap.
        .frame(width: PanelController.width)
        .frame(maxHeight: PanelController.maxHeight, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { onHeightChange($0) }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(PanelBackground())
        .clipShape(PanelBackground.shape)
        .onExitCommand(perform: onEndSession)
    }
}

private struct InputBar: View {
    let session: ChatSession

    @State private var input = ""
    @State private var keyError: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            inputRow
            if !session.draftPictures.isEmpty {
                PictureStrip(pictures: session.draftPictures) { picture in
                    session.draftPictures.removeAll { $0.id == picture.id }
                    focused = true
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            if let keyError {
                Label(keyError, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: session.needsKey) { clearInput() }
        .onChange(of: session.focusTick) { focused = true }
        .onAppear { focused = true }
    }

    private var inputRow: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: session.needsKey ? "key" : "magnifyingglass")
                .font(.system(size: 20, weight: .medium))
                .frame(width: 24, height: 28)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            Group {
                if session.needsKey {
                    SecureField("Paste your Anthropic API key", text: $input)
                } else {
                    TextField(session.turns.isEmpty ? "Ask anything" : "Ask a follow-up", text: $input, axis: .vertical)
                        .lineLimit(1...PanelController.maxInputLines)
                }
            }
            .textFieldStyle(.plain)
            .font(.system(size: 21))
            .frame(minHeight: 28)
            .focused($focused)
            .onSubmit(submit)

            inputAction
                .frame(width: 28, height: 28)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(minHeight: PanelController.compactHeight)
    }

    private var canSubmit: Bool {
        !session.draftPictures.isEmpty || !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder private var inputAction: some View {
        if session.isBusy {
            Button(action: session.stop) {
                Image(systemName: "stop.circle.fill")
                    .font(.system(size: 24))
            }
            .accessibilityLabel("Stop response")
            .help("Stop response")
        } else if !canSubmit && session.turns.isEmpty {
            Image(systemName: "eye.slash")
                .font(.system(size: 17))
                .foregroundStyle(.secondary)
                .accessibilityLabel("Incognito")
                .help("Incognito. Press Esc to erase this session.")
        } else {
            Button(action: submit) {
                Image(systemName: session.needsKey ? "checkmark.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(canSubmit ? Color.accentColor : Color.secondary)
            }
            .disabled(!canSubmit)
            .accessibilityLabel(session.needsKey ? "Save API key" : "Send question")
            .help(session.needsKey ? "Save API key (Return)" : "Send question (Return)")
        }
    }

    private func clearInput() {
        input = ""
        keyError = nil
    }

    private func submit() {
        guard canSubmit, !session.isBusy else { return }
        let text = input
        clearInput()
        if session.needsKey {
            do { try session.saveKey(text) } catch { keyError = error.localizedDescription }
        } else {
            session.ask(text)
        }
        focused = true
    }
}

struct Transcript: View {
    let turns: [ChatSession.Turn]
    let backend: ChatSession.Backend
    let onNewChat: () -> Void
    let onHide: () -> Void
    let onEndSession: () -> Void

    @State private var position = ScrollPosition(edge: .bottom)
    @State private var showLatest = false

    private struct Viewport: Equatable {
        let height: CGFloat
        let atBottom: Bool
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                // Measure all turns so a long answer never changes the estimated height above the reader.
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(turns) { turn in
                        if turn.id != turns.first?.id { Divider() }
                        TurnView(turn: turn)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            }
            // The native bottom anchor follows size changes only while the user is at that edge.
            .defaultScrollAnchor(.bottom)
            .scrollPosition($position)
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .onChange(of: turns.last?.id) { position.scrollTo(edge: .bottom) }
            .onScrollGeometryChange(for: Viewport.self) { geometry in
                Viewport(height: geometry.containerSize.height,
                         atBottom: geometry.visibleRect.maxY >= geometry.contentSize.height - 1)
            } action: { old, new in
                // A growing draft shrinks the viewport without changing the transcript's content size.
                if new.height < old.height, old.atBottom {
                    position.scrollTo(edge: .bottom)
                } else {
                    showLatest = !new.atBottom
                }
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.85))
            .clipShape(.rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.07)))
            .padding(.horizontal, 8)

            footer
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Image(systemName: "eye.slash")
                Text("Incognito")
                Text("·")
                Text(backend.label)
            }
            .help("Ending this session erases the conversation from memory.")
            Spacer()
            if showLatest {
                Button("Latest", systemImage: "arrow.down") { position.scrollTo(edge: .bottom) }
                    .foregroundStyle(.tint)
                    .help("Scroll to the latest answer")
            }
            Button(action: onNewChat) { actionLabel("New Chat", shortcut: "⌘N") }
                .keyboardShortcut("n", modifiers: .command)
                .help("Erase this session and start a new chat")
            Button(action: onHide) { actionLabel("Hide", shortcut: "⌥Space") }
                .help("Hide and keep this session (⌥Space)")
            Button(action: onEndSession) { actionLabel("End Session", shortcut: "esc") }
                .help("End this session and erase it from memory (Esc)")
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 22)
        .frame(height: 42)
    }

    private func actionLabel(_ title: String, shortcut: String) -> some View {
        HStack(spacing: 5) {
            Text(title)
            Text(shortcut)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 5)
                .frame(height: 17)
                .background(.primary.opacity(0.07), in: .rect(cornerRadius: 4))
        }
    }
}

private struct PictureStrip: View {
    let pictures: [PastedPicture]
    var remove: ((PastedPicture) -> Void)? = nil

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(pictures) { picture in
                    Image(nsImage: picture.preview)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 104, height: 76)
                        .background(.quaternary)
                        .clipShape(.rect(cornerRadius: 10))
                        .accessibilityLabel("Pasted picture")
                        .overlay(alignment: .topTrailing) {
                            if let remove {
                                Button { remove(picture) } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.body)
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .black.opacity(0.8))
                                        .padding(4)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove picture")
                                .help("Remove picture")
                            }
                        }
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}

private struct TurnView: View {
    let turn: ChatSession.Turn

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !turn.pictures.isEmpty { PictureStrip(pictures: turn.pictures) }
            if !turn.question.isEmpty {
                Text(turn.question)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .textSelection(.enabled)
            }

            if !turn.answer.isEmpty {
                MarkdownView(text: turn.answer)
            }

            if let status = turn.status, !turn.done {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(status)
                }
                .font(.body)
                .foregroundStyle(.secondary)
            }

            if let error = turn.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }

            if !turn.sources.isEmpty {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(turn.sources, id: \.self) { source in
                            if let url = URL(string: source.url) {
                                Link(destination: url) {
                                    HStack(spacing: 6) {
                                        Image(systemName: "arrow.up.right")
                                        Text(source.title).lineLimit(1)
                                    }
                                }
                                .help(source.url)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                } label: {
                    Text("Sources (\(turn.sources.count))")
                        .foregroundStyle(.secondary)
                }
                .font(.callout)
            }
        }
    }
}

/// Liquid Glass on macOS 26 and later, the classic blur before that.
/// Dragging any part of it that isn't a control moves the panel.
private struct PanelBackground: View {
    static let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    var body: some View {
        Group {
            if #available(macOS 26.0, *) {
                Color(nsColor: .windowBackgroundColor).opacity(0.58)
                    .glassEffect(.regular, in: Self.shape)
            } else {
                VisualEffectBackground().overlay(Self.shape.strokeBorder(.white.opacity(0.08)))
            }
        }
        .contentShape(Self.shape)
        .gesture(WindowDragGesture())
        .allowsWindowActivationEvents(true)
    }
}

private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
