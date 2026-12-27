import Foundation
import Network
import Observation
import Darwin

/// Only browse advertised screen and shell services.
@Observable
final class Discovery: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private var browsers: [NetServiceBrowser] = []
    private var resolving: [NetService] = []
    private var endpoints: [String: Mac] = [:]
    private var services: [String: (host: String, port: UInt16, screen: Bool)] = [:]
    private var addresses: [String: String] = [:]
    private(set) var denied = false
    private(set) var scan = 0
    private(set) var hasError = false
    var message: String {
        if denied { return "Allow Local Network access for Orbit in Settings, then scan again." }
        if hasError && endpoints.isEmpty { return "Couldn’t browse this network. Check Wi-Fi or enter an address manually." }
        if !endpoints.isEmpty { return "Choose a device or scan again to refresh this list." }
        return "Looking for Screen Sharing and Remote Login on this network…"
    }
    var macs: [Mac] { endpoints.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }

    func refresh() {
        stop()
        start()
    }

    func start() {
        guard browsers.isEmpty else { return }
        scan += 1
        endpoints.removeAll()
        addresses.removeAll()
        services.removeAll()
        denied = false
        hasError = false
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-orbit-ui-test"),
           ProcessInfo.processInfo.arguments.contains("-orbit-nearby-examples") {
            endpoints["studio-0.example"] = Mac(name: "Studio", local: "studio-0.example")
            endpoints["zgx7.example"] = Mac(name: "ZGX7", local: "zgx7.example")
            return
        }
        #endif
        for type in ["_rfb._tcp.", "_ssh._tcp."] {
            let browser = NetServiceBrowser()
            browser.delegate = self
            browsers.append(browser)
            browser.searchForServices(ofType: type, inDomain: "local.")
        }
    }

    func stop() {
        for browser in browsers { browser.delegate = nil; browser.stop() }
        for service in resolving { service.delegate = nil; service.stop() }
        browsers.removeAll()
        resolving.removeAll()
    }

    private func identity(_ service: NetService) -> String {
        [service.domain, service.type, service.name].joined(separator: "\u{0}")
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        guard browsers.contains(where: { $0 === browser }),
              !resolving.contains(where: { identity($0) == identity(service) }) else { return }
        resolving.append(service)
        service.delegate = self
        service.resolve(withTimeout: 6)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        guard browsers.contains(where: { $0 === browser }) else { return }
        let key = identity(service)
        if let index = resolving.firstIndex(where: { identity($0) == key }) {
            let old = resolving.remove(at: index)
            old.delegate = nil
            old.stop()
        }
        guard let removed = services.removeValue(forKey: key) else { return }
        if !services.values.contains(where: { $0.host == removed.host }) {
            endpoints[removed.host] = nil
            addresses[removed.host] = nil
        } else { updatePorts(for: removed.host) }
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard resolving.contains(where: { $0 === sender }), let host = sender.hostName,
              let port = UInt16(exactly: sender.port), port > 0 else { return }
        let address = host.hasSuffix(".") ? String(host.dropLast()) : host
        let key = address.lowercased()
        services[identity(sender)] = (key, port, sender.type.contains("_rfb"))
        if endpoints[key] == nil { endpoints[key] = Mac(name: sender.name, local: address) }
        if let ip = sender.addresses?.compactMap(Self.ipv4).first { addresses[key] = ip }
        updatePorts(for: key)
    }

    private func updatePorts(for key: String) {
        let current = services.values.filter { $0.host == key }
        endpoints[key]?.screenPort = current.first(where: { $0.screen })?.port ?? 5900
        endpoints[key]?.sshPort = current.first(where: { !$0.screen })?.port ?? 22
    }

    func numericAddress(for mac: Mac) -> String? { addresses[mac.local.lowercased()] }

    // A discovery match groups entries without transferring trust.
    static func alreadyAdded(_ match: Mac, address: String?, saved: [Mac]) -> Bool {
        func normalized(_ value: String) -> String {
            let host = Mac.host(value).lowercased()
            return host.hasSuffix(".") ? String(host.dropLast()) : host
        }
        let host = normalized(match.local)
        let ip = address.map(normalized)
        let short = host.hasSuffix(".local") ? String(host.dropLast(6)) : host
        return saved.contains { profile in
            for route in profile.routes() {
                let value = normalized(profile.address(route))
                guard !value.isEmpty else { continue }
                if value == host || value == ip { return true }
                if !short.isEmpty, !short.contains("."),
                   value == short || (route == .tailscale && value.hasSuffix(".ts.net") && value.hasPrefix(short + ".")) {
                    return true
                }
            }
            return false
        }
    }

    static func ipv4(_ data: Data) -> String? {
        guard data.count >= MemoryLayout<sockaddr_in>.size else { return nil }
        var address = data.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
        guard address.sin_family == AF_INET else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &address.sin_addr, &buffer, socklen_t(buffer.count)) != nil else { return nil }
        let value = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return value == "0.0.0.0" || value.hasPrefix("127.") ? nil : value
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        guard browsers.contains(where: { $0 === browser }) else { return }
        hasError = true
        if errorDict[NetService.errorCode]?.intValue == -72008 || errorDict[NetService.errorCode]?.intValue == -65570 {
            denied = true
        }
    }
}

/// Reachability checks stop before login.
enum DeviceReachability {
    static func canReach(_ mac: Mac) async -> Bool {
        let port = mac.options.tunnel ? mac.sshPort : mac.screenPort
        guard let endpoint = NWEndpoint.Port(rawValue: port) else { return false }
        for route in mac.routes() {
            guard !Task.isCancelled else { return false }
            let host = mac.address(route)
            guard Mac.validHost(host), !host.hasSuffix(".example") else { continue }
            let connection = NWConnection(host: .init(host), port: endpoint, using: .tcp)
            let answer = AsyncStream<Bool>(bufferingPolicy: .bufferingNewest(1)) { stream in
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready: stream.yield(true)
                    case .failed, .cancelled: stream.yield(false)
                    default: return
                    }
                    stream.finish()
                }
                stream.onTermination = { _ in connection.cancel() }
                connection.start(queue: .global(qos: .utility))
            }
            let cutoff = Task {
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { connection.cancel() }
            }
            var iterator = answer.makeAsyncIterator()
            let available = await iterator.next() == true
            cutoff.cancel()
            connection.cancel()
            if available { return true }
        }
        return false
    }
}
