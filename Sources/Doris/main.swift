import AppKit

// Match macOS's own controls to the theme before AppKit reads its settings (see ThemeManager).
ThemeManager.shared.applySystemAccent()

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
