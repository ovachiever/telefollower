import XCTest
@testable import TeleFollower

final class MarkdownScriptCleanerTests: XCTestCase {
    func testMarkdownScriptCleanerKeepsSpokenText() {
        let markdown = """
        ---
        title: Demo
        ---
        # Opening

        - First **line** to say.
        - [Second line](https://example.com) to say.

        ```swift
        print("not spoken")
        ```

        > Final *line*.
        """

        let cleaned = MarkdownScriptCleaner.plainText(from: markdown)

        XCTAssertEqual(cleaned, """
        Opening

        First line to say.
        Second line to say.

        Final line.
        """)
    }
}
