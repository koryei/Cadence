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

    /// Default mode: OpenAI's large-v3-turbo with 8-bit weights, converted by the
    /// whisper.cpp project.
    public static let standard = SpeechModel(
        fileName: "ggml-large-v3-turbo-q8_0.bin",
        address: address(of: "ggml-large-v3-turbo-q8_0.bin"),
        checksum: "317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1",
        size: 874_188_075, preparedSize: 1_160_000_000)

    /// Ultra Fast mode: OpenAI's English "base" model. Versions up to 1.0.5 downloaded the
    /// same file, so somebody who updates has it already.
    public static let ultraFast = SpeechModel(
        fileName: "ggml-base.en.bin",
        address: address(of: "ggml-base.en.bin"),
        checksum: "a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002",
        size: 147_964_211, preparedSize: 200_000_000)

    public static func of(_ mode: DictationMode) -> SpeechModel {
        switch mode {
        case .standard: .standard
        case .ultraFast: .ultraFast
        }
    }

    /// A fixed version, so that the file behind the address cannot change.
    private static func address(of fileName: String) -> URL {
        URL(
            string:
                "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/"
        )!.appendingPathComponent(fileName)
    }
}
