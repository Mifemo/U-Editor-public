import SwiftUI
import ComposableArchitecture
#if os(macOS)
import AppKit
#endif

/// Chat transcript with a compact header (provider/model, new chat, API keys), the editor-context chip and a
/// multi-line input.
///
/// All chat state (messages, streaming, provider, errors, persistence) lives in `ChatReducer`; this view only
/// renders `ChatState` and sends actions, so history survives view re-creation (it is persisted by the reducer) and a
/// running answer can be cancelled.
struct ChatUIView: View {
    #if os(macOS)
    @Environment(\.openSettings) private var openSettingsAction
    #endif
    let store: StoreOf<ChatReducer>
    /// What the editor shows right now; when the context toggle is on, the most specific part of it (selection, else
    /// file, else project) is sent with every question. Nil when the chat is shown without an editor.
    let editorState: (any ContextEditorState)?
    /// Inserts a code block's text at the editor's caret ("Insert" button); nil hides the button.
    var onInsertCode: ((String) -> Void)?

    @AppStorage(SettingsKey.aiIncludeContext) private var useEditorContext = true
    @AppStorage(SettingsKey.aiSendWithEnter) private var sendWithEnter = true
    @State private var inputText: String = ""
    @State private var inputHeight: CGFloat = 22
    @State private var focusRequest = 0
    @State private var configuredProviders: Set<AIProvider> = []
    @State private var showCredentialSetup: Bool = false
    @State private var didRestoreHistory = false
    /// Bumped when a model is picked so the header re-reads the model setting.
    @State private var modelRevision = 0

    private let credentialManager = CredentialManager.shared

    init(store: StoreOf<ChatReducer>, editorState: (any ContextEditorState)? = nil, onInsertCode: ((String) -> Void)? = nil) {
        self.store = store
        self.editorState = editorState
        self.onInsertCode = onInsertCode
    }

    /// Context that will be sent with the next question.
    private var effectiveContext: ChatContext? {
        guard useEditorContext, let editorState else { return nil }
        return DefaultContextBuilder().buildContext(for: editorState)
    }

    /// Cheap description for the context chip (no disk access).
    private var contextLabel: String? {
        guard let editorState else { return nil }
        let label = DefaultContextBuilder().describe(editorState)
        return label == "No context" ? nil : label
    }

    /// Only a very large selection can exceed the limit (files are excerpted), so no disk access is needed.
    private var contextIsTruncated: Bool {
        guard useEditorContext, let editorState else { return false }
        return (editorState.selectedText?.count ?? 0) > 20_000
    }

    private var isProviderConfigured: Bool {
        !store.currentProvider.requiresAPIKey || configuredProviders.contains(store.currentProvider)
    }

    private var currentModel: String {
        _ = modelRevision
        return EditorSettings.effectiveModel(for: store.currentProvider) ?? "default"
    }

