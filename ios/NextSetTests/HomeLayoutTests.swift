import CoreGraphics
import Testing
@testable import NextSet

@Suite("Main screen layout")
struct HomeLayoutTests {
    @Test func withoutFoldOnlyTheShapeCounts() {
        #expect(HomeLayout(size: CGSize(width: 393, height: 760), fold: nil) == .stacked)
        #expect(HomeLayout(size: CGSize(width: 669, height: 880), fold: nil) == .stacked)
        #expect(HomeLayout(size: CGSize(width: 870, height: 600), fold: nil) == .columns)
        // Closed iPhone Duo on its side.
        #expect(HomeLayout(size: CGSize(width: 580, height: 390), fold: nil) == .columns)
        // Narrow window that is wider than tall.
        #expect(HomeLayout(size: CGSize(width: 500, height: 400), fold: nil) == .stacked)
    }

    @Test func levelFoldPutsTheDialAboveTheControls() {
        let fold = CGRect(x: 0, y: 400, width: 669, height: 20)
        #expect(HomeLayout(size: CGSize(width: 669, height: 880), fold: fold) == .topBottom(fold: fold))
    }

    @Test func uprightFoldSeparatesTheColumns() {
        let fold = CGRect(x: 460, y: 0, width: 20, height: 600)
        #expect(HomeLayout(size: CGSize(width: 870, height: 600), fold: fold) == .leadingTrailing(fold: fold))
    }

    /// The fold can report no thickness at all.
    @Test func foldWithoutThicknessStillCounts() {
        let fold = CGRect(x: 0, y: 400, width: 669, height: 0)
        #expect(HomeLayout(size: CGSize(width: 669, height: 880), fold: fold) == .topBottom(fold: fold))
    }

    /// A small window beside another app has too little room on one side.
    @Test func foldNearTheEdgeIsIgnored() {
        let fold = CGRect(x: 0, y: 120, width: 669, height: 20)
        #expect(HomeLayout(size: CGSize(width: 669, height: 880), fold: fold) == .stacked)
    }
}
