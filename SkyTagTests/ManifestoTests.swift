import XCTest
@testable import SkyTag

final class ManifestoTests: XCTestCase {
    func testBundledManifestoHasEverySection() {
        let blocks = ManifestoBlock.load()
        XCTAssertEqual(blocks.first, .title("A Personal Manifesto"))
        let headings = blocks.compactMap { b -> String? in if case .heading(let t) = b { return t } else { return nil } }
        XCTAssertEqual(headings, ["Why I am writing this", "The promise", "The bait", "Four values, one idea",
                                  "Hope is not a strategy", "Being the change", "What I am asking for"])
    }

    func testParsesNumberedAndBulletedItems() {
        let blocks = ManifestoBlock.parse("- one\n2. **two** words\n12.5 percent is a paragraph")
        XCTAssertEqual(blocks, [.item(mark: "•", text: "one"), .item(mark: "2.", text: "**two** words"),
                                .para("12.5 percent is a paragraph")])
    }
}
