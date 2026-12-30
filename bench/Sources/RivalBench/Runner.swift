import BenchCore
import Foundation

/// One clip: press the key, play the sound, let go, wait for text, read it back.
///
/// A clip that fails is still a clip that was measured, so it comes back as a
/// run with its reason and no time. Nothing is dropped.
struct Runner {
    let app: RivalAppSettings
    let clipsFolder: URL
    let timeoutSeconds: Double
    let target: TargetApp
    let player: LoopbackPlayer
    let field: TextField
    private let key: DictationKey

    init(
        app: RivalAppSettings, clipsFolder: URL, timeoutSeconds: Double, target: TargetApp, player: LoopbackPlayer,
        field: TextField
    ) {
        self.app = app
        self.clipsFolder = clipsFolder
        self.timeoutSeconds = timeoutSeconds
        self.target = target
        self.player = player
        self.field = field
        key = DictationKey(hotkey: app.hotkey)
    }

    func run(_ clip: RivalClip) -> RivalRun {
        let sound = RivalManifest.file(for: clip, in: clipsFolder)
        func failed(_ reason: String, heard: String = "", ms: Double? = nil, memory: RivalMemorySummary? = nil)
            -> RivalRun
        {
            RivalRun(
                clip: clip.id, reference: clip.reference, heard: heard, latencyMs: ms, memory: memory, failure: reason)
        }

        guard target.isFrontmost else {
            return failed("\(target.name) was not in front, so the text would have gone elsewhere")
        }
        guard let before = field.text() else {
            return failed("no text field could be read in \(target.name). Click into one and try again")
        }

        do {
            if app.style == .toggle {
                try key.tap()
            } else {
                try key.press()
            }
        } catch let error {
            return failed("the hotkey could not be pressed: \(error)")
        }

        // Memory is read from the moment the key goes down, so the app's own
        // startup cost is part of the figure.
        let sampler = TargetMemorySampler(pid: target.pid)
        // A person takes a moment between pressing the key and speaking, and so
        // does the app between the key and opening its microphone.
        usleep(120_000)

        do {
            try player.play(sound)
        } catch let error {
            _ = try? key.release()
            return failed("the sound could not be played: \(error)", memory: sampler.stop())
        }

        // The clock starts as the key is let go, which is what the person waits
        // from. A toggle app is stopped by the same press that ends the wait.
        let letGo = Clock.now
        do {
            switch app.style {
            case .hold: try key.release()
            case .toggle: try key.tap()
            }
        } catch let error {
            return failed("the hotkey could not be released: \(error)", memory: sampler.stop())
        }

        guard let change = field.waitForChange(from: before, within: timeoutSeconds) else {
            return failed(
                "no text within \(String(format: "%.0f", timeoutSeconds)) s", memory: sampler.stop())
        }

        let latencyMs = Double(change.at - letGo) / 1_000_000
        let memory = sampler.stop()
        let heard = InsertedText.between(before: before, after: change.text)
        guard !heard.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return failed("the field changed but held no new text", ms: latencyMs, memory: memory)
        }
        return RivalRun(
            clip: clip.id, reference: clip.reference, heard: heard, latencyMs: latencyMs, memory: memory, failure: nil)
    }
}
