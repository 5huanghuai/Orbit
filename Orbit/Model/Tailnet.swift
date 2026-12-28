import Foundation
import Network
import Observation
import LocalAuthentication

enum TailnetError: LocalizedError {
    case format, offline, rejected, limited, unavailable, invalidGrant, noAccount, tooLarge, noCLI
    var errorDescription: String? {
        switch self {
        case .format: "The device list couldn’t be read. Check the Tailscale source and try again."
        case .offline: "Sign in to Tailscale on the source computer and reconnect it."
        case .rejected: "Tailscale refused access. Check your OAuth client and the Devices Core read permission."
        case .limited: "Tailscale asked Orbit to wait. Try again in a few minutes."
        case .unavailable: "Tailscale is unavailable. Check your internet connection and try again."
        case .invalidGrant: "Use the client ID and secret of a read-only OAuth client. A node auth key cannot list devices."
        case .noAccount: "Choose a directory source to refresh."
        case .tooLarge: "This directory is too large for Orbit to load."
        case .noCLI: "Tailscale couldn’t return a device list on this host. Check the CLI and sign-in, or choose another source."
        }
    }
}

/// Keep only addresses that identify a device.
struct TailnetDevice: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    let dns: String
    let addresses: [String]
    let system: String
    let online: Bool?
    let available: Bool

    var address: String { addresses.first ?? "" }
    var isLinux: Bool { system != "macOS" && (system.lowercased() == "linux" || hardware.isSpark) }
    var hardware: MacHardware { MacHardware.inferred(from: [name, dns]) }
    var mobile: Bool { ["ios","ipados","android","tvos"].contains(system.lowercased()) }
    var suggested: Mac {
        var mac = Mac(name: name, tailscale: address, preferred: .tailscale)
        mac.platform = system
        if system != "macOS" || isLinux {
            mac.screenEnabled = false
            mac.screenLogin = .vnc
        }
        if isLinux {
            mac.preferWorkspaceTern = true
        }
        return mac
    }

    func existing(in macs: [Mac]) -> Mac? {
        macs.first { saved in
            let value = saved.tailscale.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            guard !value.isEmpty else { return false }
            return addresses.contains(value) || (!dns.isEmpty && (value == dns || value == dns.split(separator: ".").first.map(String.init)))
        }
    }

    static func tailAddress(_ value: String) -> Bool {
        if let ip = IPv4Address(value) {
            let bytes = ip.rawValue
            return bytes[0] == 100 && (64...127).contains(bytes[1]) && value != "100.100.100.100"
        }
        if let ip = IPv6Address(value), !value.contains("%") {
            return ip.rawValue.starts(with: [0xfd, 0x7a, 0x11, 0x5c, 0xa1, 0xe0])
        }
        return false
    }

    static func decode(_ data: Data) throws -> [Self] {
        guard data.count <= 8_388_608 else { throw TailnetError.tooLarge }
        guard let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw TailnetError.format }
        let rows: [[String: Any]]
        if let api = payload["devices"] as? [[String: Any]] {
            rows = api
        } else if let state = payload["BackendState"] as? String {
            guard state == "Running" else { throw TailnetError.offline }
            guard let me = payload["Self"] as? [String: Any] else { throw TailnetError.format }
            let peers = payload["Peer"] as? [String: [String: Any]] ?? [:]
            rows = [me] + Array(peers.values)
        } else { throw TailnetError.format }
        var result = [Self]()
        var unique = Set<String>()
        for item in rows {
            let values = (item["TailscaleIPs"] ?? item["addresses"]) as? [String] ?? []
            let ips = values.map { $0.lowercased() }.filter(tailAddress).sorted {
                ($0.contains(":") ? 1 : 0) < ($1.contains(":") ? 1 : 0)
            }
            guard let ip = ips.first, unique.insert(ip).inserted else { continue }
            let full = ((item["DNSName"] ?? item["name"]) as? String ?? "").lowercased()
                .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            let dns = Mac.validHost(full) && full.hasSuffix(".ts.net") ? full : ""
            let host = ((item["HostName"] ?? item["hostname"]) as? String ?? "").trim
            let candidate = host.isEmpty || host == "localhost" ? (dns.split(separator: ".").first.map(String.init) ?? ip) : host
            let name = String(candidate.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(120))
            let os = (item["OS"] ?? item["os"]) as? String ?? ""
            let platform = ["linux":"Linux","macos":"macOS","darwin":"macOS","ios":"iOS","ipados":"iPadOS",
                            "windows":"Windows","android":"Android","tvos":"tvOS","freebsd":"FreeBSD"][os.lowercased()] ?? "Device"
            let active = (item["Online"] ?? item["connectedToControl"] ?? item["online"]) as? Bool
            let allowed = item["authorized"] as? Bool != false && item["Expired"] as? Bool != true &&
                item["expired"] as? Bool != true
            result.append(Self(id: ip, name: name.isEmpty ? ip : name, dns: dns, addresses: ips,
                               system: platform, online: active, available: allowed))
        }
        if result.isEmpty && !rows.isEmpty { throw TailnetError.format }
        return result.sorted { a, b in
            if a.mobile != b.mobile { return !a.mobile }
            if (a.online == true) != (b.online == true) { return a.online == true }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

struct TailnetAccess: Codable, Sendable {
    let client: String
    let secret: String
    static let scope = "devices:core:read"
    static let account = "tailscale.readonly.v1"

    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    func tokenRequest() throws -> URLRequest {
        guard !client.trim.isEmpty, !secret.trim.isEmpty, client.count <= 256, secret.count <= 1024,
              !secret.hasPrefix("tskey-auth-"), !secret.hasPrefix("tskey-api-") else { throw TailnetError.invalidGrant }
        var request = URLRequest(url: URL(string:"https://api.tailscale.com/api/v2/oauth/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let fields = [("grant_type","client_credentials"), ("client_id",client), ("client_secret",secret), ("scope",Self.scope)]
        request.httpBody = Data(fields.map { key,value in
            key + "=" + (value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
        }.joined(separator: "&").utf8)
        return request
    }

    func fetch() async throws -> [TailnetDevice] {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        return try await fetch { request in
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw TailnetError.unavailable }
            switch http.statusCode {
            case 200: return data
            case 400, 401, 403: throw TailnetError.rejected
            case 429: throw TailnetError.limited
            default: throw TailnetError.unavailable
            }
        }
    }

    func fetch(send: (URLRequest) async throws -> Data) async throws -> [TailnetDevice] {
        struct Grant: Decodable { let access_token: String; let scope: String? }
        let data = try await send(tokenRequest())
        guard let grant = try? JSONDecoder().decode(Grant.self, from: data), !grant.access_token.isEmpty,
              grant.scope == nil || grant.scope == Self.scope,
              !grant.access_token.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { throw TailnetError.rejected }
        try Task.checkCancellation()
        var request = URLRequest(url: URL(string:"https://api.tailscale.com/api/v2/tailnet/-/devices")!)
        request.setValue("Bearer " + grant.access_token, forHTTPHeaderField: "Authorization")
        return try TailnetDevice.decode(await send(request))
    }
}

@MainActor @Observable
final class TailnetDirectory {
    private struct Snapshot: Codable {
        var source: UUID?
        var date: Date
        var devices: [TailnetDevice]
    }
    private var snapshot: Snapshot?
    private let file: URL?
    var devices: [TailnetDevice] { snapshot?.devices ?? [] }
    var date: Date? { snapshot?.date }
    var source: UUID? { snapshot?.source }
    var account: Bool { snapshot != nil && source == nil }
    var configured: Bool { snapshot != nil }

    init(file: URL? = URL.applicationSupportDirectory.appending(path: "Tailnet/Devices.json")) {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-orbit-ui-test") {
            self.file = nil
            return
        }
        #endif
        self.file = file
        if let file, let data = try? Data(contentsOf: file) {
            snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        }
    }

    func replace(_ devices: [TailnetDevice], source: UUID?) throws {
        let record = Snapshot(source: source, date: Date(), devices: devices)
        if let file {
            var folder = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var properties = URLResourceValues()
            properties.isExcludedFromBackup = true
            try folder.setResourceValues(properties)
            try JSONEncoder().encode(record).write(to: file, options: [.atomic, .completeFileProtection])
        }
        if source != nil && account { try Vault.remove(TailnetAccess.account) }
        snapshot = record
    }

    func forget() throws {
        if let file, FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        if file != nil { try Vault.remove(TailnetAccess.account) }
        snapshot = nil
    }
}
