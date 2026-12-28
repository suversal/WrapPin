enum LocationRuleFormat: String, CaseIterable {
    case module = "Surge / Shadowrocket / Loon"
    case clash = "Clash / Stash / Mihomo"
    case quantumult = "Quantumult X"

    var snippet: String {
        // Avoid keyword, wildcard and suffix matches outside the two named hosts.
        let lines = ["gs-loc.apple.com", "gs-loc-cn.apple.com"].map { host in
            switch self {
            case .module: "DOMAIN,\(host),REJECT"
            case .clash: "- DOMAIN,\(host),REJECT"
            case .quantumult: "host, \(host), reject"
            }
        }
        return (self == .module ? "[Rule]\n" : "") + lines.joined(separator: "\n")
    }
}
