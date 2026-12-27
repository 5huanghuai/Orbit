import LocalAuthentication
import Foundation
import Security
import CryptoKit
import NIOSSH

enum Vault {
    struct AccessError: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            "Couldn’t access the iOS Keychain (\(status)). Unlock your device and try again."
        }
    }

    private static func query(_ id: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "app.orbit.macremote.v1",
         kSecAttrAccount as String: id]
    }

    static func read(_ id: String) throws -> String? {
        var request = query(id)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else { throw AccessError(status: status) }
        return value
    }

    static func write(_ value: String, to id: String) throws {
        let request = query(id)
        let values = [kSecValueData as String: Data(value.utf8),
                      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly] as [String: Any]
        var status = SecItemUpdate(request as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(request.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw AccessError(status: status) }
    }

    static func remove(_ id: String) throws {
        let status = SecItemDelete(query(id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AccessError(status: status) }
    }

    static func fingerprint(_ key: NIOSSHPublicKey) -> String {
        let parts = String(openSSHPublicKey: key).split(separator: " ")
        let blob = Data(base64Encoded: String(parts[1]))!
        let digest = Data(SHA256.hash(data: blob)).base64EncodedString()
        return "SHA256:" + digest.replacingOccurrences(of: "=", with: "")
    }
}

extension Vault {
    /// Show a saved indicator without requesting or displaying the password.
    static func containsSecret(_ id: String) -> Bool {
        let context = LAContext()
        context.interactionNotAllowed = true
        var request = query(id)
        request[kSecUseAuthenticationContext as String] = context
        request[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    /// iOS enforces user presence at the Keychain boundary, even on cold launch.
    static func saveSecret(_ data: Data, to id: String, replacing: Bool = true) throws {
        guard let control = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .userPresence, nil
        ) else { throw AccessError(status: errSecParam) }
        var request = query(id)
        request[kSecValueData as String] = data
        request[kSecAttrAccessControl as String] = control
        if replacing { try remove(id) }
        let status = SecItemAdd(request as CFDictionary, nil)
        guard status == errSecSuccess else { throw AccessError(status: status) }
    }

    static func secret(_ id: String, context: LAContext, reason: String) async throws -> Data? {
        try await Task.detached(priority: .userInitiated) {
            context.localizedReason = reason
            var request = query(id)
            request[kSecReturnData as String] = true
            request[kSecUseAuthenticationContext as String] = context
            var result: CFTypeRef?
            let status = SecItemCopyMatching(request as CFDictionary, &result)
            if status == errSecItemNotFound { return nil }
            if status == errSecUserCanceled || status == errSecAuthFailed { throw CancellationError() }
            guard status == errSecSuccess, let data = result as? Data else { throw AccessError(status: status) }
            return data
        }.value
    }

    static func deviceKey(context: LAContext) async throws -> NIOSSHPrivateKey {
        var id = "device.ed25519"
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-orbit-ui-test"),
           let suite = ProcessInfo.processInfo.environment["ORBIT_TEST_LIBRARY"] {
            id = "ui-tests." + suite + ".ed25519"
        }
        #endif
        let raw = try await secret(id, context: context, reason: "Use your Orbit SSH key")
        let identity: Curve25519.Signing.PrivateKey
        if let raw {
            identity = try .init(rawRepresentation: raw)
        } else {
            identity = .init()
            // A concurrent window may already have saved this identity.
            do { try saveSecret(identity.rawRepresentation, to: id, replacing: false) }
            catch let error as AccessError where error.status == errSecDuplicateItem {
                guard let stored = try await secret(id, context: context, reason: "Use your Orbit SSH key") else { throw error }
                return NIOSSHPrivateKey(ed25519Key: try .init(rawRepresentation: stored))
            }
        }
        return NIOSSHPrivateKey(ed25519Key: identity)
    }
}

struct Login: Codable {
    var username: String
    var password: String
}
