import XCTest
@testable import MarkReaderCoreTests

fileprivate extension MarkdownParserTests {
    @available(*, deprecated, message: "Not actually deprecated. Marked as deprecated to allow inclusion of deprecated tests (which test deprecated functionality) without warnings")
    static nonisolated(unsafe) let __allTests__MarkdownParserTests = [
        ("testDivider", testDivider),
        ("testDividerNotHeading", testDividerNotHeading),
        ("testEmptyAndBlank", testEmptyAndBlank),
        ("testFencedCode", testFencedCode),
        ("testHeadings", testHeadings),
        ("testLists", testLists),
        ("testMixedDocument", testMixedDocument),
        ("testParagraphMerging", testParagraphMerging),
        ("testQuote", testQuote),
        ("testStandaloneImage", testStandaloneImage),
        ("testTable", testTable),
        ("testTableNoTrailingPipe", testTableNoTrailingPipe),
        ("testTableNotTriggeredBySingleRow", testTableNotTriggeredBySingleRow),
        ("testUnclosedFence", testUnclosedFence)
    ]
}
@available(*, deprecated, message: "Not actually deprecated. Marked as deprecated to allow inclusion of deprecated tests (which test deprecated functionality) without warnings")
func __MarkReaderCoreTests__allTests() -> [XCTestCaseEntry] {
    return [
        testCase(MarkdownParserTests.__allTests__MarkdownParserTests)
    ]
}