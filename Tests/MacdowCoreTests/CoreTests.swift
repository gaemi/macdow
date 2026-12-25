import CoreGraphics
import Testing
@testable import MacdowCore

@Suite struct SettingsTests {
    @Test func roundTripsThroughDictionary() {
        var s = Settings()
        s.holdModifier = .option
        s.size = .large
        s.windowlessApps = .hide
        s.displayDelayMs = 250
        s.mouseHover = false
        #expect(Settings(dictionary: s.dictionary) == s)
    }

    @Test func ignoresUnknownValuesAndClampsDelay() {
        let s = Settings(dictionary: ["holdModifier": "hyper", "displayDelayMs": 99999, "mouseHover": "false"])
        #expect(s.holdModifier == .command)
        #expect(s.displayDelayMs == 1000)
        #expect(s.mouseHover == false)
    }
}

@Suite struct OrderingTests {
    struct Entry: Equatable {
        var name: String
        var traits: EntryTraits
    }

    func arrange(_ entries: [Entry], scope: SwitcherScope = .allApps, _ settings: Settings = Settings()) -> [String] {
        Ordering.arrange(entries, scope: scope, settings: settings) { $0.traits }.map(\.name)
    }

    @Test func listsMostRecentlyFocusedFirst() {
        let entries = [
            Entry(name: "old", traits: EntryTraits(pid: 1, focusOrder: 1)),
            Entry(name: "new", traits: EntryTraits(pid: 2, focusOrder: 9)),
            Entry(name: "mid", traits: EntryTraits(pid: 1, focusOrder: 5)),
        ]
        #expect(arrange(entries) == ["new", "mid", "old"])
    }

    @Test func entriesThatTieKeepTheirInputOrder() {
        let entries = ["a", "b", "c", "d"].map { Entry(name: $0, traits: EntryTraits(pid: 1, focusOrder: 0, isWindowless: true)) }
        #expect(arrange(entries) == ["a", "b", "c", "d"])
    }

    @Test func putsWindowlessAppsAtTheEndByDefault() {
        let entries = [
            Entry(name: "windowless", traits: EntryTraits(pid: 3, focusOrder: 99, isWindowless: true)),
            Entry(name: "window", traits: EntryTraits(pid: 1, focusOrder: 1)),
            Entry(name: "minimized", traits: EntryTraits(pid: 2, focusOrder: 50, isMinimized: true)),
        ]
        #expect(arrange(entries) == ["minimized", "window", "windowless"])
    }

    @Test func hidesCategoriesTheUserTurnedOff() {
        var settings = Settings()
        settings.minimizedWindows = .hide
        settings.windowlessApps = .hide
        let entries = [
            Entry(name: "windowless", traits: EntryTraits(pid: 3, focusOrder: 99, isWindowless: true)),
            Entry(name: "window", traits: EntryTraits(pid: 1, focusOrder: 1)),
            Entry(name: "minimized", traits: EntryTraits(pid: 2, focusOrder: 50, isMinimized: true)),
        ]
        #expect(arrange(entries, settings) == ["window"])
    }

    @Test func hidingWinsOverShowingAtTheEnd() {
        var settings = Settings()
        settings.minimizedWindows = .atEnd
        settings.hiddenWindows = .hide
        let both = Entry(name: "both", traits: EntryTraits(pid: 1, focusOrder: 1, isMinimized: true, isHidden: true))
        #expect(arrange([both], settings).isEmpty)
    }

    @Test func activeAppScopeKeepsOnlyThatAppsWindows() {
        let entries = [
            Entry(name: "a1", traits: EntryTraits(pid: 1, focusOrder: 3)),
            Entry(name: "b1", traits: EntryTraits(pid: 2, focusOrder: 9)),
            Entry(name: "a2", traits: EntryTraits(pid: 1, focusOrder: 7)),
            Entry(name: "a-windowless", traits: EntryTraits(pid: 1, focusOrder: 8, isWindowless: true)),
        ]
        #expect(arrange(entries, scope: .app(pid: 1)) == ["a2", "a1"])
    }

