import Foundation

enum XcircuiteDatabaseMountTokenValidator {
    static let maximumUTF8Bytes = 128

    static func validate(
        _ value: String,
        field: String
    ) throws(XcircuiteDatabaseMountManifestError) {
        guard !value.isEmpty else {
            throw .emptyToken(field: field)
        }
        guard value.utf8.count <= maximumUTF8Bytes else {
            throw .tokenTooLong(
                field: field,
                maximumUTF8Bytes: maximumUTF8Bytes,
                actualUTF8Bytes: value.utf8.count
            )
        }

        let allowed = CharacterSet.alphanumerics.union(
            CharacterSet(charactersIn: "._-")
        )
        guard let first = value.unicodeScalars.first,
              first.value <= 0x7F,
              CharacterSet.alphanumerics.contains(first),
              value.unicodeScalars.allSatisfy({
                  $0.value <= 0x7F && allowed.contains($0)
              }) else {
            throw .invalidToken(field: field, value: value)
        }
    }
}