    private var isBusy: Bool { store.isLoading || store.isStreaming }

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && isProviderConfigured && !isBusy
    }

    var body: some View {
        WithPerceptionTracking {
            VStack(spacing: 0) {
                header
                Divider()
                if store.messages.isEmpty && store.streamingMessage == nil && !isBusy {
                    emptyState
                } else {
                    transcript
                }
                inputArea
            }
            .background(.background)
            .onAppear {
                if !didRestoreHistory {
                    didRestoreHistory = true
                    if store.messages.isEmpty {
                        store.send(._restorePersistence(ChatReducer.loadPersistedHistory()))
                    }
                }
                refreshProviderStatus()
                focusRequest += 1
            }
            .sheet(isPresented: $showCredentialSetup, onDismiss: refreshProviderStatus) {
                CredentialSetupSheet { showCredentialSetup = false }
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(AIProvider.chatProviders, id: \.self) { provider in
                    Menu(provider.displayName + (isConfigured(provider) ? "" : " (no API key)")) {
                        ForEach(EditorSettings.suggestedModels(for: provider), id: \.self) { model in
                            Button(model) { select(provider: provider, model: model) }
                        }
                    }
                }
                Divider()
                Button("Model Settings…") { openAISettings() }
            } label: {
                HStack(spacing: 5) {
                    // Status as symbol and color (HIG: never color alone).
                    Image(systemName: isProviderConfigured ? "checkmark.circle.fill" : "key.slash")
                        .foregroundStyle(isProviderConfigured ? Color.green : Color.orange)
                        .imageScale(.small)
                        .accessibilityLabel(isProviderConfigured ? "Ready" : "No API key")
                    Text(store.currentProvider.shortName)
                        .fontWeight(.semibold)
                    Text(currentModel)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .font(.callout)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .fixedSize(horizontal: false, vertical: true)
            .help("Choose provider and model")

            Spacer(minLength: 4)

            IconButton("API Keys…", systemImage: "key") { showCredentialSetup = true }
            IconButton("New Chat", systemImage: "square.and.pencil") {
                store.send(.clearHistory)
                inputText = ""
                focusRequest += 1
            }
            .disabled(store.messages.isEmpty && !isBusy)
        }
        .padding(.horizontal, HIGMetrics.controlSpacing + 2)
        .padding(.vertical, 6)
    }

    // MARK: Transcript

    private var transcript: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(store.messages, id: \.id) { message in
                        MessageBubbleView(
                            message: message,
                            onRegenerate: isBusy ? nil : { store.send(.regenerateMessage(id: message.id)) },
                            onDelete: isBusy ? nil : { store.send(.deleteMessage(id: message.id)) },
                            onInsertCode: onInsertCode
                        )
                        .id(message.id)
                    }

                    if let streaming = store.streamingMessage {
                        MessageBubbleView(message: streaming, onInsertCode: onInsertCode)
                            .id(streaming.id)
                    } else if isBusy {
                        HStack(spacing: 8) {
                            TypingIndicator()
                            Text("Thinking…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let error = store.error {
                        errorBanner(error)
                    }

                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(14)
            }
            .onAppear { scrollProxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: store.streamingMessage?.content) { _ in
                scrollProxy.scrollTo("bottom", anchor: .bottom)
            }
            .onChange(of: store.messages.count) { _ in
                Motion.animate(.easeOut(duration: 0.2)) { scrollProxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: store.error) { _ in
                withAnimation(.easeOut(duration: 0.2)) { scrollProxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }

    private func errorBanner(_ error: ChatError) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text(error.localizedDescription)
                    .font(.callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                switch error {
                case .noCredentialConfigured, .invalidAPIKey:
                    Button("Add API Key…") { showCredentialSetup = true }
                default:
                    Button("Retry") { store.send(.retryLast) }
                }
                Button("Dismiss") { store.send(.resetError) }
            }
            .controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Error")
    }

    // MARK: Empty state

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 14) {
                ContentUnavailableView {
                    Label("Ask \(store.currentProvider.shortName) About Your Code", systemImage: "sparkles")
                } description: {
                    Text(contextLabel.map { "Questions include: \($0)" } ?? "Open a file or select code to give the assistant context.")
                }
                .padding(.top, HIGMetrics.groupSpacing)

                if !isProviderConfigured {
                    Button {
                        showCredentialSetup = true
                    } label: {
                        Label("Add a \(store.currentProvider.shortName) API Key", systemImage: "key.fill")
                    }
                    .controlSize(.large)
                    .padding(.top, 4)
                }

                VStack(spacing: 6) {
                    suggestion("Explain this code", "Explain what this code does, step by step.")
                    suggestion("Find bugs", "Review this code for bugs, edge cases and crashes. List each problem with a fix.")
                    suggestion("Write tests", "Write unit tests for this code.")
                    suggestion("Add documentation", "Add concise documentation comments to this code.")
                    suggestion("Improve it", "Suggest improvements to readability and performance, with the changed code.")
                }
                .padding(.top, 8)
                .disabled(!isProviderConfigured)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
        }
    }

    private func suggestion(_ title: String, _ prompt: String) -> some View {
        Button {
            send(prompt)
        } label: {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: 280)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    // MARK: Input

    private var inputArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let contextLabel {
                HStack(spacing: 6) {
                    Button {
                        useEditorContext.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: useEditorContext ? "paperclip" : "paperclip.badge.ellipsis")
                            Text(contextLabel)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .font(.callout)
                        .strikethrough(!useEditorContext)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .tint(useEditorContext ? .accentColor : nil)
                    .accessibilityLabel(useEditorContext ? "Context included: \(contextLabel)" : "Context left out: \(contextLabel)")
                    .help(useEditorContext ? "Sent with your question — click to leave it out" : "Click to include it with your question")
                    if contextIsTruncated {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                            .help("The selection is very large and will be shortened to 20,000 characters")
                            .accessibilityLabel("The selection will be shortened")
                    }
                    Spacer()
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                ZStack(alignment: .topLeading) {
                    #if os(macOS)
                    ChatInputField(
                        text: $inputText,
                        height: $inputHeight,
                        sendWithEnter: sendWithEnter,
                        focusRequest: focusRequest,
                        onSubmit: { send(inputText) }
                    )
                    .frame(height: inputHeight)
                    #endif
                    if inputText.isEmpty {
                        Text(isProviderConfigured ? "Ask anything… (\(sendWithEnter ? "⏎ to send, ⇧⏎ new line" : "⌘⏎ to send"))" : "Add an API key to start chatting")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
                .font(.body)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator))

                if isBusy {
                    Button {
                        store.send(.cancelStreaming)
                    } label: {
                        Label("Stop Generating", systemImage: "stop.fill")
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .help("Stop Generating")
                } else {
                    Button {
                        send(inputText)
                    } label: {
                        Label("Send", systemImage: "arrow.up")
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .disabled(!canSend)
                    .help("Send")
                }
            }
        }
        .padding(HIGMetrics.controlSpacing + 2)
        .overlay(alignment: .top) { Divider() }
    }

    // MARK: Actions

    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, isProviderConfigured, !isBusy else { return }
        inputText = ""
        // The reducer appends the user message, builds the system prompt (provider + language + context) and
        // streams the answer into `streamingMessage`.
        store.send(.sendMessage(content: trimmed, context: effectiveContext))
    }

    private func select(provider: AIProvider, model: String) {
        if provider != store.currentProvider {
            store.send(.setProvider(provider))
        }
        store.send(.selectModel(model, provider: provider))
        modelRevision += 1
        refreshProviderStatus()
    }

    private func isConfigured(_ provider: AIProvider) -> Bool {
        !provider.requiresAPIKey || configuredProviders.contains(provider)
    }

    private func openAISettings() {
        #if os(macOS)
        SettingsWindow.select(.ai)
        openSettingsAction()
        #endif
    }

    private func refreshProviderStatus() {
        Task {
            var configured: Set<AIProvider> = []
            for provider in AIProvider.chatProviders where provider.requiresAPIKey {
                if await credentialManager.isConfigured(provider) { configured.insert(provider) }
            }
            await MainActor.run { configuredProviders = configured }
        }
    }
}

#if os(macOS)
/// Multi-line chat input on top of `NSTextView`: grows with its text (up to ~8 lines), sends on Return (or ⌘Return,
/// see Settings › AI) and inserts a line break on ⇧Return / Return.
struct ChatInputField: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    var sendWithEnter: Bool
    /// Changing this value focuses the field.
    var focusRequest: Int
    var onSubmit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.textContainer?.lineFragmentPadding = 5
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.string = text
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = nsView.documentView as? NSTextView else { return }
        if textView.string != text {
            textView.string = text
            context.coordinator.updateHeight(textView)
        }
        if context.coordinator.lastFocusRequest != focusRequest {
            context.coordinator.lastFocusRequest = focusRequest
            DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ChatInputField
        weak var textView: NSTextView?
        var lastFocusRequest = -1

        init(_ parent: ChatInputField) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            updateHeight(textView)
        }

        func updateHeight(_ textView: NSTextView) {
            guard let layoutManager = textView.layoutManager, let container = textView.textContainer else { return }
            layoutManager.ensureLayout(for: container)
            let used = layoutManager.usedRect(for: container).height + textView.textContainerInset.height * 2
            let lineHeight = layoutManager.defaultLineHeight(for: textView.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize))
            let newHeight = min(max(used, lineHeight + 4), lineHeight * 8 + 4)
            if abs(newHeight - parent.height) > 0.5 {
                DispatchQueue.main.async { self.parent.height = newHeight }
            }
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            let isReturnKey = NSApp.currentEvent.map { $0.keyCode == 36 || $0.keyCode == 76 } ?? false
            // ⌘Return has no key binding, so it arrives as `noop:`.
            if commandSelector == NSSelectorFromString("noop:"), isReturnKey, flags.contains(.command) {
                parent.onSubmit()
                return true
            }
            guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
            let wantsSend: Bool
            if parent.sendWithEnter {
                wantsSend = !flags.contains(.shift) && !flags.contains(.option)
            } else {
                wantsSend = flags.contains(.command)
            }
            if wantsSend {
                parent.onSubmit()
                return true
            }
            textView.insertNewlineIgnoringFieldEditor(nil)
            return true
        }
    }
}
#endif
