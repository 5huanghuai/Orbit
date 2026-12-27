import Foundation

/// Display metadata only. No SSH commands or device probes are needed.
enum MacHardware: String, CaseIterable, Identifiable {
    case studio, mini, macBookPro, macBookAir, iMac, macPro, display
    case dgxSpark, hpZGX, acerGN100, asusGX10, dellGB10, gigabyteAtom, lenovoPGX, msiXpert
    var id: String { rawValue }
    static let sparkFamily: [Self] = [.dgxSpark, .hpZGX, .acerGN100, .asusGX10, .dellGB10, .gigabyteAtom, .lenovoPGX, .msiXpert]
    var isSpark: Bool { Self.sparkFamily.contains(self) }

    var title: String {
        switch self {
        case .studio: "Mac Studio"
        case .mini: "Mac mini"
        case .macBookPro: "MacBook Pro"
        case .macBookAir: "MacBook Air"
        case .iMac: "iMac"
        case .macPro: "Mac Pro"
        case .display: "Desktop"
        case .dgxSpark: "NVIDIA DGX Spark"
        case .hpZGX: "HP ZGX Nano G1n"
        case .acerGN100: "Acer Veriton GN100"
        case .asusGX10: "ASUS Ascent GX10"
        case .dellGB10: "Dell Pro Max GB10"
        case .gigabyteAtom: "GIGABYTE AI TOP ATOM"
        case .lenovoPGX: "Lenovo ThinkStation PGX"
        case .msiXpert: "MSI EdgeXpert MS-C931"
        }
    }

    private static func isNanoHost(_ name: Substring) -> Bool {
        let host = name.hasSuffix("ssh") ? name.dropLast(3) : name
        guard host.last?.isNumber == true else { return false }
        return ["zx", "zgx", "zgn"].contains(String(host.dropLast()))
    }

    static func inferred(from names: [String]) -> MacHardware {
        var genericSpark = false
        for name in names {
            let parts = name.prefix { $0 != "." }.lowercased().split { !$0.isLetter && !$0.isNumber }
            let compact = parts.joined()
            if parts.contains("zgx") || compact.contains("zgxnano") || compact.contains("zgnnano") ||
               compact.contains("g1n") && compact.contains("nano") ||
               parts.contains(where: isNanoHost) || isNanoHost(Substring(compact)) { return .hpZGX }
            if compact.contains("gn100") || compact.contains("acerveriton") { return .acerGN100 }
            if compact.contains("gx10") || compact.contains("asusascent") { return .asusGX10 }
            if compact.contains("aitopatom") || compact.contains("atagb10") { return .gigabyteAtom }
            if compact.contains("thinkstationpgx") || parts.contains("pgx") { return .lenovoPGX }
            if compact.contains("edgexpert") || compact.contains("msc931") { return .msiXpert }
            if compact.contains("fcm1253") { return .dellGB10 }
            if parts.contains("spark") || compact.contains("dgxspark") || compact.contains("gb10") || compact.contains("djxspark") {
                for (brand, icon) in [("hp", Self.hpZGX), ("acer", .acerGN100), ("asus", .asusGX10),
                                      ("dell", .dellGB10), ("gigabyte", .gigabyteAtom),
                                      ("lenovo", .lenovoPGX), ("msi", .msiXpert)] where compact.contains(brand) {
                    return icon
                }
                genericSpark = true
            }
        }
        if genericSpark { return .dgxSpark }
        for name in names {
            // Ignore DNS suffixes so an organization name doesn't choose the icon.
            let host = name.prefix { $0 != "." }.lowercased()
            let words = host.split { !$0.isLetter && !$0.isNumber }
            let compact = words.joined()
            if compact.contains("macstudio") { return .studio }
            if compact.contains("macmini") { return .mini }
            if compact.contains("macbookair") || words.contains("mba") { return .macBookAir }
            if compact.contains("macbook") || words.contains("mbp") { return .macBookPro }
            if compact.contains("imac") { return .iMac }
            if compact.contains("macpro") { return .macPro }
            if words.contains("studio") { return .studio }
            if words.contains("mini") { return .mini }
        }
        return .display
    }
}

extension Mac {
    var suggestedHardware: MacHardware {
        MacHardware.inferred(from: [name, local, tailscale])
    }

    var hardware: MacHardware {
        hardwareID.flatMap(MacHardware.init(rawValue:)) ?? suggestedHardware
    }
}
