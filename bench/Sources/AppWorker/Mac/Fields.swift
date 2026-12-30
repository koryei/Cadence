import AppKit
import BenchCore
import BenchKit
import CadenceCore
import CadenceMac

/// Starts the app part of the worker. Text fields need one.
@MainActor
func runWithWindow(_ options: WorkerOptions) {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let field: any BenchField
    switch options.route {
    case .none: field = NoField()
    case .own: field = OwnField(OwnWindow())
    case .accessibility, .paste:
        guard let target = options.target else { return answer(WorkerReply(problem: "--target is missing")) }
        // Never asks for the permission; it only checks.
        guard AXIsProcessTrusted() else {
            return answer(WorkerReply(problem: """
                this route needs Accessibility permission for the program that started the benchmark, \
                usually Terminal: System Settings > Privacy & Security > Accessibility
                """))
        }
        field = OtherProgramField(target: target)
    }
    Task.detached {
        await serve(options, field: field)
        exit(0)
    }
    app.run()
}

/// The benchmark's own text field. The text goes in with the same call Cadence
/// uses for its own windows. It never takes the keyboard from anyone.
@MainActor
final class OwnWindow {
    private let window = NSPanel(
        contentRect: NSRect(x: 40, y: 40, width: 420, height: 160), styleMask: [.titled, .nonactivatingPanel],
        backing: .buffered, defer: false)
    private let textView: NSTextView

    init() {
        window.title = "Cadence benchmark"
        textView = NSTextView(frame: window.contentLayoutRect)
        textView.autoresizingMask = [.width, .height]
        window.contentView = textView
        window.orderFrontRegardless()
    }

    func clear() { textView.string = "" }

    /// Nil if the field does not hold the text afterwards.
    func insert(_ text: String) -> Moment? {
        let before = textView.string
        textView.insertText(text, replacementRange: textView.selectedRange())
        // Draw now and hand the picture to macOS, instead of at some later time.
        window.displayIfNeeded()
        CATransaction.flush()
        return textView.string == before + text ? Clock.now : nil
    }
}

struct OwnField: BenchField {
    private let window: OwnWindow
    init(_ window: OwnWindow) { self.window = window }

    func clear() async { await window.clear() }
    func insert(_ text: String) async -> (result: InsertionResult, visibleAt: Moment?) {
        let visibleAt = await window.insert(text)
        return (visibleAt == nil ? .notInserted(.rejectedByApp) : .inserted, visibleAt)
    }
}

/// Cadence's real insertion code, aimed at the benchmark's InsertTarget. That
/// program reports when the text became visible, so PerfBench adds the moment.
struct OtherProgramField: BenchField {
    private let inserter = CursorInserter()
    private let target: pid_t
    init(target: pid_t) { self.target = target }

    func clear() async {}
    func insert(_ text: String) async -> (result: InsertionResult, visibleAt: Moment?) {
        // Cadence writes into whatever is in front. If that is not the
        // benchmark's window, the text would land in someone's document.
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target else {
            return (.notInserted(.noTextField), nil)
        }
        return (await inserter.insert(text), nil)
    }
}
