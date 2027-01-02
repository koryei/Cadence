import Foundation

/// A speech model Cadence can download, and what its file must be.
public struct SpeechModel: Sendable {
    let fileName: String
    let address: URL
    /// SHA-256 of the whole file.
    let checksum: String
    /// In bytes.
    public let size: Int
    /// Room for the prepared copy that the engine reads in place (`PreparedWeights`).
    let preparedSize: Int

    /// What everybody gets: OpenAI's large-v3-turbo with 8-bit weights, converted by the
    /// whisper.cpp project.
    public static let standard = SpeechModel(
        fileName: "ggml-large-v3-turbo-q8_0.bin",
        // A fixed version, so that the file behind the address cannot change.
        address: URL(
            string:
                "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo-q8_0.bin"
        )!,
        checksum: "317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1",
        size: 874_188_075, preparedSize: 1_160_000_000)

    /// The file name of OpenAI's English "base" model, which versions up to 1.0.5
    /// downloaded. It is no longer offered, only used while the new one is on its way.
    static let formerFileName = "ggml-base.en.bin"
}
