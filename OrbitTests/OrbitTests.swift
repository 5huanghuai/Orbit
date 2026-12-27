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

@MainActor final class OrbitTests: XCTestCase {
    func testFolderPersistenceAndNonDestructiveMoves() throws {
        let domain = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { store.removePersistentDomain(forName: domain) }
        let library = Library(defaults: store)
        let mac = Mac(name: "Mini", local: "mini.local", username: "demo")
        let spark = Mac(name: "ZGX7", tailscale: "100.64.3.4")
        try library.save(mac, passwords: EditorPasswords(mac: "local-synthetic"))
        try library.save(spark)
        try library.toggleFavorite(mac)
        let saved = try XCTUnwrap(library.macs.first)
        defer { try? saved.erasePasswords(); try? Vault.remove(saved.pinID) }
        try Vault.write("trusted-fixture", to: mac.pinID)
        let profileData = store.data(forKey: "macs.v1")
        XCTAssertTrue(library.folders.isEmpty)
        let first = DeviceFolder(name: " Macs ", tint: .mint, emblem: .macs, members: [mac.id, spark.id, UUID()])
        try library.saveFolder(first)
        let other = DeviceFolder(name: "Inference", tint: .violet, emblem: .inference, members: [spark.id])
        try library.saveFolder(other)
        let restored = Library(defaults: store)
        XCTAssertEqual(restored.folders.map(\.name), ["Macs","Inference"])
        XCTAssertEqual(restored.folders[0].members, [mac.id])
        XCTAssertEqual(restored.folder(for: spark.id), other)
        let stale = restored.folders[0]
        try restored.move(mac.id, to: other.id)
        XCTAssertTrue(restored.folders[0].members.isEmpty)
        XCTAssertThrowsError(try restored.saveFolder(stale, editing: stale))
        XCTAssertThrowsError(try restored.saveFolder(DeviceFolder(name: " inFERENCE ")))
        XCTAssertThrowsError(try restored.saveFolder(DeviceFolder(name: " \n")))
        XCTAssertThrowsError(try restored.move(mac.id, to: UUID()))
        XCTAssertEqual(restored.folders[1].members, [mac.id,spark.id])
        try restored.move(spark.id, to: nil)
        try restored.removeFolder(other.id)
        let final = Library(defaults: store)
        XCTAssertNil(final.folder(for: mac.id))
        XCTAssertNil(final.folder(for: spark.id))
        XCTAssertEqual(final.macs.first,saved)
        XCTAssertEqual(store.data(forKey: "macs.v1"),profileData)
        XCTAssertEqual(try Vault.read(saved.pinID),"trusted-fixture")
        XCTAssertTrue(Vault.containsSecret(saved.passwordID(.terminal)))
        XCTAssertTrue(Vault.containsSecret(saved.passwordID(.desktop)))
        try final.move(spark.id, to: first.id)
        try final.remove(spark)
        XCTAssertTrue(final.folders[0].members.isEmpty)
        XCTAssertEqual(final.macs,[saved])
        XCTAssertTrue(Library(defaults:store).folders[0].members.isEmpty)
    }

    func testSavedDiscoveryGroupsByAddressWithoutSharingIdentity() {
        let found = Mac(name: "Studio", local: "Studio.local.")
        for saved in [Mac(local: "STUDIO.LOCAL"), Mac(local: "192.168.2.3"),
                      Mac(tailscale: "studio.tail123.ts.net."), Mac(tailscale: "studio")] {
            XCTAssertTrue(Discovery.alreadyAdded(found, address: "192.168.2.3", saved: [saved]))
        }
        XCTAssertFalse(Discovery.alreadyAdded(found, address: nil, saved: [Mac(name: "Studio", local: "other.local")]))
        XCTAssertFalse(Discovery.alreadyAdded(found, address: nil, saved: [Mac(tailscale: "studio2.tail123.ts.net")]))
    }

    func testSparkHardware() {
        for alias in ["ZGX7", "ZGX8", "zx7 SSH", "zgn8.local", "ZGN Nano GN1"] {
            let spark = Mac(name: alias)
            XCTAssertEqual(spark.hardware, .hpZGX)
            XCTAssertEqual(Session(Launch(mac: spark, service: .tern)).service, .workspaces)
        }
        for model in MacHardware.sparkFamily {
            XCTAssertEqual(MacHardware.inferred(from: [model.title]), model, model.title)
        }
    }

