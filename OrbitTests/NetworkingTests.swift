import XCTest
import UIKit
import Network
import SwiftUI
import HarborBridge
import LocalAuthentication
import NIOSSH
import rootshellVNC
import CryptoKit
@testable import Orbit

extension OrbitTests {
    func testSystemSelectionOverridesHardwareHint() throws {
        let namedMac = TailnetDevice(id: "desktop", name: "DGX Spark", dns: "studio.example",
                                     addresses: ["studio.example"], system: "macOS", online: true, available: true)
        XCTAssertTrue(namedMac.hardware.isSpark)
        XCTAssertFalse(namedMac.isLinux)
        let host = namedMac.suggested
        XCTAssertFalse(host.linux)
        XCTAssertTrue(host.offersScreen)
        XCTAssertEqual(host.screenLogin, .mac)
        XCTAssertFalse(host.usesWorkspaceTern)
        let copy = try JSONDecoder().decode(Mac.self, from: JSONEncoder().encode(host))
        XCTAssertFalse(copy.linux)
    }

    func testLinuxVNCUsesTunnelAndSeparateLogins() throws {
        var host = Mac(name: "Builder", local: "build.example", username: "demo",
                       screenLogin: .vnc, platform: "Linux", screenEnabled: false)
        let logins = EditorPasswords(ssh: "test-ssh", vnc: "test-screen")
        XCTAssertEqual(try logins.logins(for: host).map { $0.0 }, [.terminal])
        XCTAssertTrue(host.usesWorkspaceTern)
        host.screenEnabled = true
        host.options.tunnel = false
        XCTAssertTrue(host.options.tunnel)
        let saved = try logins.logins(for: host)
        XCTAssertEqual(saved.map { $0.0 }, [.desktop, .terminal])
        XCTAssertEqual(saved.map { $0.1.username }, ["", "demo"])
        XCTAssertEqual(saved.map { $0.1.password }, [logins.vnc, logins.ssh])
    }

