import Foundation

/// Past dictations, in one private folder on this Mac.
///
/// Each dictation has its own files, so damage to one cannot affect another:
///
/// - `ID.json` is the entry, always replaced as a whole.
/// - `ID.wav` is the recording. It is there from the first moment of a
///   dictation and is deleted only once a complete transcript is on disk. A
///   recording without an entry therefore means Cadence stopped unexpectedly.
/// - `ID.draft` is a temporary copy of the recording for the engine, and
///   `ID.NUMBER.draft` one phrase of it in Live Stream Mode.
public actor HistoryStore {
    /// Thirty days is long enough to go back for something from last month, and
    /// short enough that years of private speech do not quietly pile up.
    /// Recordings whose transcription failed never expire: the user wanted those
    /// words and has not received them. They stay until deleted or retried.
    public static let defaultRetention: TimeInterval = 30 * 24 * 60 * 60

    private let directory: URL
    private let retention: TimeInterval
    private let clock: any DictationClock
    private var lastExpiry: Date

    /// Opens the folder and recovers anything a crash left behind. Call this
    /// once at launch, before the first dictation.
    public init(
        directory: URL, clock: any DictationClock = SystemClock(),
        retention: TimeInterval = HistoryStore.defaultRetention
    ) throws {
        self.directory = directory
        self.clock = clock
        self.retention = retention
        lastExpiry = clock.date
        try PrivateFiles.createDirectory(directory)
        let folder = Folder(url: directory)
        folder.recover()
        folder.removeExpired(before: clock.date.addingTimeInterval(-retention))
    }

    // MARK: - For the history screen

    /// All readable entries, newest first.
    public func entries() -> [HistoryEntry] {
        folder.files(withExtension: "json")
            .compactMap { try? folder.readEntry($0) }
            .sorted { $0.date > $1.date }
    }

    /// Entries containing the phrase, ignoring capitals and accents.
    public func search(_ phrase: String) -> [HistoryEntry] {
        let phrase = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phrase.isEmpty else { return entries() }
        return entries().filter { entry in
            [entry.text, entry.originalText].contains { text in
                text?.range(of: phrase, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    /// Files that could not be read, so the interface can mention them instead
    /// of letting entries vanish without a word.
    public func unreadableFiles() -> [URL] {
        folder.files(withExtension: "damaged")
            + folder.files(withExtension: "json").filter { (try? folder.readEntry($0)) == nil }
    }

    public func entry(_ id: UUID) -> HistoryEntry? {
        try? folder.readEntry(folder.entryURL(id))
    }

    /// The recording, if it is still kept. Its presence means a retry is possible.
    public func recording(_ id: UUID) -> URL? {
        let url = folder.recordingURL(id)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Deletes an entry and its recording for good.
    public func delete(_ id: UUID) throws {
        // The recording goes first. In the other order, a crash in between would
        // bring the deleted dictation back at the next launch.
        try folder.remove(folder.recordingURL(id))
        try folder.remove(folder.entryURL(id))
    }

    // MARK: - For the dictation session

    /// Returns only when the entry is safely on disk.
    func save(_ entry: HistoryEntry) throws { try folder.write(entry) }

    /// Changes an entry, unless the user has deleted it in the meantime.
    func update(_ entry: HistoryEntry) throws {
        guard FileManager.default.fileExists(atPath: folder.entryURL(entry.id).path) else { return }
        try folder.write(entry)
    }

    /// Deletes a recording that is no longer needed. Checks what is really on
    /// disk rather than trusting the caller, since this cannot be undone.
    func deleteRecordingIfTranscribed(_ id: UUID) {
        guard let entry = entry(id), !entry.needsRecording else { return }
        try? folder.remove(folder.recordingURL(id))
    }

    /// Cadence can run for months, so expiry cannot rely on launches alone.
    func removeExpiredDaily() {
        guard clock.date.timeIntervalSince(lastExpiry) >= 24 * 60 * 60 else { return }
        lastExpiry = clock.date
        folder.removeExpired(before: clock.date.addingTimeInterval(-retention))
    }

    nonisolated func newRecordingURL(_ id: UUID) -> URL {
        Folder(url: directory).recordingURL(id)
    }

    /// Where a dropped audio file is converted to before it is transcribed. It
    /// is a copy of the person's own file, so a leftover is deleted at launch.
    public nonisolated func newImportURL() -> URL {
        Folder(url: directory).file(UUID(), "import")
    }

    nonisolated func draftURL(_ id: UUID) -> URL {
        Folder(url: directory).file(id, "draft")
    }

    nonisolated func phraseURL(_ id: UUID, number: Int) -> URL {
        directory.appendingPathComponent("\(id.uuidString).\(number).draft")
    }

    private var folder: Folder { Folder(url: directory) }
}

/// The files behind the store.
private struct Folder {
    let url: URL

    func file(_ id: UUID, _ type: String) -> URL {
        url.appendingPathComponent(id.uuidString).appendingPathExtension(type)
    }
    func entryURL(_ id: UUID) -> URL { file(id, "json") }
    func recordingURL(_ id: UUID) -> URL { file(id, "wav") }

    func files(withExtension type: String) -> [URL] {
        let all = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: nil)
        return (all ?? []).filter { $0.pathExtension == type }
    }

    func readEntry(_ url: URL) throws -> HistoryEntry {
        try JSONDecoder().decode(HistoryEntry.self, from: Data(contentsOf: url))
    }

    func write(_ entry: HistoryEntry) throws {
        try PrivateFiles.writeAtomically(JSONEncoder().encode(entry), to: entryURL(entry.id))
    }

    func remove(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    /// A problem with one file never stops the others from being recovered.
    func recover() {
        // Drafts, imports and half-written entries are copies of something still here.
        for leftover in files(withExtension: "draft") + files(withExtension: "tmp")
            + files(withExtension: "import")
        {
            try? remove(leftover)
        }
        for recording in files(withExtension: "wav") {
            guard let id = UUID(uuidString: recording.deletingPathExtension().lastPathComponent)
            else { continue }
            if let entry = try? readEntry(entryURL(id)) {
                // Cadence stopped between saving the text and deleting the audio.
                if !entry.needsRecording { try? remove(recording) }
            } else {
                try? recoverRecording(recording, id: id)
            }
        }
    }

    private func recoverRecording(_ recording: URL, id: UUID) throws {
        let date = modificationDate(recording) ?? Date()
        let sampleCount = try RecordingFile.repair(recording)
        guard sampleCount > 0 else { return try remove(recording) }

        // Set a damaged entry aside instead of overwriting it.
        let damaged = entryURL(id)
        if FileManager.default.fileExists(atPath: damaged.path) {
            try FileManager.default.moveItem(at: damaged, to: file(id, "damaged"))
        }
        var entry = HistoryEntry(
            id: id, date: date, duration: AudioFormat.seconds(sampleCount),
            outcome: .notTranscribed)
        entry.detail = "Cadence closed before this recording was saved as text."
        try write(entry)
    }

    func removeExpired(before limit: Date) {
        for url in files(withExtension: "json") {
            guard let entry = try? readEntry(url) else {
                removeIfOld(url, before: limit)
                continue
            }
            guard entry.date < limit, entry.outcome != .notTranscribed else { continue }
            try? remove(recordingURL(entry.id))
            try? remove(url)
        }
        for url in files(withExtension: "damaged") { removeIfOld(url, before: limit) }
    }

    /// Unreadable files hold private text too, so they do not stay forever.
    private func removeIfOld(_ url: URL, before limit: Date) {
        if let date = modificationDate(url), date < limit { try? remove(url) }
    }

    private func modificationDate(_ url: URL) -> Date? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.modificationDate] as? Date
    }
}
