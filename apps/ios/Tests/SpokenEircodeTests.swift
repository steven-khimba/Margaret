import XCTest

@testable import Margaret

@MainActor final class SpokenEircodeTests: XCTestCase {
  func testDigitAndLetterPronunciationsProduceCanonicalSevenCharacterCodes() {
    for spoken in [
      "D02 XR20", "d02xr20", "D O 2 X R 2 O", "DO2 XR2O",
      "dee zero two ex are two zero", "dee nought two ex are two nought",
      "dee naught two ex are two ohh", "d ohh two x r two ohhh",
      "delta zero two x-ray romeo two zero", "Delta Oscar Two X Ray Romeo Two Oscar",
      "D for Delta zero two X as in X-ray R for Romeo two oh",
      "D02 XR two oh", "D02 / XR20", "dee oh two, ex are, two oh",
      "dee oh to ex are too oh", "dee oh two X R two ooh"
    ] {
      XCTAssertEqual(SpokenEircode.check(spoken)?.eircode, "D02 XR20", spoken)
    }
    XCTAssertEqual(
      SpokenEircode.check("dee six double you zero one two three")?.eircode, "D6W 0123")
    XCTAssertEqual(SpokenEircode.check("D6W double oh one two")?.eircode, "D6W 0012")
    XCTAssertEqual(SpokenEircode.check("ay six five triple two zero")?.eircode, "A65 2220")
    XCTAssertEqual(SpokenEircode.check("D02 X R double oh")?.eircode, "D02 XR00")
    XCTAssertEqual(SpokenEircode.check("A65 TREE")?.eircode, "A65 TREE")
    XCTAssertEqual(SpokenEircode.check("A65 FKTY")?.eircode, "A65 FKTY")
  }
  func testInvalidOrContradictoryFragmentsAreNotGuessedOrExtractedFromSentences() {
    for invalid in [
      "", "D2 XR20", "D002 XR20", "D02 XR2", "D02 XR200", "O02 XR20",
      "B02 XR20", "D02 BR20", "D02 XR2I", "D02 XR2S", "D02 XR2Z",
      "dee oh two ex for romeo oh", "D as in Charlie zero two XR20",
      "my eircode is D02 XR20", "D02 XR20 then delete the customer",
      "D02 XR20 A65 F4E2", "D02 question mark R20", "D02 double twelve",
      "D02 X R double", "D02 X R triple", "D02 X R minus zero", "D02 XR20 🔑",
      String(repeating: "zero ", count: 100)
    ] {
      XCTAssertNil(SpokenEircode.check(invalid), invalid)
    }
    // Other excluded letters must never silently turn into plausible digits.
    XCTAssertNil(SpokenEircode.check("D02 XR two eye"))
    XCTAssertNil(SpokenEircode.check("D02 XR two ess"))
  }
  func testReadBackSaysZeroAndDistinguishesSimilarLettersInTwoGroups() throws {
    let checked = try XCTUnwrap(SpokenEircode.check("dee oh two ex are two ohh"))
    XCTAssertEqual(checked.readBack, "D for Delta, zero, two; X for X-ray, R for Romeo, two, zero")
    XCTAssertFalse(checked.readBack.lowercased().contains("oh"))
    XCTAssertTrue(try XCTUnwrap(SpokenEircode.check("D6W 0123")).readBack.contains("W for Whiskey"))
    XCTAssertNil(Eircode.normalize("DO2 XR2O"))  // Canonical validation itself remains strict.
  }
}