    @Test func initialSelectionSkipsTheFocusedWindow() {
        #expect(Ordering.initialSelection(count: 3, firstIsFocused: true, backward: false) == 1)
        #expect(Ordering.initialSelection(count: 1, firstIsFocused: true, backward: false) == 0)
        #expect(Ordering.initialSelection(count: 3, firstIsFocused: false, backward: false) == 0)
        #expect(Ordering.initialSelection(count: 3, firstIsFocused: true, backward: true) == 2)
        #expect(Ordering.initialSelection(count: 0, firstIsFocused: true, backward: false) == 0)
    }
}

@Suite struct GridLayoutTests {
    let metrics = GridMetrics.metrics(for: .small, screen: CGSize(width: 1512, height: 982))
    let screen = CGSize(width: 1360, height: 780)

    @Test func keepsEveryTileInsideTheContentAndRowsFromOverlapping() {
        let ratios: [CGFloat?] = Array(repeating: 1.6, count: 23) + [nil, 0.4, 3.5]
        let layout = GridLayout.compute(aspectRatios: ratios, maxSize: screen, metrics: metrics)
        #expect(layout.frames.count == ratios.count)
        #expect(layout.rows.flatMap { $0 } == Array(ratios.indices))
        #expect(layout.contentSize.width <= screen.width)
        let bounds = CGRect(origin: .zero, size: layout.contentSize)
        for frame in layout.frames { #expect(bounds.contains(frame)) }
        for row in layout.rows {
            for (a, b) in zip(row, row.dropFirst()) {
                #expect(layout.frames[a].maxX <= layout.frames[b].minX)
                #expect(layout.frames[a].minY == layout.frames[b].minY)
            }
        }
    }

    @Test func tileHeightDoesNotDependOnTheNumberOfEntries() {
        let few = GridLayout.compute(aspectRatios: [1.5, 1.5], maxSize: screen, metrics: metrics)
        let many = GridLayout.compute(aspectRatios: Array(repeating: 1.5, count: 30), maxSize: screen, metrics: metrics)
        #expect(few.frames[0].height == many.frames[0].height)
        #expect(few.rows.count == 1)
        #expect(many.rows.count > 1)
    }

    @Test func emptyInputProducesAnEmptyLayout() {
        let layout = GridLayout.compute(aspectRatios: [], maxSize: screen, metrics: metrics)
        #expect(layout.frames.isEmpty)
        #expect(layout.move(from: 0, .next) == 0)
    }

    @Test func horizontalMovesWrapAroundTheList() {
        let layout = GridLayout.compute(aspectRatios: Array(repeating: 1.5, count: 4), maxSize: screen, metrics: metrics)
        #expect(layout.move(from: 3, .next) == 0)
        #expect(layout.move(from: 0, .previous) == 3)
        #expect(layout.move(from: 1, .next) == 2)
    }

    @Test func verticalMovesGoToTheNearestTileInTheNeighbouringRow() {
        let layout = GridLayout.compute(aspectRatios: Array(repeating: 1.5, count: 20), maxSize: screen, metrics: metrics)
        #expect(layout.rows.count >= 2)
        let first = layout.rows[0][0]
        let below = layout.move(from: first, .down)
        #expect(layout.rows[1].contains(below))
        #expect(layout.move(from: below, .up) == first)
        #expect(layout.rows[layout.rows.count - 1].contains(layout.move(from: first, .up)))
    }

    @Test func thumbnailsScaleWithTheShorterSideOfTheDisplay() {
        let landscape = GridMetrics.metrics(for: .medium, screen: CGSize(width: 1800, height: 1169))
        let portrait = GridMetrics.metrics(for: .medium, screen: CGSize(width: 1169, height: 1800))
        #expect(landscape == portrait)
        let large = GridMetrics.metrics(for: .large, screen: CGSize(width: 1800, height: 1169))
        #expect(large.thumbnailHeight > landscape.thumbnailHeight)
        let layout = GridLayout.compute(aspectRatios: [1.6], maxSize: screen, metrics: landscape)
        #expect(layout.thumbnailHeight == landscape.thumbnailHeight)
        #expect(layout.frames[0].height == landscape.tileHeight)
    }

    @Test func cornersAreConcentric() {
        let m = GridMetrics.metrics(for: .small, screen: CGSize(width: 1800, height: 1169))
        #expect(m.tileRadius == m.panelRadius - m.panelPadding)
        #expect(m.thumbnailRadius == m.tileRadius - m.tileInset)
        #expect(m.thumbnailRadius > 0)
    }

    @Test func tileWidthStaysBetweenASquareAndTwiceTheHeight() {
        let layout = GridLayout.compute(aspectRatios: [0.2, nil, 1.5, 6], maxSize: screen, metrics: metrics)
        let widths = layout.frames.map { $0.width - metrics.tileInset * 2 }
        #expect(widths[0] == metrics.thumbnailHeight)
        #expect(widths[1] == metrics.thumbnailHeight)
        #expect(widths[2] == (metrics.thumbnailHeight * 1.5).rounded())
        #expect(widths[3] == metrics.thumbnailHeight * 2)
    }

    @Test func verticalMovesStayPutInASingleRow() {
        let layout = GridLayout.compute(aspectRatios: [1.5, 1.5], maxSize: screen, metrics: metrics)
        #expect(layout.move(from: 1, .down) == 1)
    }
}

@Suite struct WindowRulesTests {
    let big = CGSize(width: 800, height: 600)

