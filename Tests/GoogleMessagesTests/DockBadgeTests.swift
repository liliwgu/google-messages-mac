import XCTest
@testable import GoogleMessages

final class DockBadgeTests: XCTestCase {
    func testReadsUnreadCountFromTitle() {
        XCTAssertEqual(DockBadge.unreadCount(in: "(3) Messages"), 3)
        XCTAssertEqual(DockBadge.unreadCount(in: "(120) Messages for web"), 120)
    }

    func testNoBadgeWithoutAPositiveCount() {
        XCTAssertNil(DockBadge.unreadCount(in: "Messages"))
        XCTAssertNil(DockBadge.unreadCount(in: "(0) Messages"))
        XCTAssertNil(DockBadge.unreadCount(in: "(abc) Messages"))
        XCTAssertNil(DockBadge.unreadCount(in: ""))
    }
}
