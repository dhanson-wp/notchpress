import Foundation
import Testing
@testable import NPCore

private let laptop = DisplayDescription(id: "laptop", name: "Built-in Retina Display",
                                        frame: CGRect(x: 0, y: 0, width: 1512, height: 982), hasNotch: true)
private let studio = DisplayDescription(id: "studio", name: "Studio Display",
                                        frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440), hasNotch: false, isMain: true)
private let side = DisplayDescription(id: "side", name: "Side Display",
                                      frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080), hasNotch: false)

@Test func preferencesDefaultToEveryDisplayWithPills() {
    let prefs = DisplayPreferences()
    #expect(prefs.showOn == .allDisplays)
    #expect(prefs.style(for: studio) == .pill)
}

@Test func preferencesRoundTripThroughUserDefaults() throws {
    let suite = "DisplayPlacementTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    #expect(DisplayPreferences(defaults: defaults) == DisplayPreferences())
    let prefs = DisplayPreferences(showOn: .builtIn, styles: ["studio": .menuBar, "side": .off])
    prefs.save(to: defaults)
    #expect(DisplayPreferences(defaults: defaults) == prefs)

    // Values from a later version this one doesn't know are ignored, not fatal.
    defaults.set("someday", forKey: DisplayPreferences.showOnKey)
    defaults.set(["studio": "hologram", "side": "hiddenEdge"], forKey: DisplayPreferences.stylesKey)
    let read = DisplayPreferences(defaults: defaults)
    #expect(read.showOn == .allDisplays)
    #expect(read.styles == ["side": .hiddenEdge])
}

@Test func primaryIsTheNotchDisplayElseMain() {
    #expect(DisplayPreferences.primary(of: [studio, laptop]) == laptop)
    #expect(DisplayPreferences.primary(of: [side, studio]) == studio)
    #expect(DisplayPreferences.primary(of: [side]) == side)
    #expect(DisplayPreferences.primary(of: []) == nil)
}

@Test func notchDisplaysAlwaysUseTheNotch() {
    let prefs = DisplayPreferences(styles: ["laptop": .off])
    #expect(prefs.resting(on: [laptop]) == [DisplayPlacement(display: laptop, style: .notch)])
}

@Test func builtInOnlyShowsOnThePrimaryDisplay() {
    let prefs = DisplayPreferences(showOn: .builtIn)
    #expect(prefs.resting(on: [laptop, studio, side]).map(\.display.id) == ["laptop"])
    // A desktop Mac: the main display, in its own style.
    let desk = DisplayPreferences(showOn: .builtIn, styles: ["studio": .hiddenEdge])
    #expect(desk.resting(on: [side, studio]) == [DisplayPlacement(display: studio, style: .hiddenEdge)])
}

@Test func everyDisplayUsesEachDisplaysStyle() {
    let prefs = DisplayPreferences(styles: ["studio": .menuBar, "side": .off])
    let resting = prefs.resting(on: [laptop, studio, side])
    #expect(resting.map(\.display.id) == ["laptop", "studio"])
    #expect(resting.map(\.style) == [.notch, .menuBar])
    #expect(resting.filter(\.style.hasSensor).map(\.display.id) == ["laptop"])
}

@Test func opensOnTheDisplayUnderThePointer() {
    let prefs = DisplayPreferences(styles: ["side": .hiddenEdge])
    let displays = [laptop, studio, side]
    #expect(prefs.target(pointer: CGPoint(x: 2000, y: 700), displays: displays)?.display == studio)
    #expect(prefs.target(pointer: CGPoint(x: -100, y: 1080), displays: displays) == DisplayPlacement(display: side, style: .hiddenEdge))
    // Pushed against the very top edge still counts as on that display.
    #expect(prefs.target(pointer: CGPoint(x: 700, y: 982), displays: displays)?.display == laptop)
}

@Test func fallsBackToThePrimaryWhenThePointerDisplayIsOff() {
    let displays = [laptop, studio, side]
    let off = DisplayPreferences(styles: ["studio": .off])
    #expect(off.target(pointer: CGPoint(x: 2000, y: 700), displays: displays)?.display == laptop)
    let builtIn = DisplayPreferences(showOn: .builtIn)
    #expect(builtIn.target(pointer: CGPoint(x: -100, y: 500), displays: displays)?.display == laptop)
}

@Test func everyDisplayOffStillOpensSomewhere() {
    let prefs = DisplayPreferences(styles: ["studio": .off, "side": .off])
    #expect(prefs.resting(on: [studio, side]).isEmpty)
    #expect(prefs.target(pointer: CGPoint(x: -100, y: 500), displays: [studio, side]) == DisplayPlacement(display: studio, style: .hiddenEdge))
    #expect(prefs.target(pointer: .zero, displays: []) == nil)
}

@Test func menuBarDisplaysAreTargetedButHaveNoSensor() {
    let prefs = DisplayPreferences(styles: ["studio": .menuBar])
    #expect(prefs.target(pointer: CGPoint(x: 2000, y: 700), displays: [laptop, studio]) == DisplayPlacement(display: studio, style: .menuBar))
    #expect(!RestingStyle.menuBar.hasSensor)
}
