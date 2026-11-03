import XCTest
@testable import Margaret

final class VoiceAttachmentMessageTests: XCTestCase {
  private func context(_ note: String) -> CallAttachmentDiscussion {
    CallAttachmentDiscussion(context: LearningSelection(customerId: "customer", jobId: "job", contextVersion: 1),
      noteId: "saved-note", filenames: ["Measurements.txt"], destination: "job_note", estimateId: nil,
      reading: CallAttachmentReading(status: "ready", summary: "900 mm supplied."), noteText: note)
  }
  func testShortConfirmedNoteIsIncludedInTheUserMessage() throws {
    let note = "Only estimate the west gate."
    let messages = try VoiceAttachmentMessages.encode(context(note))
    XCTAssertEqual(messages.count, 1)
    let item = try decode(messages[0])
    XCTAssertEqual(item.type, "saved_call_attachment")
    XCTAssertEqual(item.noteText, note)
    XCTAssertEqual(item.noteTextPartCount, 0)
  }
  func testLongUnicodeAndControlTextIsCompleteAndEveryWireMessageRemainsBounded() throws {
    let note = String(repeating: "\u{0001}树🙂", count: 2000)
    XCTAssertLessThanOrEqual(note.utf16.count, 10000)
    let messages = try VoiceAttachmentMessages.encode(context(note))
    XCTAssertGreaterThan(messages.count, 1)
    XCTAssertTrue(messages.allSatisfy { $0.count <= 24_000 })
    let parts = try messages.dropLast().map(decode)
    XCTAssertEqual(parts.map(\.noteText).joined(), note)
    XCTAssertTrue(parts.allSatisfy { $0.type == "saved_call_attachment_note" && $0.noteId == "saved-note" })
    XCTAssertEqual(parts.compactMap(\.index), Array(0..<parts.count))
    XCTAssertTrue(parts.allSatisfy { $0.total == parts.count })
    let final = try decode(XCTUnwrap(messages.last))
    XCTAssertEqual(final.type, "saved_call_attachment")
    XCTAssertEqual(final.noteTextPartCount, parts.count)
    XCTAssertEqual(final.noteText, "")
  }
  private func decode(_ data: Data) throws -> Item {
    let event = try JSONDecoder().decode(Event.self, from: data)
    XCTAssertEqual(event.type, "response.item.create")
    XCTAssertEqual(event.item.role, "user")
    let text = try XCTUnwrap(event.item.content.first?.text)
    return try JSONDecoder().decode(Item.self, from: Data(text.utf8))
  }
  private struct Event: Decodable {
    let type: String
    let item: Message
  }
  private struct Message: Decodable {
    let role: String
    let content: [Content]
  }
  private struct Content: Decodable { let text: String }
  private struct Item: Decodable {
    let type: String
    let noteId: String
    let noteText: String
    let noteTextPartCount: Int?
    let index: Int?
    let total: Int?
  }
}