    @Test func ordinaryWindowsAndDialogsAreListed() {
        #expect(WindowRules.isSwitchTarget(WindowFacts(size: big)))
        #expect(WindowRules.isSwitchTarget(WindowFacts(subrole: "AXDialog", size: big)))
        // A size that could not be read does not count against a window.
        #expect(WindowRules.isSwitchTarget(WindowFacts(size: nil)))
        #expect(WindowRules.isSwitchTarget(WindowFacts(size: big, level: nil)))
    }

    @Test func otherRolesAreNotWindows() {
        #expect(!WindowRules.isSwitchTarget(WindowFacts(role: "AXSheet", size: big)))
        #expect(!WindowRules.isSwitchTarget(WindowFacts(role: nil, size: big)))
    }

    @Test func toolWindowsAreLeftOut() {
        for subrole in ["AXFloatingWindow", "AXSystemFloatingWindow", "AXSystemDialog"] {
            #expect(!WindowRules.isSwitchTarget(WindowFacts(subrole: subrole, size: big, hasWindowButtons: true)))
        }
    }

    @Test func aWindowOfNoKnownKindNeedsWindowButtons() {
        #expect(!WindowRules.isSwitchTarget(WindowFacts(subrole: nil, size: big)))
        #expect(WindowRules.isSwitchTarget(WindowFacts(subrole: nil, size: big, hasWindowButtons: true)))
        #expect(WindowRules.isSwitchTarget(WindowFacts(subrole: "AXUnknown", size: big, hasWindowButtons: true)))
    }

    @Test func tinyWindowsAreLeftOut() {
        #expect(!WindowRules.isSwitchTarget(WindowFacts(size: CGSize(width: 1, height: 1))))
        #expect(!WindowRules.isSwitchTarget(WindowFacts(size: CGSize(width: 500, height: 20))))
        #expect(WindowRules.isSwitchTarget(WindowFacts(size: WindowRules.minimumSize)))
    }

    @Test func aboveTheOrdinaryLevelOnlyAWindowThatTakesOverADisplayIsListed() {
        #expect(!WindowRules.isSwitchTarget(WindowFacts(size: big, level: 3)))
        #expect(WindowRules.isSwitchTarget(WindowFacts(size: big, level: 3, isFullscreen: true)))
        #expect(WindowRules.isSwitchTarget(WindowFacts(size: big, level: 1000, fillsDisplay: true)))
        #expect(!WindowRules.isSwitchTarget(WindowFacts(size: big, level: -1, fillsDisplay: true)))
    }
}
