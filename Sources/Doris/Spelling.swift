import AppKit

/// Doris's spelling settings, shared by every place you type: notes, note titles, to-dos, cards,
/// the Quick Note and the search box. The Edit → Spelling and Grammar menu changes them, and
/// Doris remembers them between launches.
enum Spelling {
    static let changed = Notification.Name("DorisSpellingChanged")

    private static let checkKey = "spellCheckWhileTyping"
    private static let grammarKey = "grammarCheckWithSpelling"
    private static let correctKey = "correctSpellingAutomatically"

    private static var defaults: UserDefaults { .standard }

    /// Red underlines under misspelt words. On unless turned off.
    static var checkWhileTyping: Bool {
        get { defaults.object(forKey: checkKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: checkKey); notify() }
    }

    /// Green underlines for grammar. Off unless turned on.
    static var checkGrammar: Bool {
        get { defaults.object(forKey: grammarKey) as? Bool ?? false }
        set { defaults.set(newValue, forKey: grammarKey); notify() }
    }

    /// Fixes typos as you go. Follows the Mac's Keyboard setting until changed in Doris.
    static var correctAutomatically: Bool {
        get { defaults.object(forKey: correctKey) as? Bool ?? NSSpellChecker.isAutomaticSpellingCorrectionEnabled }
        set { defaults.set(newValue, forKey: correctKey); notify() }
    }

    static func apply(to textView: NSTextView) {
        if textView.isContinuousSpellCheckingEnabled != checkWhileTyping {
            textView.isContinuousSpellCheckingEnabled = checkWhileTyping
        }
        if textView.isGrammarCheckingEnabled != checkGrammar {
            textView.isGrammarCheckingEnabled = checkGrammar
        }
        if textView.isAutomaticSpellingCorrectionEnabled != correctAutomatically {
            textView.isAutomaticSpellingCorrectionEnabled = correctAutomatically
        }
        textView.isAutomaticTextReplacementEnabled = true   // the Mac's own text replacements
    }

    private static func notify() {
        NotificationCenter.default.post(name: changed, object: nil)
    }
}

/// A text view that uses Doris's spelling settings, and saves them when they're changed from the
/// Edit menu or the right-click menu, so every other text view follows.
class SpellingTextView: NSTextView {
    private var spellingObserver: NSObjectProtocol?

    func startFollowingSpellingSettings() {
        Spelling.apply(to: self)
        guard spellingObserver == nil else { return }
        spellingObserver = NotificationCenter.default.addObserver(forName: Spelling.changed, object: nil,
                                                                  queue: .main) { [weak self] _ in
            guard let self else { return }
            Spelling.apply(to: self)
        }
    }

    deinit {
        if let spellingObserver { NotificationCenter.default.removeObserver(spellingObserver) }
    }

    override func toggleContinuousSpellChecking(_ sender: Any?) {
        Spelling.checkWhileTyping.toggle()
    }

    override func toggleGrammarChecking(_ sender: Any?) {
        Spelling.checkGrammar.toggle()
    }

    override func toggleAutomaticSpellingCorrection(_ sender: Any?) {
        Spelling.correctAutomatically.toggle()
    }
}

/// The editor single-line fields use while you type in them (to-dos, cards, titles, labels,
/// search). macOS's standard one doesn't check spelling, so Doris hands the window this one.
final class SpellingFieldEditor: SpellingTextView {
    static let shared: SpellingFieldEditor = {
        let editor = SpellingFieldEditor()
        editor.isFieldEditor = true
        editor.isRichText = false       // fields hold plain text, like macOS's own field editor
        editor.importsGraphics = false
        editor.startFollowingSpellingSettings()
        return editor
    }()
}
