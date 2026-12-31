import AppKit
import CadenceMac

/// An invisible layer over the menu bar icon that accepts audio files. Clicks
/// pass through it to the icon.
final class FileDropTarget: NSView {
    private let onDrop: @MainActor ([URL]) -> Void

    init(over button: NSStatusBarButton, onDrop: @escaping @MainActor ([URL]) -> Void) {
        self.onDrop = onDrop
        super.init(frame: button.bounds)
        autoresizingMask = [.width, .height]
        registerForDraggedTypes([.fileURL])
        button.addSubview(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not made from a file") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard !audioFiles(sender).isEmpty else { return [] }
        (superview as? NSStatusBarButton)?.highlight(true)
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { unhighlight() }
    override func draggingEnded(_ sender: any NSDraggingInfo) { unhighlight() }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let files = audioFiles(sender)
        guard !files.isEmpty else { return false }
        onDrop(files)
        return true
    }

    private func unhighlight() { (superview as? NSStatusBarButton)?.highlight(false) }

    /// Empty unless every dragged file is one Cadence can read.
    private func audioFiles(_ sender: any NSDraggingInfo) -> [URL] {
        let files =
            sender.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        return files.allSatisfy(AudioFileImport.accepts) ? files : []
    }
}