    func testTailnetNormalizationAndCache() throws {
        let sample = #"""
        {"BackendState":"Running","Self":{"HostName":"Studio","OS":"macOS","TailscaleIPs":["100.80.1.1"]},"Peer":{
          "1":{"OS":"linux","HostName":"ZGX7","DNSName":"zgx7.test.ts.net.","TailscaleIPs":["fd7a:115c:a1e0::42","100.80.1.2"],"Online":true},
          "2":{"OS":"linux","TailscaleIPs":["192.168.0.2","127.0.0.1"]},
          "3":{"OS":"macOS","TailscaleIPs":["100.80.1.1"]}}}
        """#
        let devices = try TailnetDevice.decode(Data(sample.utf8))
        XCTAssertEqual(devices.count,2)
        let spark = try XCTUnwrap(devices.first { $0.name == "ZGX7" })
        XCTAssertEqual(spark.address, "100.80.1.2")
        XCTAssertEqual(spark.hardware, .hpZGX)
        XCTAssertEqual(spark.suggested.screenLogin, .vnc)
        XCTAssertFalse(spark.suggested.offersScreen)
        XCTAssertTrue(spark.suggested.options.tunnel)
        XCTAssertTrue(spark.suggested.usesWorkspaceTern)
        let saved = Mac(name:"Different name", local:"192.168.0.50", tailscale:"ZGX7.test.ts.net")
        XCTAssertEqual(spark.existing(in:[saved])?.id,saved.id)
        XCTAssertNil(spark.existing(in:[Mac(name:"ZGX7",local:"zgx7.local")]))
        XCTAssertThrowsError(try TailnetDevice.decode(Data(#"{"BackendState":"Stopped"}"#.utf8)))
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + "/devices.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let registry = TailnetDirectory(file:file)
        try registry.replace(devices, source:saved.id)
        let reopened = TailnetDirectory(file:file)
        XCTAssertEqual(reopened.source,saved.id)
        XCTAssertEqual(reopened.devices,devices)
        let raw = String(decoding:try Data(contentsOf:file),as:UTF8.self)
        XCTAssertFalse(raw.contains("BackendState"))
    }

    func testTailscaleReadOnlyAPI() async throws {
        let client = TailnetAccess(client:"test",secret:"example&value")
        var steps = 0
        let list = try await client.fetch { request in
            steps += 1
            XCTAssertEqual(request.url?.host, "api.tailscale.com")
            if steps == 1 {
                XCTAssertEqual(request.httpMethod,"POST")
                let form = String(decoding:try XCTUnwrap(request.httpBody), as:UTF8.self)
                XCTAssertTrue(form.contains("client_secret=example%26value"))
                XCTAssertTrue(form.contains("devices%3Acore%3Aread"))
                return Data(#"{"access_token":"temporary","scope":"devices:core:read"}"#.utf8)
            }
            XCTAssertEqual(request.httpMethod,"GET")
            XCTAssertEqual(request.url?.path,"/api/v2/tailnet/-/devices")
            XCTAssertEqual(request.value(forHTTPHeaderField:"Authorization"),"Bearer temporary")
            return Data(#"{"devices":[{"hostname":"ZGX8","name":"zgx8.tail.ts.net","os":"linux","addresses":["100.83.2.5"]}]}"#.utf8)
        }
        XCTAssertEqual(list.first?.hardware,.hpZGX)
        XCTAssertEqual(steps,2)
        XCTAssertThrowsError(try TailnetAccess(client:"test",secret:"tskey-auth-test").tokenRequest())
    }

    func testPrivateDesktopPreservesSSHCredentials() throws {
        let domain = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName:domain))
        let library = Library(defaults:store)
        let host = Mac(name:"ZGX8",tailscale:"100.82.1.2",username:"demo")
        defer { store.removePersistentDomain(forName:domain); try? library.macs.first?.erasePasswords() }
        try library.save(host,passwords:.init(ssh:"fixture",sameForSSH:false))
        let original = try XCTUnwrap(library.macs.first)
        try library.usePrivateDesktop(for:original,username:"demo")
        let next = try XCTUnwrap(library.macs.first)
        XCTAssertEqual(next.sshSlot,original.sshSlot)
        XCTAssertTrue(Vault.containsSecret(next.passwordID(.terminal)))
        XCTAssertTrue(next.offersScreen)
        XCTAssertEqual(next.screenLogin,.vnc)
        XCTAssertEqual(next.screenPort,5909)
        XCTAssertTrue(next.options.tunnel)
    }

    func testFileNamesAndRouting() throws {
        for name in ["", ".", "..", "../escape", "/absolute", "a/b", "abc\u{0}def"] {
            XCTAssertThrowsError(try RemoteItem.child(name, of: "/Users/demo"))
        }
        XCTAssertEqual(try RemoteItem.child("my project's notes.md", of: "/"), "/my project's notes.md")
        XCTAssertEqual(RemoteBrowser.availableName("Notes.md", used: ["notes.md","notes 2.md"]), "Notes 3.md")
        let host = Mac(local: "studio.local", tailscale: "studio.ts.example")
        XCTAssertEqual(host.passwordID(.files),host.passwordID(.terminal))
        XCTAssertEqual(host.port(.files), host.sshPort)
        XCTAssertEqual(QuickConnect(.files, computer: host.id).resolve(in: [host])?.service, .files)
    }

    func testSSHNetworkMessages() {
        XCTAssertTrue(SSHFailure.explain(NWError.posix(.ECONNREFUSED), port: 2222).contains("2222"))
        XCTAssertTrue(SSHFailure.explain(NWError.posix(.EACCES), port: 22).contains("Local Network"))
        XCTAssertTrue(SSHFailure.explain(NWError.posix(.ETIMEDOUT), port: 22).contains("timed out"))
    }

    func testSSHCheckDoesNotPinOrSave() async throws {
        let environment = ProcessInfo.processInfo.environment
        let host = environment["ORBIT_VERIFY_HOST"]
        try XCTSkipUnless(host != nil || environment["ORBIT_LOOPBACK"] == "1", "Use Tools/test.sh for a test host")
        let target = Mac(local: host ?? "127.0.0.1", sshPort: host != nil ? 22 : (environment["ORBIT_DUO_POSE"] == "open" ? 12222 : 12221))
        let check = SSHCheck()
        check.check(target, route: .local)
        for _ in 0..<250 {
            if !check.running { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(check.result?.contains("returned its SSH host key") == true, check.result ?? "no result")
        XCTAssertNil(try Vault.read(target.pinID))
        XCTAssertNil(try Vault.read(target.passwordID(.terminal)))
        if let host {
            // A requested host still needs an identity check.
            print("Requested host SSH check:", check.result?.contains("returned its SSH host key") == true)
            let banner = expectation(description: "Mac Screen Sharing greeting")
            let connection = NWConnection(host: .init(host), port: 5900, using: .tcp)
            defer { connection.cancel() }
            connection.start(queue: DispatchQueue(label: "OrbitTest.RFB"))
            connection.receive(minimumIncompleteLength: 4, maximumLength: 12) { data, _, _, _ in
                let valid = data?.starts(with: "RFB ".utf8) == true
                XCTAssertTrue(valid)
                print("Requested host screen greeting:", valid)
                banner.fulfill()
            }
            await fulfillment(of: [banner], timeout: 10)
            return
        }
        try Vault.write("another key", to: target.pinID)
        defer { try? Vault.remove(target.pinID) }
        check.check(target, route: .local)
        for _ in 0..<250 {
            if !check.running { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(check.result?.contains("key changed") == true)
        XCTAssertEqual(try Vault.read(target.pinID), "another key")
    }
}
