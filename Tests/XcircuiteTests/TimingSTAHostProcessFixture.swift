import CircuiteFoundationCrypto
import Foundation
import PDKCore
import Testing

enum TimingSTAHostProcessFixture {
    static func writeManifest(to root: URL, libraries: [String: String]) throws -> String {
        let resourceRoot = try #require(Bundle.module.resourceURL)
        let template = try PDKManifestCodec.decode(data: Data(contentsOf:
            resourceRoot.appending(path: "Fixtures/PDKKit/valid-pdk/pdk.json")))
        let sourceAsset = try #require(template.assets.first { $0.format == .liberty })
        let sourceCorner = try #require(template.corners.first)
        let sourceMapping = try #require(template.crossViewMappings.first { $0.view == .liberty })
        var manifest = template
        manifest.processID = "fixture-process"
        manifest.version = "1"
        manifest.assets = []
        manifest.corners = []
        manifest.crossViewMappings = []
        for cornerID in libraries.keys.sorted() {
            let path = try #require(libraries[cornerID])
            let data = try Data(contentsOf: root.appending(path: path))
            var asset = sourceAsset
            asset.assetID = "liberty-\(cornerID)"
            asset.path = path
            asset.cornerIDs = [cornerID]
            asset.sha256 = try SHA256ContentDigester().digest(data: data, using: .sha256).hexadecimalValue
            asset.byteCount = Int64(data.count)
            var corner = sourceCorner
            corner.cornerID = cornerID
            corner.assetIDs = [asset.assetID]
            corner.viewMappings = ["liberty": asset.assetID]
            var mapping = sourceMapping
            mapping.mappingID = "liberty-\(cornerID)-view"
            mapping.assetID = asset.assetID
            mapping.cornerIDs = [cornerID]
            manifest.assets.append(asset)
            manifest.corners.append(corner)
            manifest.crossViewMappings.append(mapping)
        }
        let bytes = try PDKManifestCodec.encode(manifest)
        try bytes.write(to: root.appending(path: "pdk.json"))
        return try SHA256ContentDigester().digest(data: bytes, using: .sha256).hexadecimalValue
    }
}
