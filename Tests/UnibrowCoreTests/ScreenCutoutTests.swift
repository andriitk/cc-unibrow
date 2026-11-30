import Testing
@testable import UnibrowCore

@Suite struct ScreenCutoutTests {
    @Test func notchesOfEveryMacBookStayNotches() {
        #expect(ScreenCutout.classify(width: 185, height: 32) == .notch) // 14"
        #expect(ScreenCutout.classify(width: 220, height: 38) == .notch) // 16"
        #expect(ScreenCutout.classify(width: 110, height: 26) == .notch) // Larger Text
    }

    @Test func theIslandAreaIsAnIsland() {
        #expect(ScreenCutout.classify(width: 59, height: 40) == .island) // Mac17,13
        #expect(ScreenCutout.classify(width: 70, height: 47.5) == .island)
    }

    @Test func noBandIsNoCutout() {
        #expect(ScreenCutout.classify(width: 0, height: 32) == .none)
        #expect(ScreenCutout.classify(width: 185, height: 0) == .none)
    }
}