    func testOfflineCredentialEditingAndSwitchToKey() throws {
        let scope = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: scope))
        defer { defaults.removePersistentDomain(forName: scope) }
        let library = Library(defaults: defaults)
        let host = Mac(name: "Offline", local: "demo.example", username: "demo")
        let secret = UUID().uuidString
        defer { try? library.macs.first?.erasePasswords() }
        XCTAssertThrowsError(try library.save(Mac(local: "demo.example"), passwords: .init(mac: secret)))
        XCTAssertTrue(library.macs.isEmpty)
        try library.save(host, passwords: .init(mac: secret))
        let first = try XCTUnwrap(library.macs.first)
        XCTAssertTrue(Vault.containsSecret(first.passwordID(.desktop)))
        XCTAssertTrue(Vault.containsSecret(first.passwordID(.terminal)))
        try library.save(first)
        XCTAssertEqual(first, Library(defaults: defaults).macs.first)
        try library.save(first, passwords: .init(ssh: UUID().uuidString, sameForSSH: false))
        let second = try XCTUnwrap(library.macs.first)
        XCTAssertNotEqual(first.sshSlot, second.sshSlot)
        XCTAssertEqual(first.screenSlot, second.screenSlot)
        XCTAssertFalse(Vault.containsSecret(first.passwordID(.terminal)))
        XCTAssertTrue(Vault.containsSecret(second.passwordID(.terminal)))
        let export = String(decoding: try JSONEncoder().encode(ProfileArchive([second])), as: UTF8.self)
        XCTAssertFalse(export.contains(secret))
        XCTAssertFalse(export.contains("sshSlot"))
        XCTAssertFalse(export.contains("screenSlot"))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(second), as: UTF8.self).contains(secret))
        XCTAssertThrowsError(try library.enableDeviceKey(for: second, username: "someone-else"))
        try library.enableDeviceKey(for: second, username: "demo")
        XCTAssertTrue(try XCTUnwrap(Library(defaults: defaults).macs.first).useSSHKey)
        XCTAssertFalse(Vault.containsSecret(second.passwordID(.terminal)))
        XCTAssertTrue(Vault.containsSecret(second.passwordID(.desktop)))
    }

    func testNumericBonjourAddresses() {
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("192.168.7.42")
        XCTAssertEqual(withUnsafeBytes(of: address) { Discovery.ipv4(Data($0)) }, "192.168.7.42")
        XCTAssertNil(Discovery.ipv4(Data()))
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        XCTAssertNil(withUnsafeBytes(of: address) { Discovery.ipv4(Data($0)) })
    }

    func testSystemDeviceIconsAreBundledAndReadable() throws {
        for model in MacHardware.allCases {
            let image = try XCTUnwrap(model.image, model.title)
            XCTAssertGreaterThanOrEqual(image.size.width, 256, model.title)
            if !model.isSpark { XCTAssertEqual(image.size.width, image.size.height, model.title) }
        }
        XCTAssertNotNil(UIImage(named: "MacIcons/screen.png"))
        XCTAssertNotNil(UIImage(named: "MacIcons/terminal.png"))
        XCTAssertNotNil(UIImage(named: "OhMyPi"))
        // Tern is optional on a build machine.
        if Bundle.main.url(forResource: "tern", withExtension: "png", subdirectory: "MacIcons") != nil {
            XCTAssertNotNil(UIImage(named: "MacIcons/tern.png"))
        }
    }

    func testDeviceIconsFollowNamesUntilOverridden() throws {
        let examples: [(String, MacHardware)] = [
            ("Mac Studio", .studio), ("lab-mac-studio.local", .studio),
            ("Home Mac Mini", .mini), ("design-mbp", .macBookPro),
            ("MacBook Air", .macBookAir), ("Office iMac", .iMac),
            ("Mac Pro", .macPro), ("desktop.mini.example", .display)
        ]
        for (name, expected) in examples {
            XCTAssertEqual(MacHardware.inferred(from: [name]), expected, name)
        }
        var mac = Mac(name: "Office", local: "192.168.1.2", tailscale: "lab-studio.ts.example")
        let original = try JSONEncoder().encode(mac)
        XCTAssertFalse(String(decoding: original, as: UTF8.self).contains("hardwareID"))
        XCTAssertEqual(try JSONDecoder().decode(Mac.self, from: original).hardware, .studio)
        mac.hardwareID = MacHardware.mini.rawValue
        mac.name = "MacBook Pro"
        XCTAssertEqual(mac.hardware, .mini)
        mac.hardwareID = "unknown"
        XCTAssertEqual(mac.hardware, .macBookPro)
        mac.hardwareID = nil
        XCTAssertEqual(mac.hardware, .macBookPro)
    }

    func testAddresses() {
        for host in ["100.64.1.2", "100.64.2.3", "192.168.10.10", "workstation.example.ts.net", "mac.local.", "Mac-mini", "fd7a:115c:a1e0::1"] {
            XCTAssertTrue(Mac.validHost(host), host)
        }
        for host in ["", "mac:22", "a..b", "ssh://a", "user@host", "192.168.1.300", "x y", "-no", "x/", "127.0.0.1:5900"] {
            XCTAssertFalse(Mac.validHost(host), host)
        }
        XCTAssertNotNil(Mac().issue)
        XCTAssertEqual(Mac.host("  [fd00::3] "), "fd00::3")
        XCTAssertNotNil(Mac(local: "A.local", tailscale: "a.local").issue)
    }

    func testProfileArchiveExcludesCredentialsAndPreventsReplacement() throws {
        var mac = Mac(name: "Studio", local: "mac.local", tailscale: "100.64.55.9",
                      username: "demo", useSSHKey: true)
        mac.options.tunnel = false
        mac.options.lockOnExit = true
        let bytes = try JSONEncoder().encode(ProfileArchive([mac]))
        let text = String(decoding: bytes, as: UTF8.self)
        XCTAssertFalse(text.contains(mac.id.uuidString))
        XCTAssertFalse(text.localizedCaseInsensitiveContains("privateKey"))
        let imported = try XCTUnwrap(ProfileArchive.read(bytes, existing: []).first)
        XCTAssertEqual(imported.tailscale, mac.tailscale)
        XCTAssertEqual(imported.local, mac.local)
        XCTAssertTrue(imported.options.tunnel)
        XCTAssertNotEqual(imported.id, mac.id)
        XCTAssertFalse(imported.useSSHKey)
        XCTAssertFalse(imported.options.lockOnExit)
        XCTAssertThrowsError(try ProfileArchive.read(bytes, existing: [mac]))
        XCTAssertThrowsError(try ProfileArchive.read(Data(repeating: 0, count: ProfileArchive.byteLimit + 1), existing: []))
        mac.sshPort = 0
        XCTAssertThrowsError(try ProfileArchive.read(JSONEncoder().encode(ProfileArchive([mac])), existing: []))
    }

    func testRoutes() {
        var mac = Mac(local: "a.local", tailscale: "a.ts.net")
        XCTAssertEqual(mac.routes(), [.tailscale, .local])
        XCTAssertEqual(mac.routes(only: .local), [.local])
        XCTAssertEqual(mac.routes(afterLoss: .tailscale), [.local, .tailscale])
        mac.preferred = .local
        XCTAssertEqual(mac.routes(), [.local, .tailscale])
        mac.local = ""
        XCTAssertEqual(mac.routes(), [.tailscale])
        XCTAssertEqual(mac.routes(only: .local), [])
        XCTAssertEqual(mac.port(.desktop), 5900)
        XCTAssertEqual(mac.port(.terminal), 22)
    }

    func testPersistence() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var mac = Mac(local: " mac.local ", tailscale: "100.99.1.25").cleaned()
        XCTAssertEqual(mac.name, "mac.local")
        let library = Library(defaults: defaults)
        try library.save(mac)
        XCTAssertEqual(Library(defaults: defaults).macs, [mac])
        try Vault.write("fingerprint", to: mac.pinID)
        mac.name = "Studio"
        try library.save(mac)
        XCTAssertEqual(library.macs, [mac])
        XCTAssertEqual(try Vault.read(mac.pinID), "fingerprint")
        try library.remove(mac)
        XCTAssertNil(try Vault.read(mac.pinID))
        XCTAssertTrue(Library(defaults: defaults).macs.isEmpty)
    }

    func testKeychainProtection() throws {
        let id = UUID().uuidString
        defer { try? Vault.remove(id) }
        do { try Vault.saveSecret(Data("test".utf8), to: id) }
        catch where !LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) {
            throw XCTSkip("A device passcode is required to create protected credentials.")
        }
        let request: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: id,
            kSecReturnAttributes as String: true
        ]
        var result: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(request as CFDictionary, &result), errSecSuccess)
        let attributes = try XCTUnwrap(result as? [String: Any])
        XCTAssertNotNil(attributes[kSecAttrAccessControl as String])
        XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly as String)
    }
}
