import XCTest
@testable import GoogleMessages

final class TodoBackupTests: XCTestCase {
    private func sample() -> [TodoItem] {
        [
            TodoItem(conversationID: "c1", messageID: "m1", conversationName: "Mom", sender: "Mom",
                     text: "Call back about Sunday", messageTime: "9:41")!,
            TodoItem(conversationID: "c2", messageID: "fp:abc:12", conversationName: "Alex", sender: "You",
                     text: "Send the photos 📷", messageTime: "Yesterday")!,
        ]
    }

    func testRoundTripWithTheRightPassword() throws {
        let items = sample()
        let data = try TodoBackup.encrypt(items, password: "correct horse battery")
        let back = try TodoBackup.decrypt(data, password: "correct horse battery")
        // Dates are saved to the second, so compare everything else exactly.
        XCTAssertEqual(back.map(\.id), items.map(\.id))
        XCTAssertEqual(back.map(\.text), items.map(\.text))
        XCTAssertEqual(back.map(\.messageID), items.map(\.messageID))
        XCTAssertEqual(back.map(\.sender), items.map(\.sender))
        for (a, b) in zip(back, items) {
            XCTAssertEqual(a.createdAt.timeIntervalSince1970, b.createdAt.timeIntervalSince1970, accuracy: 1)
        }
    }

    func testBackupDoesNotContainPlainText() throws {
        let data = try TodoBackup.encrypt(sample(), password: "correct horse battery")
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("Call back"))
        XCTAssertFalse(text.contains("Mom"))
    }

    func testWrongPasswordIsRefused() throws {
        let data = try TodoBackup.encrypt(sample(), password: "correct horse battery")
        XCTAssertThrowsError(try TodoBackup.decrypt(data, password: "wrong password")) { error in
            XCTAssertEqual(error as? TodoBackup.BackupError, .wrongPassword)
        }
    }

    func testChangedFileIsRefused() throws {
        let data = try TodoBackup.encrypt(sample(), password: "correct horse battery")
        var envelope = try JSONDecoder().decode(TodoBackup.Envelope.self, from: data)
        var sealed = Data(base64Encoded: envelope.sealed)!
        sealed[sealed.count / 2] ^= 0x01
        envelope.sealed = sealed.base64EncodedString()
        let changed = try JSONEncoder().encode(envelope)
        XCTAssertThrowsError(try TodoBackup.decrypt(changed, password: "correct horse battery"))
    }

    func testOtherFilesAreNotBackups() {
        XCTAssertThrowsError(try TodoBackup.decrypt(Data("hello".utf8), password: "x")) { error in
            XCTAssertEqual(error as? TodoBackup.BackupError, .notABackup)
        }
    }

    func testTooFewKeyRoundsAreRefused() throws {
        let data = try TodoBackup.encrypt(sample(), password: "correct horse battery")
        var envelope = try JSONDecoder().decode(TodoBackup.Envelope.self, from: data)
        envelope.iterations = 1_000
        let weak = try JSONEncoder().encode(envelope)
        XCTAssertThrowsError(try TodoBackup.decrypt(weak, password: "correct horse battery")) { error in
            XCTAssertEqual(error as? TodoBackup.BackupError, .notABackup)
        }
    }

    func testEachBackupUsesFreshSalt() throws {
        let a = try JSONDecoder().decode(TodoBackup.Envelope.self,
                                         from: TodoBackup.encrypt(sample(), password: "correct horse battery"))
        let b = try JSONDecoder().decode(TodoBackup.Envelope.self,
                                         from: TodoBackup.encrypt(sample(), password: "correct horse battery"))
        XCTAssertNotEqual(a.salt, b.salt)
        XCTAssertNotEqual(a.sealed, b.sealed)
    }
}

final class TodoItemTests: XCTestCase {
    func testFieldsAreLengthCapped() {
        let item = TodoItem(conversationID: "c", messageID: "m", conversationName: String(repeating: "n", count: 1000),
                            sender: "s", text: String(repeating: "t", count: 10_000), messageTime: "now")!
        XCTAssertEqual(item.text.count, TodoItem.maxText)
        XCTAssertEqual(item.conversationName.count, TodoItem.maxField)
    }

    func testMissingOrHugeIdsAreRejected() {
        XCTAssertNil(TodoItem(conversationID: "", messageID: "m", conversationName: "", sender: "", text: "", messageTime: ""))
        XCTAssertNil(TodoItem(conversationID: "c", messageID: "", conversationName: "", sender: "", text: "", messageTime: ""))
        XCTAssertNil(TodoItem(conversationID: String(repeating: "c", count: 301), messageID: "m",
                              conversationName: "", sender: "", text: "", messageTime: ""))
    }
}
