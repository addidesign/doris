import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            header
            // The signature: a thin line in the theme's gradient under the header.
            Theme.gradient
                .frame(height: 2)
                .opacity(0.9)

            HStack(spacing: 0) {
                if !state.focusMode {
                    if state.showSidebar {
                        LibrarySidebar()
                            .frame(width: state.sidebarWidth)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                        ResizeHandle(width: $state.sidebarWidth,
                                     range: AppState.sidebarWidthRange,
                                     standardWidth: AppState.defaultSidebarWidth,
                                     collapseBelow: 110,
                                     onCollapse: {
                                         withAnimation(.easeInOut(duration: 0.15)) { state.showSidebar = false }
                                     },
                                     help: "Drag to resize the sidebar. Double-click for the standard width; drag it very narrow to collapse it.")
                    } else {
                        SidebarRail()
                            .transition(.opacity)
                        Theme.hairline.frame(width: 1)
                    }
                }
                MainArea()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 300, minHeight: 320)
        .background(Theme.sidebar)
        .tint(Theme.accent)
        .fontDesign(.rounded)
        .modifier(DeleteConfirmation())
        .sheet(item: $state.editRequest) { request in
            EditSheet(request: request)
                .environmentObject(store)
                .environmentObject(state)
        }
        .onAppear(perform: validateFilter)
        .onChange(of: store.folders) { _ in validateFilter() }
        .onChange(of: store.tags) { _ in validateFilter() }
        .onChange(of: state.filter) { _ in
            closeNoteIfHidden()
            revealSelectedFolder()
        }
        .onChange(of: state.kindFilter) { _ in closeNoteIfHidden() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { state.showSidebar.toggle() }
            } label: {
                Image(systemName: "sidebar.left")
                    .foregroundStyle(state.showSidebar ? Theme.accent : .secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(state.showSidebar ? "Collapse the sidebar (⌃⌘S)" : "Expand the sidebar (⌃⌘S)")
            .opacity(state.focusMode ? 0 : 1)
            .disabled(state.focusMode)

            Label {
                Text(store.title(for: state.filter))
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            } icon: {
                Image(systemName: filterSymbol)
                    .foregroundStyle(filterColor)
            }

            Spacer(minLength: 4)

            if !state.focusMode {
                SearchField(prompt: state.filter == .bin ? "Search Bin" : "Search", text: $state.search)
                    .frame(maxWidth: 160)

                if state.filter != .bin {
                    ViewModeToggle()
                }

                ViewOptionsMenu()
                    .disabled(state.filter == .bin)
            }

            DockButtons()

            Button {
                NSApp.sendAction(#selector(AppDelegate.showThemes), to: nil, from: nil)
            } label: {
                Image(systemName: "paintpalette")
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Themes (⌥⌘T)")

            Button {
                state.alwaysOnTop.toggle()
            } label: {
                Image(systemName: state.alwaysOnTop ? "pin.fill" : "pin")
                    .foregroundStyle(state.alwaysOnTop ? Theme.accent : .secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(state.alwaysOnTop ? "Floating above other windows (click to turn off)" : "Keep this window above other windows")

            // Larger than the other header buttons, so it's easy to hit.
            Button {
                state.miniMode = true
            } label: {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Theme.gradientDiagonal, in: RoundedRectangle(cornerRadius: 8))
                    .shadow(color: Theme.accent.opacity(0.35), radius: 4, y: 1)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Shrink to a small icon in the top-right corner of the screen (⇧⌘M). Click the icon to come back.")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Theme.chrome)
    }

    private var filterSymbol: String {
        switch state.filter {
        case .all: return "tray.full"
        case .unfiled: return "tray"
        case .folder: return "folder"
        case .tag: return "tag.fill"
        case .bin: return "trash"
        }
    }

    private var filterColor: Color {
        if case .tag(let id) = state.filter, let tag = store.tag(id) { return tag.color.color }
        return Theme.accent
    }

    /// If the selected folder or label is gone, fall back to All.
    private func validateFilter() {
        switch state.filter {
        case .folder(let id) where store.folder(id) == nil: state.filter = .all
        case .tag(let id) where store.tag(id) == nil: state.filter = .all
        default: break
        }
    }

    /// When a folder is picked (e.g. from the icon strip), open its parents so it's visible in the sidebar.
    private func revealSelectedFolder() {
        guard case .folder(let id) = state.filter else { return }
        var parent = store.folder(id)?.parentID
        var seen = Set<UUID>()
        while let p = parent, !seen.contains(p) {
            seen.insert(p)
            state.collapsedFolders.remove(p)
            parent = store.folder(p)?.parentID
        }
    }

    /// Close the open note when the sidebar or Show setting no longer includes it.
    private func closeNoteIfHidden() {
        guard let id = state.openNoteID else { return }
        if state.kindFilter == .todos {
            state.openNoteID = nil
            return
        }
        let visible = store.filtered(store.notes, by: state.filter).contains { $0.id == id }
        if !visible { state.openNoteID = nil }
    }
}

/// The header's search box: a raised rounded field that glows while you type in it.
struct SearchField: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(focused ? Theme.accent : .secondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear the search")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .modifier(ThemedFieldBackground(focused: focused, cornerRadius: 7))
    }
}

/// Group-by and Show choices.
struct ViewOptionsMenu: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Menu {
            Picker("Show", selection: $state.kindFilter) {
                ForEach(KindFilter.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            Divider()
            Picker("Group By", selection: $state.grouping) {
                ForEach(Grouping.allCases, id: \.self) { Text("Group by \($0.title)").tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: state.kindFilter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Show to-dos, notes or both, and how to group them")
    }
}
