import AppKit
import CadenceCore
import Testing

@_spi(Benchmark) @testable import CadenceMac

struct SpeechConverterTests {
    /// Recorded in pieces, as a microphone delivers it.
    @Test(arguments: [16_000.0, 24_000, 44_100, 48_000, 96_000])
    func nothingIsLostAtTheEnd(sampleRate: Double) throws {
        let converter = try SpeechConverter(sampleRate: sampleRate)
        let count = Int(sampleRate)
        // Quiet, then loud for the last 20 ms only.
        let samples = (0..<count).map { index -> Float in
            index < count - count / 50 ? 0 : sin(Float(index) * 2 * .pi * 440 / Float(sampleRate)) / 2
        }
        var result: [Int16] = []
        for start in stride(from: 0, to: count, by: 1_337) {
            result += try converter.convert(Array(samples[start..<min(start + 1_337, count)]))
        }
        let beforeEnd = result.count
        result += try converter.finish()
        #expect(abs(result.count - AudioFormat.sampleRate) <= 32, "before the end: \(beforeEnd)")
        let ending = result.suffix(200).map { abs(Int($0)) }.max() ?? 0
        #expect(ending > 8_000)
    }

    /// Cadence knows a microphone that is still starting by its perfect silence. So
    /// converting must not add sound to that, nor swallow a room too quiet to hear.
    @Test(arguments: [16_000.0, 24_000, 44_100, 48_000])
    func perfectSilenceStaysPerfectAndFaintSoundIsKept(sampleRate: Double) throws {
        let silent = try SpeechConverter(sampleRate: sampleRate)
        let silence = try silent.convert([Float](repeating: 0, count: Int(sampleRate)))
        #expect(!silence.isEmpty && silence.allSatisfy { $0 == 0 })

        let faint = try SpeechConverter(sampleRate: sampleRate)
        // Two steps of a 16-bit sample: about -87 dB.
        let hum = (0..<Int(sampleRate)).map {
            sin(Float($0) * 2 * .pi * 200 / Float(sampleRate)) * 2 / 32_768
        }
        #expect(try faint.convert(hum).contains { $0 != 0 })
    }
}

struct SystemPasteboardTests {
    @Test func everyItemAndFormatSurvives() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let access = SystemPasteboard(pasteboard: pasteboard)
        let contents = PasteboardContents(items: [
            [
                .init(type: "public.html", data: Data("<b>one</b>".utf8)),
                .init(type: "public.utf8-plain-text", data: Data("one".utf8)),
            ],
            [.init(type: "com.example.private", data: Data([0, 255, 7]))],
        ])
        access.write(contents)

        var swap = PasteboardSwap()
        let original = swap.original(on: access)
        let offer = OfferedText("Hello")
        let loan = swap.place(offer, keeping: original, on: access)
        #expect(offer.takenAt == nil, "something read the text before it was asked for")
        #expect(pasteboard.string(forType: .string) == "Hello")
        #expect(offer.takenAt != nil)
        let types = pasteboard.types?.map(\.rawValue) ?? []
        #expect(SystemPasteboard.privacyMarks.allSatisfy(types.contains))
        swap.giveBack(loan, on: access)

        // macOS adds formats of its own, so look for ours.
        let restored = access.read()
        try #require(restored.items.count == 2)
        for (item, expected) in zip(restored.items, contents.items) {
            #expect(expected.allSatisfy(item.contains))
        }
        #expect(!(pasteboard.types ?? []).contains(.init(SystemPasteboard.privacyMarks[0])))
    }
}

struct AppFolderTests {
    @Test func onlyOneCopyOfCadenceMayUseTheFolder() throws {
        let scratch = try ScratchFolder()
        let folder = try AppFolder(url: scratch.url)
        try folder.claim()
        #expect(throws: AppFolder.Failure.self) { try folder.claim() }
    }
}
