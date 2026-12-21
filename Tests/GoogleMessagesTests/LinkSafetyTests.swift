import XCTest
@testable import GoogleMessages

final class LinkSafetyTests: XCTestCase {
    private func check(_ s: String) -> LinkSafety.Report { LinkSafety.check(URL(string: s)!) }

    func testRealSitesHaveNoWarnings() {
        for link in ["https://tools.usps.com/go/TrackConfirmAction?tLabels=9400",
                     "https://www.amazon.com/gp/your-account/order-details",
                     "https://www.chase.com/", "https://www.irs.gov/payments",
                     "https://www.dmv.ca.gov/portal/", "https://en.wikipedia.org/wiki/Mac",
                     "https://groups.google.com/", "https://www.nytimes.com/2026/12/21/x.html",
                     "https://login.microsoftonline.com/", "https://www.bbc.co.uk/news"] {
            XCTAssertEqual(check(link).warnings, [], link)
        }
    }

    func testSiteName() {
        XCTAssertEqual(check("https://tools.usps.com/x").site, "usps.com")
        XCTAssertEqual(check("https://www.bbc.co.uk/").site, "bbc.co.uk")
        XCTAssertEqual(check("https://example.com/").site, "example.com")
    }

    func testFakeDeliveryAndBankSites() {
        XCTAssertTrue(check("https://usps-redelivery.top/track").isSuspicious)
        XCTAssertTrue(check("https://usps.com-track.info/").isSuspicious)
        XCTAssertTrue(check("https://secure-chase-login.com/").isSuspicious)
        XCTAssertTrue(check("https://paypal.account-verify.xyz/").isSuspicious)
        XCTAssertTrue(check("https://apple-id-unlock.com/").isSuspicious)
        XCTAssertTrue(check("https://ups-parcel.help/").isSuspicious)
    }

    func testTollScams() {
        let report = check("https://ezpass-ny-pay.com/invoice")
        XCTAssertTrue(report.isSuspicious)
        XCTAssertTrue(report.warnings.contains { $0.contains("toll") })
    }

    func testTricks() {
        XCTAssertTrue(check("https://www.chase.com@evil.example/").isSuspicious)   // "@" trick
        XCTAssertEqual(check("https://www.chase.com@evil.example/").site, "evil.example")
        XCTAssertTrue(check("https://xn--pple-43d.com/").isSuspicious)             // look-alike letters
        XCTAssertTrue(check("https://192.168.4.20/login").isSuspicious)            // bare number address
        XCTAssertTrue(check("https://bit.ly/3abcd").isSuspicious)                  // shortened link
        XCTAssertTrue(check("http://example.com/").isSuspicious)                   // not secure
        XCTAssertTrue(check("https://example.com:8443/").isSuspicious)             // odd port
    }

    func testShortBrandNamesOnlyMatchWholeWords() {
        // "ups" inside "groups", "chase" inside "purchase", "irs" inside "first" aren't brands.
        XCTAssertNil(LinkSafety.impersonatedBrand(host: "mygroups.example", site: "mygroups.example"))
        XCTAssertNil(LinkSafety.impersonatedBrand(host: "purchase.example", site: "purchase.example"))
        XCTAssertNil(LinkSafety.impersonatedBrand(host: "firstbank.example", site: "firstbank.example"))
        XCTAssertEqual(LinkSafety.impersonatedBrand(host: "ups-track.example", site: "ups-track.example")?.name, "UPS")
    }
}
