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
    func testFoldPanesAndKeyboardOverlap() {
        let wide = CGSize(width: 951, height: 669)
        let tall = CGSize(width: 669, height: 951)
        let hinge = CGRect(x: 455.5, y: 0, width: 40, height: 669)
        let upright = CGRect(x: 0, y: 455.5, width: 669, height: 40)
        for (size, gap) in [(wide, hinge), (tall, upright)] {
            let panes = SessionPanes(size: size, division: gap)
            XCTAssertNotNil(panes.controls)
            XCTAssertFalse(panes.primary.intersects(gap))
            XCTAssertFalse(panes.controls!.intersects(gap))
            XCTAssertFalse(panes.primary.intersects(panes.controls!))
            XCTAssertEqual(SessionPanes(size: size, division: nil).primary.size, size)
        }
        let narrow = SessionPanes(size: CGSize(width: 466, height: 678), division: nil)
        XCTAssertNil(narrow.controls)
        let keyboard = SessionPanes(size: CGSize(width: 669, height: 500), division: upright)
        XCTAssertNil(keyboard.controls)
        XCTAssertEqual(keyboard.primary.maxY, upright.minY)
        let offset = SessionPanes(size: wide, division: CGRect(x: -8, y: 0, width: 40, height: 669))
        XCTAssertEqual(offset.primary.minX, 32)
        XCTAssertEqual(offset.primary.maxX, wide.width)
        XCTAssertNil(offset.controls)
    }

    func testHardenedDefaultsAndMigration() throws {
        XCTAssertTrue(Library.lockByDefault)
        var host = Mac(name: "Office", local: "mac.local", tailscale: "office.ts.net")
        XCTAssertTrue(host.options.tunnel)
        XCTAssertTrue(Session(Launch(mac: host, service: .desktop)).tunneled)
        XCTAssertNil(host.fixedRoute(for: .desktop, selected: nil))
        XCTAssertFalse(host.useSSHKey)
        host.options.tunnel = false
        XCTAssertEqual(host.fixedRoute(for: .desktop, selected: nil), .tailscale)
        XCTAssertEqual(host.fixedRoute(for: .desktop, selected: .local), .local)
        XCTAssertNil(host.fixedRoute(for: .terminal, selected: nil))
        XCTAssertNil(host.fixedRoute(for: .tern, selected: nil))
        let bytes = try JSONEncoder().encode(host)
        XCTAssertFalse(try JSONDecoder().decode(Mac.self, from: bytes).options.tunnel)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        var settings = try XCTUnwrap(old["preferences"] as? [String: Any])
        settings.removeValue(forKey: "directMacLogin")
        settings["tunnel"] = false
        settings["pointerSpeed"] = 1.4
        old["preferences"] = settings
        let upgraded = try JSONDecoder().decode(Mac.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertTrue(upgraded.options.tunnel)
        XCTAssertEqual(upgraded.options.pointerSpeed, 1.4)
        for method in [ScreenLogin.legacy, .vnc] {
            var classic = host
            classic.screenLogin = method
            classic.options.tunnel = false
            XCTAssertTrue(Session(Launch(mac: classic, service: .desktop)).tunneled)
        }
    }

    func testExistingProfilesAndDisplayPolicies() throws {
        let original = Mac(name: "Studio", local: "mac.local")
        var mac = try JSONDecoder().decode(Mac.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(mac.options, ScreenOptions())
        let name = UUID().uuidString
        let settings = UserDefaults(suiteName: name)!
        defer { settings.removePersistentDomain(forName: name) }
        settings.set(42, forKey: mac.displayIDKey)
        XCTAssertEqual(mac.options.configuration(for: mac, defaults: settings).preferredDisplayID, 42)
        mac.options.tunnel = false
        mac.options.quality = .high
        mac.options.audio = true
        mac.options.layout = .dual
        mac.options.separateSession = true
        let dual = mac.options.configuration(for: mac, defaults: settings)
        XCTAssertEqual(dual.displayMode, .twoVirtualDisplays)
        XCTAssertEqual(dual.displaySizingMode, .matchClient)
        XCTAssertEqual(dual.sessionPreference, .separateSession)
        XCTAssertTrue(dual.enableRemoteAudio)
        mac.options.tunnel = true
        let tunnel = mac.options.configuration(for: mac, defaults: settings)
        XCTAssertEqual(tunnel.videoQualityMode, .standard)
        XCTAssertFalse(tunnel.enableRemoteAudio)
        XCTAssertEqual(tunnel.displayMode, .oneDisplay)
        mac.options.layout = .wide
        let wide = mac.options.configuration(for: mac, defaults: settings)
        XCTAssertEqual(wide.fixedVirtualDisplayPointSize, CGSize(width: 1920, height: 1080))
        XCTAssertEqual(wide.displaySizingMode, .matchClient)
        mac.options.layout = .combined
        XCTAssertEqual(mac.options.configuration(for: mac, defaults: settings).displayMode, .allDisplaysCombined)
    }

    func testLinksResolveOnlySavedComputers() throws {
        var first = Mac(local: "alpha.local")
        first.pinned = true
        let other = Mac(local: "beta.local")
        let all = [first, other]
        let deepLink = QuickConnect(.observe, computer: other.id)
        let decoded = try XCTUnwrap(QuickConnect(url: deepLink.url))
        XCTAssertEqual(decoded.resolve(in: all)?.mac.id, other.id)
        XCTAssertEqual(decoded.resolve(in: all)?.observe, true)
        XCTAssertNil(decoded.resolve(in: [first]))
        let widget = try XCTUnwrap(QuickConnect(url: URL(string: "orbit://ssh/favorite")!))
        XCTAssertNil(widget.resolve(in: [other]))
        XCTAssertEqual(widget.resolve(in: all)?.service, .terminal)
        XCTAssertEqual(widget.resolve(in: all)?.mac.id, first.id)
        for invalid in ["orbit://ssh/host.local", "orbit://screen/favorite?host=private",
                        "orbit://ssh/favorite#extra", "orbit://foo/favorite", "orbit://a@screen/favorite"] {
            XCTAssertNil(QuickConnect(url: URL(string: invalid)!))
        }
    }

    func testFavoriteAndScreenOptionsDoNotEraseSecrets() throws {
        let suite = UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        let library = Library(defaults: store)
        var first = Mac(local: "mac.local")
        let second = Mac(local: "other.local")
        let id = first.passwordID(.desktop)
        defer { store.removePersistentDomain(forName: suite); try? Vault.remove(id) }
        try library.save(first)
        try library.save(second)
        try Vault.write("fixture", to: id)
        first.hardwareID = MacHardware.studio.rawValue
        try library.save(first)
        XCTAssertEqual(Library(defaults: store).macs.first?.hardware, .studio)
        XCTAssertEqual(try Vault.read(id), "fixture")
        first.options.layout = .match
        first.options.tunnel = true
        try library.save(first)
        try library.toggleFavorite(first)
        try library.toggleFavorite(second)
        let saved = Library(defaults: store).macs
        XCTAssertEqual(saved.filter { $0.pinned == true }.map(\.id), [second.id])
        XCTAssertEqual(saved.first?.options, first.options)
        XCTAssertEqual(try Vault.read(id), "fixture")
        first.local = "different.local"
        try library.save(first)
        XCTAssertNil(try Vault.read(id))
    }

    func testTernShortcutAndWorkspaceIsolation() throws {
        let host = Mac(name: "Studio", local: "mac.local", screenLogin: .vnc)
        let jump = try XCTUnwrap(QuickConnect(url: QuickConnect(.tern, computer: host.id).url))
        let request = try XCTUnwrap(jump.resolve(in: [host]))
        XCTAssertEqual(request.service, .tern)
        let stencil = Session(request)
        XCTAssertTrue(stencil.tunneled)
        XCTAssertNil(stencil.workspaces)
        XCTAssertEqual(host.port(.tern), host.sshPort)
        XCTAssertEqual(host.passwordID(.tern), host.passwordID(.desktop))
        XCTAssertEqual(host.passwordID(.workspaces), host.passwordID(.terminal))
        XCTAssertNotEqual(host.passwordID(.desktop), host.passwordID(.workspaces))
        var direct = Mac(local: "mac.local")
        direct.options.tunnel = false
        XCTAssertTrue(Session(Launch(mac: direct, service: .tern)).tunneled)
        XCTAssertFalse(direct.options.tunnel)
        let scope = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: scope))
        defer { defaults.removePersistentDomain(forName: scope) }
        let book = WorkspaceBook(macID: host.id, defaults: defaults)
        let record = Workspace(name: "Private task", kind: .agent, directory: "~/Projects", username: "demo")
        try book.save(record)
        XCTAssertEqual(try WorkspaceBook(macID: host.id, defaults: defaults).all(), [record])
        XCTAssertTrue(try WorkspaceBook(macID: UUID(), defaults: defaults).all().isEmpty)
        let archive = String(decoding: try JSONEncoder().encode(ProfileArchive([host])), as: UTF8.self)
        XCTAssertFalse(archive.contains(record.name))
        XCTAssertFalse(archive.contains(record.id.uuidString))
        let library = Library(defaults: defaults)
        try library.save(host)
        try library.remove(host)
        XCTAssertTrue(try book.all().isEmpty)
    }

    func testLocalPreviewPersistenceAndRemoval() async throws {
        let scope = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: scope))
        let library = Library(defaults: store)
        var mac = Mac(name: "Studio", local: "mac.local")
        let key = mac.passwordID(.desktop)
        defer {
            try? library.previews.remove(mac.id)
            try? Vault.remove(key)
            store.removePersistentDomain(forName: scope)
        }
        try library.save(mac)
        XCTAssertFalse(library.previews.contains(mac.id))
        let image = try XCTUnwrap(UIImage(named: "Pacific"))
        try library.previews.save(image, for: mac.id)
        let reopened = Library(defaults: store)
        let preview = await reopened.previews.read(mac.id)
        XCTAssertEqual(preview?.size.width, 960)
        XCTAssertEqual(preview?.size.height, 720)
        XCTAssertFalse(try JSONEncoder().encode(ProfileArchive([mac])).count > 4096)
        try Vault.write("fixture", to: key)
        mac.wallpaper = "Alpine"
        try library.save(mac)
        XCTAssertEqual(try Vault.read(key), "fixture")
        XCTAssertEqual(library.artwork(for: mac), .alpine)
        try library.remove(mac)
        XCTAssertFalse(reopened.previews.contains(mac.id))
    }
}
