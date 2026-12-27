import Foundation

/// Model discovery reads the selector and display metadata.
public struct OmpModel: Identifiable, Hashable, Sendable, Decodable {
    public let provider: String
    public let kind: String
    public let selector: String
    public let name: String
    public var id: String { selector }

    private struct Record: Decodable {
        let model: OmpModel?
        init(from decoder: Decoder) {
            model = try? OmpModel(from: decoder)
        }
    }
    private struct Envelope: Decodable { let models: [Record] }

    public enum CatalogError: Error { case oversized, malformed }

    public static func parse(_ data: Data) throws -> [OmpModel] {
        guard data.count <= 8 * 1024 * 1024 else { throw CatalogError.oversized }
        let decoder = JSONDecoder()
        func decode(_ bytes: Data) -> [OmpModel]? {
            guard let envelope = try? decoder.decode(Envelope.self, from: bytes) else { return nil }
            var seen = Set<String>()
            return envelope.models.compactMap(\.model).filter {
                $0.kind == "chat" && AgentLaunch.isSelector($0.selector) && seen.insert($0.selector).inserted
            }
        }
        if let models = decode(data) { return models }
        // The CLI emits one-line JSON. Ignore login banners (including braces).
        for line in data.split(separator: 10) where line.contains(123) {
            if let models = decode(line) { return models }
        }
        throw CatalogError.malformed
    }
}
