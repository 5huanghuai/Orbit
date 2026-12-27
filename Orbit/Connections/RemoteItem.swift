import Foundation
import NIOCore
import NIOSSH

enum FileIssue: LocalizedError, Equatable {
    case unavailable, timeout, invalid, invalidName, unsupported, changed, limit, collision, missing, denied, server(UInt32)
    var errorDescription: String? {
        switch self {
        case .unavailable: "SFTP is unavailable. Check that Remote Login allows SFTP for this account, then reconnect."
        case .timeout: "The file service stopped responding. Reconnect and try again."
        case .invalid: "The file service returned an invalid response."
        case .invalidName: "A filename can’t be copied safely. Choose another name."
        case .unsupported: "Only regular files and folders can be copied. Symbolic links and special files are excluded."
        case .changed: "The source changed during the transfer. Refresh and try again."
        case .limit: "This folder is too large or deeply nested. Choose a smaller group of items."
        case .collision: "That name is already in use. Choose another name."
        case .missing: "The item couldn’t be found. Refresh the folder and try again."
        case .denied: "This account doesn’t have access to that item. Check the folder permissions on the device."
        case .server(let code): "The device couldn’t complete this file operation (SFTP \(code)). Check access and available storage."
        }
    }
}

struct RemoteItem: Identifiable, Hashable, Sendable {
    enum Kind: Sendable { case file, folder, link, other }
    let name: String
    let kind: Kind
    let size: UInt64?
    let modified: Date?
    var id: Data { Data(name.utf8) } // Case and Unicode normalization can differ on Linux.
    var folder: Bool { kind == .folder }
    var transferable: Bool { kind == .file || folder }

    static func child(_ name: String, of directory: String) throws -> String {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"),
              !name.utf8.contains(0), name.utf8.count <= 255 else { throw FileIssue.invalidName }
        let full = directory == "/" ? "/" + name : directory + "/" + name
        guard full.utf8.count <= 16_384 else { throw FileIssue.limit }
        return full
    }
}
