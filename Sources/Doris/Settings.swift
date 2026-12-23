import SwiftUI

// MARK: - Window

enum SettingsTab: String, CaseIterable {
    case general, appearance, ai

    var title: String {
        switch self {
        case .general: return "General"
        case .appearance: return "Appearance"
        case .ai: return "AI"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "paintpalette"
        case .ai: return "sparkles"
        }
    }
}

/// Doris → Settings… (⌘,): general options, themes, and the Claude and ChatGPT connections.
final class SettingsController: NSObject, NSWindowDelegate {
    static let shared = SettingsController()
    static let tabKey = "settingsTab"
    private var window: NSWindow?

    func show(tab: SettingsTab? = nil) {
        if let tab { UserDefaults.standard.set(tab.rawValue, forKey: Self.tabKey) }
        let window = self.window ?? makeWindow()
        self.window = window
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Doris Settings"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 480, height: 420)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = NSHostingView(rootView: ThemedRoot { SettingsView() })
        window.setFrameAutosaveName("DorisSettings")
        return window
    }
}

struct SettingsView: View {
    @AppStorage(SettingsController.tabKey) private var tabID = SettingsTab.general.rawValue
    private var tab: SettingsTab { SettingsTab(rawValue: tabID) ?? .general }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(SettingsTab.allCases, id: \.self) { item in
                    Button {
                        tabID = item.rawValue
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: item.symbol).font(.system(size: 16))
                            Text(item.title).font(.system(size: 11, weight: .medium))
                        }
                        .frame(width: 84, height: 46)
                        .foregroundStyle(item == tab ? Theme.accent : .secondary)
                        .background(item == tab ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 30)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(Theme.chrome)
            Theme.gradient.frame(height: 2)

            switch tab {
            case .general: GeneralSettings()
            case .appearance: ThemePickerView()
            case .ai: AISettings()
            }
        }
        .background(Theme.list)
    }
}

// MARK: - General

struct GeneralSettings: View {
    @AppStorage(AppSettings.noteFontSizeKey) private var fontSize = AppSettings.defaultNoteFontSize
    @AppStorage(AppSettings.defaultLayoutKey) private var layout = "list"
    @AppStorage("showCompleted") private var showCompleted = true
    @State private var spellCheck = Spelling.checkWhileTyping
    @State private var autoCorrect = Spelling.correctAutomatically

    var body: some View {
        Form {
            Section("Notes") {
                HStack {
                    Text("Text size")
                    Slider(value: $fontSize, in: 12...20, step: 1)
                    Text("\(Int(fontSize)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .trailing)
                }
                Text("The quick brown fox jumps over the lazy dog.")
                    .font(.system(size: fontSize))
                    .foregroundStyle(.secondary)
                Button("Reset to 14 pt") { fontSize = AppSettings.defaultNoteFontSize }
                    .disabled(fontSize == AppSettings.defaultNoteFontSize)
            }
            Section("Folders and labels") {
                Picker("Open as", selection: $layout) {
                    Text("List").tag("list")
                    Text("Board").tag("board")
                }
                .pickerStyle(.segmented)
                Text("How a folder or label shows when you haven't switched it yourself. The switch at the top of the window still changes each one.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Show completed to-dos in lists", isOn: $showCompleted)
            }
            Section("Spelling") {
                Toggle("Check spelling while typing", isOn: $spellCheck)
                    .onChange(of: spellCheck) { Spelling.checkWhileTyping = $0 }
                Toggle("Correct spelling automatically", isOn: $autoCorrect)
                    .onChange(of: autoCorrect) { Spelling.correctAutomatically = $0 }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

// MARK: - AI

struct AISettings: View {
    @AppStorage(AppSettings.aiProviderKey) private var providerID = ""

    var body: some View {
        Form {
            Section {
                Picker("Chat with", selection: $providerID) {
                    Text("Off").tag("")
                    ForEach(AIProvider.allCases) { Text($0.name).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Text("Open a note and click ✦ (or press ⇧⌘J) to chat about it or ask for changes. The note's text and your messages are sent to the provider you choose here; keys stay in your Mac's keychain.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(AIProvider.allCases) { provider in
                ProviderSettings(provider: provider, active: providerID == provider.rawValue)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

/// One provider's key and model, with a button that checks the key by listing its models.
struct ProviderSettings: View {
    let provider: AIProvider
    let active: Bool
    @ObservedObject private var keys = AIKeys.shared
    @AppStorage private var model: String
    @State private var keyDraft = ""
    @State private var editingKey = false
    @State private var models: [String] = []
    @State private var status: String?
    @State private var statusIsError = false
    @State private var checking = false

    init(provider: AIProvider, active: Bool) {
        self.provider = provider
        self.active = active
        _model = AppStorage(wrappedValue: "", provider.modelKey)
    }

    var body: some View {
        Section {
            if keys.hasKey(provider) && !editingKey {
                LabeledContent("API key") {
                    HStack {
                        Text("Saved in keychain").foregroundStyle(.secondary)
                        Button("Change…") { keyDraft = ""; editingKey = true }
                        Button("Remove", role: .destructive) {
                            _ = keys.set("", for: provider)
                            status = nil
                            models = []
                        }
                    }
                }
            } else {
                LabeledContent("API key") {
                    HStack {
                        SecureField(provider.keyPlaceholder, text: $keyDraft)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(saveKey)
                        Button("Save", action: saveKey)
                            .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                        if editingKey {
                            Button("Cancel") { editingKey = false }
                        }
                    }
                }
                Link("Get a \(provider.company) API key ↗", destination: provider.keyPage)
                    .font(.caption)
                if provider == .openai {
                    Text("This needs an OpenAI API key with credit. A ChatGPT Plus or Pro subscription doesn't include API access.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            LabeledContent("Model") {
                HStack {
                    TextField(provider.defaultModel, text: $model)
                        .textFieldStyle(.roundedBorder)
                    if !models.isEmpty {
                        Menu {
                            ForEach(models, id: \.self) { id in
                                Button(id) { model = id }
                            }
                        } label: {
                            Image(systemName: "chevron.up.chevron.down")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("Choose from the models your key can use")
                    }
                }
            }

            HStack {
                Button {
                    Task { await check() }
                } label: {
                    if checking { ProgressView().controlSize(.small) } else { Text("Test Connection") }
                }
                .disabled(!keys.hasKey(provider) || checking)
                if let status {
                    Label(status, systemImage: statusIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(statusIsError ? .orange : .green)
                        .lineLimit(3)
                }
            }
        } header: {
            HStack {
                Text(provider.name)
                Text("by \(provider.company)").foregroundStyle(.secondary)
                if active {
                    Text("In use")
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .foregroundStyle(Theme.accent)
                        .background(Theme.accent.opacity(0.15), in: Capsule())
                }
            }
        }
    }

    private func saveKey() {
        let value = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        if keys.set(value, for: provider) {
            keyDraft = ""
            editingKey = false
            Task { await check() }
        } else {
            status = "Couldn't save the key to the keychain."
            statusIsError = true
        }
    }

    private func check() async {
        checking = true
        defer { checking = false }
        do {
            models = try await AIClient.models(provider: provider, key: keys.key(for: provider))
            let current = model.isEmpty ? provider.defaultModel : model
            statusIsError = false
            status = models.contains(current) || models.isEmpty
                ? "Connected."
                : "Connected, but \(current) isn't in your list of models. Pick one with the arrows."
            statusIsError = !(models.contains(current) || models.isEmpty)
        } catch {
            statusIsError = true
            status = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
