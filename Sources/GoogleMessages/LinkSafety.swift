import Foundation

/// Checks a link from a text message for common scam signs before it opens.
///
/// Everything is checked on this Mac from the link's address alone; the link
/// is never sent anywhere to be checked. It catches the usual tricks in scam
/// texts: look-alike letters, a company's name on a website that isn't
/// theirs, shortened links that hide where they go, bare number addresses,
/// cheap web endings that scams favour, and toll or delivery bait.
enum LinkSafety {
    struct Report: Equatable {
        let url: URL
        /// The website's own name, such as "usps.com" for "tools.usps.com".
        let site: String
        /// Plain-language reasons to be careful. Empty when nothing looked wrong.
        let warnings: [String]
        var isSuspicious: Bool { !warnings.isEmpty }
    }

    static func check(_ url: URL) -> Report {
        let host = (url.host ?? "").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let site = siteName(of: host)
        var warnings: [String] = []

        if url.user != nil || url.password != nil {
            warnings.append("The address has an \u{201C}@\u{201D} in it, a trick to make it look like a different website. It really goes to \(host).")
        }
        if isIPAddress(host) {
            warnings.append("It goes to a bare number address instead of a named website.")
        }
        if host.split(separator: ".").contains(where: { $0.hasPrefix("xn--") }) {
            warnings.append("The name uses look-alike letters from another alphabet, a common way to copy a real website's name.")
        }
        if shorteners.contains(site) {
            warnings.append("It's a shortened link, so you can't see where it really goes.")
        }
        if let brand = impersonatedBrand(host: host, site: site) {
            warnings.append("It mentions \(brand.name), but it isn't \(brand.name)'s real website (\(brand.official[0])).")
        }
        let label = site.split(separator: ".").first.map(String.init) ?? site
        if !isGovernment(site), !isKnownBrandSite(site), let word = baitWords.first(where: { label.contains($0) }) {
            warnings.append(word.contains("toll") || word.contains("pass")
                ? "It looks like a toll payment site. Unpaid-toll texts are one of the most common scams; pay only on the website you type in yourself."
                : "The website name contains \u{201C}\(word)\u{201D}, a word scam texts use to look official.")
        }
        if let tld = site.split(separator: ".").last.map(String.init), riskyEndings.contains(tld) {
            warnings.append("It ends in \u{201C}.\(tld)\u{201D}, a cheap web ending that scam texts use a lot.")
        }
        if label.filter({ $0 == "-" }).count >= 3 || label.count >= 30 {
            warnings.append("The website name is unusually long or full of dashes.")
        }
        if url.scheme?.lowercased() == "http" {
            warnings.append("The connection isn't secure (http instead of https).")
        }
        if let port = url.port, port != 443, port != 80 {
            warnings.append("It uses an unusual port number (\(port)).")
        }
        return Report(url: url, site: site.isEmpty ? host : site, warnings: warnings)
    }

    // MARK: - Website names

