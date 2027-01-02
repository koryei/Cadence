import AppKit
import SwiftUI

/// Shows and hides the small floating pill. It exists only while visible.
@MainActor
final class Pill {
    private static let fadeTime = 0.16
    /// The Mac's own microphone is ready sooner, so there the pill never shows the words.
    private static let slowStartTime = Duration.milliseconds(250)
    /// Larger than the pill, so that it can change size without moving a window.
    private static let panelSize = NSSize(width: 460, height: 96)

    private let model = PillModel()
    private var panel: NSPanel?
    private var hiding: Task<Void, Never>?
    private var slowStart: Task<Void, Never>?

    /// The key is down, but it is too early to speak.
    func showPreparing() {
        guard model.phase != .preparing || panel == nil || hiding != nil else { return }
        model.clearLevels()
        model.isSlowToStart = false
        show(.preparing)
        slowStart?.cancel()
        slowStart = Task { [weak self] in
            try? await Task.sleep(for: Self.slowStartTime)
            guard !Task.isCancelled else { return }
            self?.model.isSlowToStart = true
        }
    }

    func showListening(level: Float, isHandsFree: Bool) {
        if model.phase != .listening || panel == nil { model.clearLevels() }
        model.isHandsFree = isHandsFree
        model.add(level: level)
        show(.listening)
    }

    func showProcessing() { show(.processing) }

    func show(_ message: PillMessage) {
        show(.message(message))
        announce(message.spoken)
        hide(after: message.duration)
    }

    func update(_ change: (PillModel) -> Void) { change(model) }

    func hide() { if panel != nil { hide(after: .zero) } }

    private func show(_ phase: PillModel.Phase) {
        let wasHiding = hiding != nil
        hiding?.cancel()
        hiding = nil
        if model.phase != phase { model.phase = phase }
        if let panel {
            // Replaces a fade that is still running. Levels arrive many times a
            // second, so do nothing in the usual case.
            if wasHiding { Self.setOpacity(1, of: panel, over: 0) }
        } else {
            let panel = makePanel()
            self.panel = panel
            // No entrance animation: it is seen many times a day, and it should
            // answer the key at once.
            panel.orderFrontRegardless()
        }
    }

    private func hide(after delay: Duration) {
        hiding?.cancel()
        hiding = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let panel = self?.panel else { return }
            Self.setOpacity(0, of: panel, over: Self.fadeTime)
            try? await Task.sleep(for: .seconds(Self.fadeTime))
            guard !Task.isCancelled else { return }
            panel.close()
            self?.panel = nil
        }
    }

    private static func setOpacity(_ opacity: Double, of panel: NSPanel, over duration: Double) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            panel.animator().alphaValue = opacity
        }
    }

    private func makePanel() -> NSPanel {
        let panel = PassivePanel(
            contentRect: NSRect(origin: .zero, size: Self.panelSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.contentView = NSHostingView(rootView: PillView(model: model))
        // "Main" is the screen with the keyboard, not the one with the menu bar.
        if let area = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(
                NSPoint(x: area.midX - Self.panelSize.width / 2, y: area.minY + 8))
        }
        return panel
    }

    /// Only results are spoken. Saying "Listening" aloud would end up in the
    /// recording.
    private func announce(_ text: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [
                .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
    }
}

/// Never takes the keyboard away from the app the user is typing in.
private final class PassivePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
