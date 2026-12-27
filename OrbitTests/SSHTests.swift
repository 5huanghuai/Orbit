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

extension LoopbackTests {
    func testRefusedTunnelDoesNotFallBackToDirectScreen() async throws {
        try fixture()
        var host = mac
        host.preferred = .local
        host.options.tunnel = true
        let model = Session(Launch(mac: host, service: .desktop))
        defer { model.close(); try? Vault.remove(host.pinID) }
        await model.prepare()
        model.submit(username: login, password: "invalid", remember: false)
        model.submit(username: "", password: password, remember: false)
        try await until("No SSH key") {
            if case .verify = model.phase { return true }
            return false
        }
        model.trust()
        try await until("SSH rejection did not stop the connection") {
            if case .failed = model.phase { return true }
            return false
        }
        XCTAssertNil(model.desktop)
        XCTAssertEqual(model.attempts, [.local])
        XCTAssertTrue(model.routeFailures[.local]?.contains("refused") == true)
    }

    func testTunneledScreen() async throws {
        try fixture()
        var host = mac
        host.options.tunnel = true
        let model = Session(Launch(mac: host, service: .desktop, only: .local))
        defer { model.close(); try? Vault.remove(host.pinID) }
        await model.prepare()
        XCTAssertTrue(model.askingForSSH)
        model.submit(username: login, password: password, remember: false)
        XCTAssertFalse(model.askingForSSH)
        XCTAssertEqual(model.phase, .login)
        model.submit(username: "", password: password, remember: false)
        try await until("Tunnel did not request host verification") {
            if case .verify = model.phase { return true }
            return false
        }
        XCTAssertNil(model.desktop)
        model.trust()
        try await until("Tunnel did not deliver a desktop") {
            model.desktopChanged()
            return model.phase == .connected && model.desktop?.currentImage != nil
        }
        let screen = try XCTUnwrap(model.desktop)
        XCTAssertNotNil(screen.configuration.transportProvider)
        XCTAssertFalse(model.clipboard?.sharedClipboardEnabled ?? true)
        let old = screen.currentImage
        screen.sendPointerEvent(buttonMask: 1, x: 20, y: 20)
        screen.sendPointerEvent(buttonMask: 0, x: 20, y: 20)
        try await until("No input through tunnel") { screen.currentImage !== old }
    }

    func testDeviceKeyRequiresMatchingPinAndSignedLogin() async throws {
        try fixture()
        var host = mac
        host.username = "orbit-key-test"
        defer { try? Vault.remove(host.pinID) }
        let model = Session(Launch(mac: host, service: .terminal, only: .local))
        defer { model.close() }
        let verifier = DeviceKeyVerifier()
        let key = NIOSSHPrivateKey(ed25519Key: Curve25519.Signing.PrivateKey())
        var enabled = false
        model.saveKeyMode = { account in
            XCTAssertEqual(account, host.username)
            enabled = true
        }
        func verify(_ username: String) {
            verifier.verify(mac: host, route: .local, username: username, key: key) {
                try model.enableVerifiedKey(key)
            }
        }
        verify(host.username)
        XCTAssertNotNil(verifier.issue)
        XCTAssertFalse(enabled)
        model.submit(username: host.username, password: password, remember: false)
        try await until("No SSH fingerprint") {
            if case .verify = model.phase { return true }
            return false
        }
        model.trust()
        try await until("Password login failed") { model.phase == .connected }
        let original = try XCTUnwrap(try Vault.read(host.pinID))
        try Vault.write("changed", to: host.pinID)
        verify(host.username)
        try await until("Host verification stalled") { !verifier.busy }
        XCTAssertNotNil(verifier.issue)
        XCTAssertFalse(enabled)
        try Vault.write(original, to: host.pinID)
        verify("demo")
        try await until("Rejected login stalled") { !verifier.busy }
        XCTAssertNotNil(verifier.issue)
        XCTAssertFalse(enabled)
        XCTAssertEqual(model.phase, .connected)
        verify(host.username)
        try await until("Key verification stalled") { !verifier.busy }
        XCTAssertNil(verifier.issue)
        XCTAssertTrue(enabled)
        XCTAssertTrue(model.usesKey)
        model.start(only: .local)
        try await until("Verified key failed on reconnect") { model.phase == .connected }
    }

    func testSSHVerifyPTYAndHostPin() async throws {
        try fixture()
        let host = mac
        defer { try? Vault.remove(host.pinID) }
        let model = Session(Launch(mac: host, service: .terminal))
        defer { model.close() }
        model.submit(username: login, password: password, remember: false)
        try await until("No SSH fingerprint") {
            if case .verify = model.phase { return true }
            return false
        }
        XCTAssertEqual(model.attempts, [.tailscale, .local])
        XCTAssertNil(try Vault.read(host.pinID))
        model.trust()
        try await until("SSH did not authenticate") { model.phase == .connected }
        let terminal = try XCTUnwrap(model.console?.view)
        let buffer = { String(decoding: terminal.getTerminal().getBufferAsData(), as: UTF8.self) }
        try await until("Missing PTY output") { buffer().contains("SSH test server") }
        model.console?.sizeChanged(source: terminal, newCols: 96, newRows: 34)
        terminal.send(txt: "size\r")
        try await until("Resize was not sent") { buffer().contains("PTY 96x34") }
        terminal.send(txt: "orbit\r")
        try await until("No echo") { buffer().contains("echo orbit") }
        model.start(only: .local)
        try await until("Trusted reconnection failed") { model.phase == .connected }
        XCTAssertEqual(model.attempts, [.local])
        try Vault.write("different host", to: host.pinID)
        model.start(only: .local)
        try await until("Changed key was not rejected") {
            if case .failed(let reason) = model.phase { return reason.contains("host key changed") }
            return false
        }
    }
}
