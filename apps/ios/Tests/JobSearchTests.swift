import XCTest

@testable import Margaret

final class JobSearchTests: XCTestCase {
  private let jobs = [
    Job(
      id: "gate", title: "Repair the side gate", customer: "Conor Byrne",
      site: "Naas, Co. Kildare, W91 Y04D", status: "enquiry"),
    Job(
      id: "hall", title: "Paint the hall", customer: "Sinéad Murphy",
      site: "Dublin 2, D02 XR20", status: "enquiry")
  ]

  func testBlankQueryPreservesEveryJobAndItsOrder() {
    XCTAssertEqual(JobSearch.results(in: jobs, query: " \n\t "), jobs)
    XCTAssertEqual(JobSearch.results(in: [], query: "gate"), [])
  }

  func testFindsTitlesCustomersAndAddressesIgnoringCaseAndAccents() {
    XCTAssertEqual(JobSearch.results(in: jobs, query: "GATE").map(\.id), ["gate"])
    XCTAssertEqual(JobSearch.results(in: jobs, query: "sinead").map(\.id), ["hall"])
    XCTAssertEqual(JobSearch.results(in: jobs, query: "Kildare").map(\.id), ["gate"])
    XCTAssertEqual(JobSearch.results(in: jobs, query: "ＰＡＩＮＴ").map(\.id), ["hall"])
  }

  func testAllWordsMustMatchAndMaySpanFields() {
    XCTAssertEqual(
      JobSearch.results(in: jobs, query: "  sinead\n paint  dublin ").map(\.id), ["hall"])
    XCTAssertTrue(JobSearch.results(in: jobs, query: "gate murphy").isEmpty)
    XCTAssertTrue(JobSearch.results(in: jobs, query: "paintgate").isEmpty)
  }

  func testEircodesWorkWithOrWithoutSpaces() {
    for query in ["w91y04d", "W91 Y04D", "d02xr20", "D02 XR20"] {
      XCTAssertEqual(JobSearch.results(in: jobs, query: query).count, 1)
    }
  }

  func testFilteringCannotIncludeJobsOutsideTheProvidedListOrSearchInternalIDs() {
    var archived = jobs[1]
    archived.archivedAt = "2026-11-03T12:00:00Z"
    XCTAssertTrue(JobSearch.results(in: [jobs[0]], query: "Murphy").isEmpty)
    XCTAssertEqual(JobSearch.results(in: [archived], query: "Murphy"), [archived])
    XCTAssertTrue(JobSearch.results(in: jobs, query: "enquiry").isEmpty)
    let internalReference = Job(id: "private-reference", title: "Repair gate", customer: "Conor",
                                site: "Naas", status: "enquiry")
    XCTAssertTrue(JobSearch.results(in: [internalReference], query: "private-reference").isEmpty)
    XCTAssertTrue(JobSearch.results(in: jobs, query: "hall gate").isEmpty)
    XCTAssertEqual(JobSearch.results(in: jobs, query: ""), jobs)
  }
}
