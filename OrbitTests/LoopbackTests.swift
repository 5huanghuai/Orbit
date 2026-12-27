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

@MainActor final class LoopbackTests: XCTestCase {
    let login = "demo"
    let password = ProcessInfo.processInfo.environment["ORBIT_FIXTURE_PASSWORD"] ?? ""
    var mac: Mac {
        let open = ProcessInfo.processInfo.environment["ORBIT_DUO_POSE"] == "open"
        return Mac(name: "Studio", local: "127.0.0.1", tailscale: "127.0.0.2", username: login, screenLogin: .vnc,
                   screenPort: open ? 15992 : 15991, sshPort: open ? 12222 : 12221)
    }

    func fixture() throws {
        try XCTSkipIf(password.isEmpty, "Start the test server with Tools/test.sh.")
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ORBIT_LOOPBACK"] == "1", "Run Tools/test.sh with the loopback fixture.")
    }

    @nonobjc func until(_ message: String, condition: () -> Bool) async throws {
        for _ in 0..<360 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail(message)
        throw CancellationError()
    }

    func beginScreen(_ model: Session, screenPassword: String, save: Bool = false) async throws {
        await model.prepare()
        XCTAssertTrue(model.askingForSSH)
        model.submit(username: login, password: password, remember: false)
        model.submit(username: "", password: screenPassword, remember: save)
        try await until("Expected the SSH fingerprint before any screen data") {
            if case .verify = model.phase { return true }
            return false
        }
        XCTAssertNil(model.desktop)
        model.trust()
    }
}
