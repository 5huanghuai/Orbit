import Foundation
import Network
import NIOCore
import NIOSSH
import NIOTransportServices
import HarborBridge
import Observation

/// Only display locally generated error descriptions, never raw server data.
enum SSHFailure {
    static let denied = "Local Network access is off. Enable it in Settings → Apps → Orbit, then try again."

    static func explain(_ error: Error, port: UInt16, verifying: Bool = false, authenticated: Bool = false) -> String {
        if let network = error as? NWError {
            switch network {
            case .dns:
                return "The Mac’s name didn’t resolve. Use its local IP on Wi-Fi or select its Tailscale address."
            case .posix(.ECONNREFUSED):
                return "Remote Login refused the connection on port \(port). Check Sharing → Remote Login and the SSH port."
            case .posix(.ENETDOWN), .posix(.ENETUNREACH), .posix(.EHOSTUNREACH):
                return "No route to this Mac. Check Wi-Fi, Local Network access and Tailscale."
            case .posix(.EACCES), .posix(.EPERM):
                return "Network access was denied. Check Settings → Apps → Orbit → Local Network and any VPN restrictions."
            case .posix(.ETIMEDOUT):
                return "Remote Login timed out on port \(port). Check the address and network."
            default:
                return "The network connection to port \(port) failed (\(network.errorCode))."
            }
        }
        if let ssh = error as? NIOSSHError {
            switch ssh.type {
            case .keyExchangeNegotiationFailure:
                return "The SSH client and server couldn’t agree on a secure connection. Check for software updates on both devices."
            case .unsupportedVersion, .invalidSSHMessage:
                return "Port \(port) didn’t return a supported SSH response. Check that SSH uses the Remote Login port, usually 22."
            case .channelSetupRejected:
                return "SSH signed in, but the Mac wouldn’t open the requested channel. Check account and forwarding permissions."
            default:
                let stage = authenticated ? "after sign-in" : verifying ? "during sign-in" : "before login"
                return "SSH stopped \(stage) (\(ssh.type))."
            }
        }
        if case ChannelError.connectTimeout = error {
            return "Remote Login timed out on port \(port). Check the address and network."
        }
        if authenticated { return "The SSH connection to the Mac was interrupted." }
        if verifying { return "The Mac ended SSH sign-in. Check your account’s Remote Login access." }
        return "Couldn’t reach Remote Login on port \(port). Check the address, Wi-Fi and Local Network permission."
    }
}
