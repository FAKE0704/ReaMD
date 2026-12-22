import XCTest
@testable import MarkReaderCore

/// 有序列表各级的编号写法
final class ListLabelsTests: XCTestCase {
    func testDepthPicksTheStyleAndItComesBackAfterThreeLevels() {
        XCTAssertEqual(ListLabels.ordered(1, depth: 0, delimiter: "."), "1.")
        XCTAssertEqual(ListLabels.ordered(1, depth: 1, delimiter: "."), "a.")
        XCTAssertEqual(ListLabels.ordered(1, depth: 2, delimiter: "."), "i.")
        XCTAssertEqual(ListLabels.ordered(7, depth: 3, delimiter: ")"), "7)")
        XCTAssertEqual(ListLabels.ordered(7, depth: 4, delimiter: ")"), "g)")
    }

    func testLettersGoPastZ() {
        XCTAssertEqual(ListLabels.letters(1), "a")
        XCTAssertEqual(ListLabels.letters(26), "z")
        XCTAssertEqual(ListLabels.letters(27), "aa")
        XCTAssertEqual(ListLabels.letters(28), "ab")
        XCTAssertEqual(ListLabels.letters(52), "az")
        XCTAssertEqual(ListLabels.letters(53), "ba")
    }

    func testRomanNumerals() {
        XCTAssertEqual(ListLabels.roman(1), "i")
        XCTAssertEqual(ListLabels.roman(4), "iv")
        XCTAssertEqual(ListLabels.roman(9), "ix")
        XCTAssertEqual(ListLabels.roman(14), "xiv")
        XCTAssertEqual(ListLabels.roman(40), "xl")
        XCTAssertEqual(ListLabels.roman(90), "xc")
        XCTAssertEqual(ListLabels.roman(400), "cd")
        XCTAssertEqual(ListLabels.roman(1994), "mcmxciv")
        XCTAssertEqual(ListLabels.roman(3999), "mmmcmxcix")
        XCTAssertNil(ListLabels.roman(0))
        XCTAssertNil(ListLabels.roman(4000))
    }

    func testNumbersThatCannotBeWrittenFallBackToDigits() {
        XCTAssertEqual(ListLabels.ordered(4000, depth: 2, delimiter: "."), "4000.")
        XCTAssertEqual(ListLabels.ordered(0, depth: 1, delimiter: "."), "0.")
    }
}
