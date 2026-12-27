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
    func testTernShellSurvivesDisconnectAndFolderFailure() async throws {
        try fixture()
        let target = mac
        let book = WorkspaceBook(macID: target.id)
        defer { book.clear(); try? Vault.remove(target.pinID) }
        let first = Session(Launch(mac: target, service: .workspaces, only: .local))
        defer { first.close() }
        first.submit(username: login, password: password, remember: false)
        try await until("No first-use verification") {
            if case .verify = first.phase { return true }
            return false
        }
        first.trust()
        let board = try XCTUnwrap(first.workspaces)
        try await until("Inventory missing") { board.inventory != nil && board.busy == nil }
        board.create(name: "Missing", kind: .shell, plan: try AgentLaunch(directory: "~/missing-folder"))
        try await until("Failed folder should be reported") { board.message != nil && board.busy == nil }
        XCTAssertTrue(try book.all().isEmpty)
        board.create(name: "Build", kind: .shell, plan: try AgentLaunch())
        try await until("Shell missing") { board.attached }
        let workspace = try XCTUnwrap(board.selection)
        first.close()
        let next = Session(Launch(mac: target, service: .workspaces, only: .local))
        defer { next.close() }
        next.submit(username: login, password: password, remember: false)
        let reloaded = try XCTUnwrap(next.workspaces)
        try await until("No previous workspace") { reloaded.isRunning(workspace) && reloaded.busy == nil }
        XCTAssertNil(next.console)
        XCTAssertEqual(reloaded.records, [workspace])
        reloaded.open(workspace)
        try await until("Couldn’t resume") { reloaded.attached }
        XCTAssertEqual(reloaded.selection, workspace)
        next.console?.view.send(txt: "end-workspace\r")
        try await until("Workspace didn’t end") { !reloaded.isRunning(workspace) && !reloaded.attached }
    }

    func testTernUsesVerifiedSSHAndReattaches() async throws {
        try fixture()
        let target = mac
        let book = WorkspaceBook(macID: target.id)
        let session = Session(Launch(mac: target, service: .workspaces, only: .local, openOMP: true))
        defer { session.close(); book.clear(); try? Vault.remove(target.pinID) }
        let board = try XCTUnwrap(session.workspaces)
        session.submit(username: login, password: password, remember: false)
        try await until("Host verification") {
            if case .verify = session.phase { return true }
            return false
        }
        XCTAssertNil(board.inventory)
        XCTAssertNil(session.console)
        XCTAssertFalse(session.consumeOMPRequest())
        session.trust()
        try await until("Workspace inventory missing") { board.inventory != nil && board.busy == nil }
        session.requiresUnlock = true
        XCTAssertFalse(session.consumeOMPRequest())
        session.requiresUnlock = false
        XCTAssertTrue(session.consumeOMPRequest())
        XCTAssertFalse(session.consumeOMPRequest())
        XCTAssertTrue(board.inventory?.hasTern == true)
        XCTAssertTrue(board.inventory?.hasTmux == true)
        XCTAssertTrue(board.inventory?.hasOMP == true)
        board.loadModels()
        try await until("Model lookup") { board.busy == nil }
        XCTAssertEqual(board.models.first?.selector, "fixture/studio")
        let plan = try AgentLaunch(surface: .ternPlain, directory: "~/Tests", model: "fixture/studio", resume: .latest)
        board.create(name: "Agent", kind: .agent, plan: plan)
        try await until("Agent did not attach") { board.attached && session.console != nil }
        let record = try XCTUnwrap(board.selection)
        XCTAssertEqual(try book.all(), [record])
        let view = try XCTUnwrap(session.console?.view)
        view.send(txt: "hello\r")
        try await until("PTY did not echo") {
            String(decoding: view.getTerminal().getBufferAsData(), as: UTF8.self).contains("echo hello")
        }
        view.send(txt: "fixture-network-drop\r")
        try await until("Network recovery did not restore the same workspace") {
            session.reconnecting && board.attached && session.console?.view !== view
        }
        session.start(only: .local)
        try await until("The same workspace should reattach") { board.attached && session.console != nil }
        XCTAssertFalse(session.pendingOMP)
        XCTAssertEqual(board.selection?.id, record.id)
        XCTAssertEqual(try book.all().count, 1)
        session.leaveWorkspace()
        try await until("Workspace list should return") { board.busy == nil }
        XCTAssertNil(session.console)
        XCTAssertTrue(board.isRunning(record))
        board.open(record)
        try await until("Existing workspace should open") { board.attached }
        var switched = false
        session.onSwitch = { switched = $0 == .desktop }
        board.openOnMac(record)
        try await until("Handoff to screen") { switched }
        XCTAssertTrue(session.suspended)
        session.resume()
        session.console?.view.send(txt: "end-workspace\r")
        try await until("Exited task must not restart") { session.console == nil && board.busy == nil }
        XCTAssertFalse(board.isRunning(record))
        board.forget(record)
        XCTAssertTrue(try book.all().isEmpty)
    }
}