    /// Second-level endings where the website name has three parts, like bbc.co.uk.
    private static let twoPartEndings: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk", "com.au", "net.au", "org.au", "co.nz", "co.jp", "co.kr",
        "com.br", "com.mx", "com.cn", "com.hk", "com.sg", "co.in", "co.za", "com.tr", "com.tw",
    ]

    /// The registrable name of a host: "tools.usps.com" becomes "usps.com".
    static func siteName(of host: String) -> String {
        if isIPAddress(host) { return host }
        let parts = host.split(separator: ".").map(String.init)
        guard parts.count > 2 else { return host }
        let lastTwo = parts.suffix(2).joined(separator: ".")
        let keep = twoPartEndings.contains(lastTwo) ? 3 : 2
        return parts.suffix(keep).joined(separator: ".")
    }

    static func isIPAddress(_ host: String) -> Bool {
        if host.contains(":") { return true }  // IPv6
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { UInt8($0) != nil }
    }

    private static func isGovernment(_ site: String) -> Bool {
        site.hasSuffix(".gov") || site.hasSuffix(".gov.uk") || site.hasSuffix(".mil")
    }

    // MARK: - Lists

    private static let shorteners: Set<String> = [
        "bit.ly", "tinyurl.com", "t.co", "goo.gl", "is.gd", "ow.ly", "rebrand.ly", "cutt.ly", "t.ly",
        "shorturl.at", "tiny.cc", "rb.gy", "s.id", "buff.ly", "bl.ink", "short.io", "v.gd", "lnkd.in",
        "qrco.de", "tinu.be", "shorturl.gg", "urlz.fr", "clck.ru",
    ]

    private static let riskyEndings: Set<String> = [
        "top", "xyz", "icu", "buzz", "click", "cfd", "sbs", "bond", "cyou", "rest", "lol", "mom", "win",
        "vip", "work", "tk", "ml", "ga", "cf", "gq", "zip", "mov", "support", "help", "live", "life",
        "shop", "online", "site", "info", "cc",
    ]

    private static let baitWords = [
        "toll", "ezpass", "e-zpass", "ezdrive", "fastrak", "sunpass", "redeliver", "reschedule", "parcel",
        "package", "delivery", "verify", "verification", "secure", "login", "signin", "unlock", "suspend",
        "refund", "reward", "claim", "prize", "wallet", "billing", "invoice",
    ]

    struct Brand {
        let name: String
        /// Words that name the brand. Short ones must stand alone between dots or dashes.
        let words: [String]
        let official: [String]
    }

    private static let brands: [Brand] = [
        Brand(name: "USPS", words: ["usps"], official: ["usps.com"]),
        Brand(name: "UPS", words: ["ups"], official: ["ups.com"]),
        Brand(name: "FedEx", words: ["fedex"], official: ["fedex.com"]),
        Brand(name: "DHL", words: ["dhl"], official: ["dhl.com", "dhl.de"]),
        Brand(name: "Amazon", words: ["amazon", "amzn"], official: ["amazon.com", "amazon.ca", "amazon.co.uk", "amzn.to", "a.co"]),
        Brand(name: "PayPal", words: ["paypal"], official: ["paypal.com", "paypal.me"]),
        Brand(name: "Apple", words: ["apple", "icloud", "appleid"], official: ["apple.com", "icloud.com", "apple.co"]),
        Brand(name: "Chase", words: ["chase"], official: ["chase.com"]),
        Brand(name: "Wells Fargo", words: ["wellsfargo"], official: ["wellsfargo.com", "wf.com"]),
        Brand(name: "Bank of America", words: ["bankofamerica", "bofa"], official: ["bankofamerica.com", "bofa.com"]),
        Brand(name: "Citi", words: ["citi", "citibank"], official: ["citi.com", "citibank.com"]),
        Brand(name: "Capital One", words: ["capitalone"], official: ["capitalone.com"]),
        Brand(name: "Venmo", words: ["venmo"], official: ["venmo.com"]),
        Brand(name: "Zelle", words: ["zelle"], official: ["zellepay.com", "zelle.com"]),
        Brand(name: "Netflix", words: ["netflix"], official: ["netflix.com"]),
        Brand(name: "Coinbase", words: ["coinbase"], official: ["coinbase.com"]),
        Brand(name: "Microsoft", words: ["microsoft", "outlook", "office365"],
              official: ["microsoft.com", "live.com", "office.com", "outlook.com", "microsoftonline.com"]),
        Brand(name: "Facebook", words: ["facebook"], official: ["facebook.com", "fb.com", "fb.me"]),
        Brand(name: "Instagram", words: ["instagram"], official: ["instagram.com"]),
        Brand(name: "WhatsApp", words: ["whatsapp"], official: ["whatsapp.com", "wa.me"]),
        Brand(name: "the IRS", words: ["irs"], official: ["irs.gov"]),
        Brand(name: "the DMV", words: ["dmv"], official: ["dmv.gov"]),
        Brand(name: "T-Mobile", words: ["tmobile", "t-mobile"], official: ["t-mobile.com"]),
        Brand(name: "Verizon", words: ["verizon"], official: ["verizon.com", "vzw.com"]),
    ]

    private static func isKnownBrandSite(_ site: String) -> Bool {
        brands.contains { $0.official.contains(site) }
    }

    /// A brand named in the host when the website isn't one of that brand's own.
    static func impersonatedBrand(host: String, site: String) -> Brand? {
        if isGovernment(site) || isKnownBrandSite(site) { return nil }
        let tokens = Set(host.split(whereSeparator: { $0 == "." || $0 == "-" }).map(String.init))
        return brands.first { brand in
            brand.words.contains { word in
                // Long, distinctive names count anywhere ("usps-redelivery"), short ones
                // only on their own ("ups-track"), so "groups" or "purchase" don't match.
                word.count >= 6 || word == "usps" ? host.contains(word) : tokens.contains(word)
            }
        }
    }
}
