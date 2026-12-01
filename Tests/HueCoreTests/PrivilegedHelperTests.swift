import XCTest
import HueIconFS

final class PrivilegedHelperTests: XCTestCase {
    func testRequirementPinsIdentifierAndTeam() {
        XCTAssertEqual(
            PrivilegedHelperXPC.requirement(identifier: "io.github.hina-kura49.hue", teamID: "AB12CD34EF"),
            "anchor apple generic and identifier \"io.github.hina-kura49.hue\" and certificate leaf[subject.OU] = \"AB12CD34EF\"")
    }

    func testRequirementRejectsMalformedTeamIDs() {
        for bad in ["", "ab12cd34ef", "AB12CD34E", "AB12CD34EF1", "AB12CD34E\"", "AB12\" or 1"] {
            XCTAssertNil(PrivilegedHelperXPC.requirement(identifier: "x", teamID: bad), bad)
        }
    }

}
