import XCTest

@testable import Margaret

final class CodeValueTests: XCTestCase {
  func testCodeFormatsPreserveZeroAndRejectGuesses() {
    XCTAssertEqual(
      CodeValue.normalize("dee naught two x ray are two ohh", kind: .eircode), "D02 XR20")
    XCTAssertEqual(CodeValue.preview("dee oh two ex", kind: .eircode), "D02X")
    XCTAssertEqual(CodeValue.normalize("dee six double you eh one two three", kind: .eircode), nil)
    XCTAssertEqual(CodeValue.normalize("D6W A123", kind: .eircode), "D6W A123")
    XCTAssertNil(CodeValue.normalize("D19 A123", kind: .eircode))
    XCTAssertNil(CodeValue.normalize("D02 XR2", kind: .eircode))
    XCTAssertEqual(
      CodeValue.normalize("oh eight seven double one two triple three four", kind: .phone),
      "0871123334")
    XCTAssertEqual(
      CodeValue.normalize(
        "plus three five three eight seven one two three four five six seven", kind: .phone),
      "+353871234567")
    XCTAssertNil(CodeValue.normalize("+0871234567", kind: .phone))
    XCTAssertNil(CodeValue.normalize("one two three", kind: .phone))
    XCTAssertNil(CodeValue.normalize("0871234567123456", kind: .phone))
    XCTAssertNil(CodeValue.normalize("0871234567 maybe", kind: .phone))
    XCTAssertNil(SpokenDigits.parse("double double one"))
  }
  func testPresetListsAndComplexTextStayBoundedAndNeverBecomeAuthority() {
    XCTAssertEqual(IrishAddressPresets.counties.count, 32)
    XCTAssertEqual(IrishAddressPresets.dublinDistricts.count, 22)
    XCTAssertEqual(CodeValue.normalize("County Cork", kind: .county), "Cork")
    XCTAssertEqual(CodeValue.normalize("Co. Down", kind: .county), "Down")
    XCTAssertEqual(CodeValue.normalize("Londonderry", kind: .county), "Derry/Londonderry")
    XCTAssertNil(CodeValue.normalize("Cork or Kerry", kind: .county))
    XCTAssertEqual(CodeValue.normalize("Dublin twenty four", kind: .dublinDistrict), "D24")
    XCTAssertEqual(CodeValue.normalize("Dublin six west", kind: .dublinDistrict), "D6W")
    XCTAssertNil(CodeValue.normalize("Dublin nineteen", kind: .dublinDistrict))
    XCTAssertNil(CodeValue.normalize("4294967311", kind: .dublinDistrict))
    XCTAssertEqual(CodeValue.normalize(" <b>exact text</b> ", kind: .text), "<b>exact text</b>")
    XCTAssertNil(CodeValue.normalize(String(repeating: "x", count: 501), kind: .text))
  }
  func testWireOnlyAcceptsCallerDeltasAndCompletedValidCaptureTools() throws {
    func event(_ json: String) throws -> VoiceWireEvent {
      try JSONDecoder().decode(VoiceWireEvent.self, from: Data(json.utf8))
    }
    let delta =
      #"{"type":"session.input_transcript.delta","event_id":"id","delta":"dee","start_ms":10,"end_ms":20}"#
    XCTAssertEqual(try event(delta).inputFragment?.text, "dee")
    XCTAssertNil(
      try event(delta.replacingOccurrences(of: "input_transcript", with: "output_transcript"))
        .inputFragment)
    XCTAssertNil(
      try event(delta.replacingOccurrences(of: "\"start_ms\":10", with: "\"start_ms\":30"))
        .inputFragment)
    let args =
      #"{"kind":"phone","customer":"This call","value":"0871234567","confirmation_required":true,"capture_id":"token"}"#
    let encoded = try JSONEncoder().encode(args)
    let argumentString = try XCTUnwrap(String(data: encoded, encoding: .utf8))
    let json = """
      {"type":"response.event","event":{"type":"response.output_item.done","item":{
      "type":"function_call","call_id":"tool","name":"show_readback","arguments":\(argumentString)}}}
      """
    XCTAssertTrue(try XCTUnwrap(event(json).captureCall).readback)
    XCTAssertNil(
      try event(
        json.replacingOccurrences(of: "output_item.done", with: "function_call_arguments.delta")
      ).captureCall)
    XCTAssertNil(
      try event(json.replacingOccurrences(of: "capture_id", with: "wrong_key")).captureCall)
  }
}
