import XCTest
@testable import Macd

final class WelcomePlacementTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let bubble = CGSize(width: 316, height: 360)

    func testHangsUnderAnItemInTheMiddleOfTheMenuBar() {
        let item = CGRect(x: 900, y: 949, width: 120, height: 33)
        let p = WelcomePlacement(item: item, screen: screen, menuBarHeight: 33, bubble: bubble)

        XCTAssertFalse(p.isFallback)
        XCTAssertEqual(p.tipX, 158) // centred under the item
        XCTAssertEqual(p.panelFrame.maxY, 982) // reaches over the menu bar for the halo
        XCTAssertEqual(p.bubbleOrigin.y, 33 + WelcomePlacement.gap)
        XCTAssertEqual(p.panelFrame.minX + p.bubbleOrigin.x + p.tipX!, item.midX)
        XCTAssertEqual(p.itemRect, CGRect(x: item.minX - p.panelFrame.minX, y: 0, width: 120, height: 33))
    }

    func testStaysOnScreenAndSlidesTheTipNearTheRightEdge() {
        let item = CGRect(x: 1440, y: 949, width: 70, height: 33)
        let p = WelcomePlacement(item: item, screen: screen, menuBarHeight: 33, bubble: bubble)

        let bubbleMaxX = p.panelFrame.minX + p.bubbleOrigin.x + bubble.width
        XCTAssertEqual(bubbleMaxX, screen.maxX - WelcomePlacement.edgeInset)
        XCTAssertEqual(p.panelFrame.minX + p.bubbleOrigin.x + p.tipX!, item.midX) // still points at it
        XCTAssertGreaterThanOrEqual(p.panelFrame.maxX, item.maxX)
    }

    func testCentresUnderTheMenuBarWhenTheItemIsHidden() {
        let p = WelcomePlacement(item: nil, screen: screen, menuBarHeight: 33, bubble: bubble)

        XCTAssertTrue(p.isFallback)
        XCTAssertNil(p.itemRect)
        XCTAssertEqual(p.panelFrame.minX + p.bubbleOrigin.x + bubble.width / 2, screen.midX)
        XCTAssertEqual(p.panelFrame.maxY, 982 - 33) // starts under the menu bar
    }

    func testTreatsAnItemOnAnotherScreenAsHidden() {
        let elsewhere = CGRect(x: 3000, y: 949, width: 70, height: 33)
        let p = WelcomePlacement(item: elsewhere, screen: screen, menuBarHeight: 33, bubble: bubble)
        XCTAssertTrue(p.isFallback)
    }
}
