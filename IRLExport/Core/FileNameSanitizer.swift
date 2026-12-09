import Foundation

/// Validates user-entered project names and turns them into safe file names.
enum FileNameSanitizer {
    static let maximumNameLength = 60
    static let fallbackName = "Scan"

    enum ValidationError: LocalizedError, Equatable {
        case empty
        case tooLong(limit: Int)

        var errorDescription: String? {
            switch self {
            case .empty: return "Enter a name for the object."
            case .tooLong(let limit): return "Names can be at most \(limit) characters."
            }
        }
    }

    /// Trims whitespace and collapses internal runs of whitespace. Throws if the result is unusable.
    static func validatedDisplayName(_ raw: String) throws -> String {
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !collapsed.isEmpty else { throw ValidationError.empty }
        guard collapsed.count <= maximumNameLength else {
            throw ValidationError.tooLong(limit: maximumNameLength)
        }
        return collapsed
    }

    /// Produces a file-system and game-engine friendly base name (no extension).
    /// Keeps letters, digits, `-` and `_`; everything else becomes `_`.
    static func fileBaseName(for displayName: String) -> String {
        var result = ""
        var lastWasSeparator = false
        for scalar in displayName.unicodeScalars {
            let isAllowed = CharacterSet.alphanumerics.contains(scalar) && scalar.isASCII
                || scalar == "-" || scalar == "_"
            if isAllowed {
                result.unicodeScalars.append(scalar)
                lastWasSeparator = false
            } else if !lastWasSeparator && !result.isEmpty {
                result.append("_")
                lastWasSeparator = true
            }
        }
        while result.hasSuffix("_") { result.removeLast() }
        if result.count > maximumNameLength {
            result = String(result.prefix(maximumNameLength))
        }
        return result.isEmpty ? fallbackName : result
    }
}
