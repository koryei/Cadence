import Foundation

/// A stand-in for the real cleanup module, which is written elsewhere. It
/// removes "um" and "uh" and tidies spaces, so this stage is timed but tiny.
public enum PlaceholderCleanup {
    public static func apply(to text: String) -> String {
        text
            .replacingOccurrences(of: #"\b(um|uh)\b[,.]?"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
