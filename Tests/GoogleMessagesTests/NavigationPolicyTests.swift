import XCTest
@testable import GoogleMessages

final class NavigationPolicyTests: XCTestCase {
    private func decide(_ s: String, main: Bool = true) -> NavigationPolicy.Decision {
        NavigationPolicy.decide(url: URL(string: s)!, isMainFrame: main)
    }

    func testGoogleMessagesLoadsInTheWindow() {
        XCTAssertEqual(decide("https://messages.google.com/web/conversations"), .allow)
        XCTAssertEqual(decide("https://accounts.google.com/signin"), .allow)
    }

    func testOtherSitesOpenInTheBrowser() {
        XCTAssertEqual(decide("https://example.com/"), .openExternally)
        XCTAssertEqual(decide("https://messages.google.com.evil.example/"), .openExternally)
        XCTAssertEqual(decide("http://messages.google.com/"), .openExternally)  // never loads without HTTPS
        XCTAssertEqual(decide("mailto:someone@example.com"), .openExternally)
        XCTAssertEqual(decide("tel:+15551234567"), .openExternally)
    }

    func testDangerousSchemesAreBlocked() {
        XCTAssertEqual(decide("javascript:alert(1)"), .block)
        XCTAssertEqual(decide("file:///etc/passwd"), .block)
        XCTAssertEqual(decide("data:text/html,hi"), .block)
        XCTAssertEqual(decide("blob:https://messages.google.com/abc"), .block)
    }

    func testFramesMustBeGoogleOwned() {
        XCTAssertEqual(decide("https://www.gstatic.com/x", main: false), .allow)
        XCTAssertEqual(decide("https://lh3.googleusercontent.com/x", main: false), .allow)
        XCTAssertEqual(decide("https://blob:https://messages.google.com/x", main: false), .block)
        XCTAssertEqual(decide("https://example.com/", main: false), .block)
        XCTAssertEqual(decide("https://notgoogle.com/", main: false), .block)
        XCTAssertEqual(decide("https://google.com.evil.example/", main: false), .block)
        XCTAssertEqual(decide("http://www.gstatic.com/x", main: false), .block)
        XCTAssertEqual(decide("blob:https://messages.google.com/abc", main: false), .allow)
    }
}
