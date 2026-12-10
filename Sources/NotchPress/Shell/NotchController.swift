import AppKit
import NPCore
import SwiftUI

/// Owns the notch windows and decides when the notch opens and closes.
final class NotchController {
    let model: NotchModel
    private let panel = NotchPanel()
    /// The hot zones at the top of each display NotchPress is on, keyed by display.
    private var sensors: [String: NotchSensorPanel] = [:]
    /// The small black notches drawn on displays without one, keyed by display.
    private var pills: [String: NotchPillPanel] = [:]
    /// Where the panel opens: chosen when it opens from closed, kept while it's open.
    private var placement: DisplayPlacement?
    private var monitors: [Any] = []
    private var hoverOpenWork: DispatchWorkItem?
    private var hoverCloseWork: DispatchWorkItem?
    private var orderOutWork: DispatchWorkItem?
    private var peekWork: DispatchWorkItem?
    private var dragPasteboardCount = NSPasteboard(name: .drag).changeCount
    /// Set by a press outside the open notch; the notch closes when it's released, unless it became a drag.
    private var closeOnRelease = false
    /// Bumped by every open and close, so a deferred phase change can tell it has been overtaken.
    private var generation = 0
    /// Set when the notch closes with the pointer still on it, so it doesn't spring straight back open.
    private var ignoreHoverUntilExit = false
    /// Set while a sheet, menu, or file picker owned by the notch is up, so losing focus doesn't close it.
    var holdOpen = false
    /// Whether resting the pointer on the notch opens it. Clicking always does.
    var hoverOpens: () -> Bool = { true }
    /// Called after the notch finishes opening by hotkey or command, to focus the editor.
    var onOpened: ((NotchModel.OpenReason) -> Void)?
    var onClosed: (() -> Void)?
    /// Called just before the notch opens from closed or peeking, so the composer can get ready.
    var onWillOpen: (() -> Void)?
    /// Which displays to show on and how. Call `displaysChanged()` after it changes.
    var displayPreferences: () -> DisplayPreferences = { DisplayPreferences(showOn: .builtIn) }
    /// The menu bar icon's frame on screen, for displays where the notch opens from the menu bar.
    var statusItemFrame: () -> CGRect? = { nil }

    init() {
        let screen = NotchGeometry.preferredScreen() ?? NSScreen.screens[0]
        model = NotchModel(geometry: NotchGeometry(screen: screen))
    }

    func install<Root: View>(root: Root) {
        panel.contentView = FirstMouseHostingView(rootView: root)
        panel.onCancel = { [weak self] in self?.close() }
        panel.onResignKey = { [weak self] in self?.panelLostKey() }

        layoutSensors()
        layoutWindows()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.displaysChanged() }
        }
        installMonitors()
    }

    // MARK: Opening and closing

    var isOpen: Bool { model.phase == .expanded }

    func toggle() { isOpen ? close() : open(.hotkey) }

    func open(_ reason: NotchModel.OpenReason) {
        hoverOpenWork?.cancel(); hoverCloseWork?.cancel(); orderOutWork?.cancel(); peekWork?.cancel()
        model.peekMessage = nil
        guard model.phase != .expanded else {
            if reason != .hover, reason != .drag, reason != .notice { model.engaged = true; takeKeyboard(reason) }
            return
        }
        if model.phase == .collapsed { placement = nil }
        onWillOpen?()
        model.reason = reason
        let passive = reason == .hover || reason == .drag || reason == .notice
        model.engaged = !passive
        showPanel(interactive: true)
        generation += 1
        let mine = generation
        // Let the view render its resting state in the fresh window before it springs open.
        DispatchQueue.main.async { [self] in
            guard generation == mine else { return }
            withAnimation(passive ? Motion.open : Motion.openQuick) { model.phase = .expanded }
            if !passive { takeKeyboard(reason) }
        }
        if reason == .notice {
            // Left alone, a notice puts itself away.
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.isOpen, !self.model.engaged, !self.holdOpen, !self.pointerIsOverShape(padding: 20) else { return }
                self.close()
            }
            peekWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 9, execute: work)
        }
    }

    func close() {
        hoverOpenWork?.cancel(); hoverCloseWork?.cancel()
        generation += 1
        guard model.phase != .collapsed else { return }
        ignoreHoverUntilExit = sensors.values.contains { $0.frame.insetBy(dx: -3, dy: -3).contains(NSEvent.mouseLocation) }
        withAnimation(Motion.close) {
            model.phase = .collapsed
            model.isDropTargeted = false
        }
        model.engaged = false
        model.peekMessage = nil
        // Stop taking keystrokes at once, even while the closing animation plays.
        panel.makeFirstResponder(nil)
        scheduleOrderOut()
        onClosed?()
    }

    /// Swells the notch briefly with a message, without taking the keyboard.
    func peek(_ message: PeekMessage, for seconds: TimeInterval = 2.2) {
        guard model.phase != .expanded else {
            model.peekMessage = message
            peekWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                withAnimation(Motion.resize) { self?.model.peekMessage = nil }
            }
            peekWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
            return
        }
        orderOutWork?.cancel(); peekWork?.cancel()
        if model.phase == .collapsed { placement = nil }
        showPanel(interactive: false)
        generation += 1
        let mine = generation
        DispatchQueue.main.async { [self] in
            guard generation == mine else { return }
            withAnimation(Motion.peek) {
                model.peekMessage = message
                model.phase = .peek
            }
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.model.phase == .peek, !self.model.dragInFlight else { return }
            self.close()
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// Call when the person clicks or types in the notch: from then on it stays open until dismissed.
    func engage() {
        model.engaged = true
        hoverCloseWork?.cancel()
        if !panel.isKeyWindow { panel.makeKey() }
    }

    private func takeKeyboard(_ reason: NotchModel.OpenReason) {
        panel.makeKeyAndOrderFront(nil)
        onOpened?(reason)
    }

    private func showPanel(interactive: Bool, tight: Bool = false) {
        layoutWindows(tight: tight)
        panel.ignoresMouseEvents = !interactive
        panel.alphaValue = 1
        panel.orderFrontRegardless()
    }

    private func scheduleOrderOut() {
        orderOutWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.model.phase == .collapsed else { return }
            self.panel.orderOut(nil)
        }
        orderOutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    private func panelLostKey() {
        guard isOpen, !holdOpen else { return }
        // Wait a tick: a menu or sheet of ours may be about to become key.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, self.isOpen, !self.holdOpen else { return }
            // A press outside may be the start of a drag toward the notch; the release decides.
            if self.closeOnRelease || self.model.dragInFlight { return }
            if let key = NSApp.keyWindow, key !== self.panel, key.isVisible { return }
            if self.panel.isKeyWindow { return }
            if self.pointerIsOverShape(padding: 0) { return }
            self.close()
        }
    }

    // MARK: Hover

    private func pointerReachedNotch(on display: String) {
        guard model.phase == .collapsed, hoverOpens(), !ignoreHoverUntilExit else { return }
        hoverOpenWork?.cancel()
        placement = restingPlacement(display)
        showPanel(interactive: false)
        generation += 1
        let mine = generation
        DispatchQueue.main.async { [self] in
            guard generation == mine, model.phase == .collapsed else { return }
            withAnimation(Motion.peek) { model.phase = .peek }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.model.phase == .peek, self.model.peekMessage == nil else { return }
            self.open(.hover)
        }
        hoverOpenWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.hoverDwell, execute: work)
    }

    private func pointerLeftNotch() {
        ignoreHoverUntilExit = false
        hoverOpenWork?.cancel()
        if model.phase == .collapsed { generation += 1; scheduleOrderOut() }
        if model.phase == .peek, model.peekMessage == nil, !model.dragInFlight { close() }
    }

    private func pointerIsOverShape(padding: CGFloat) -> Bool {
        let f = model.shapeFrame
        guard f.width > 0 else { return false }
        let rect = CGRect(x: panel.frame.minX + f.minX, y: panel.frame.maxY - f.maxY, width: f.width, height: f.height)
            .insetBy(dx: -padding, dy: -padding)
        return rect.contains(NSEvent.mouseLocation)
    }

    /// The open notch draws in a large window, most of it transparent. Only the visible shape takes
    /// the pointer; everywhere else clicks and drags go straight through to whatever is underneath,
    /// so a Finder window next to the notch can still be clicked and dragged from.
    private func updateClickThrough() {
        guard panel.isVisible else { return }
        let passThrough: Bool
        switch model.phase {
        case .collapsed: passThrough = true
        case .peek:
            // Only the drop zone changes here; hover and notice peeks keep what they were shown with.
            guard model.dragInFlight else { return }
            passThrough = !pointerIsOverShape(padding: 4)
        case .expanded: passThrough = !pointerIsOverShape(padding: 4)
        }
        // A menu, sheet, or picker owned by the notch keeps the whole window live while it's up.
        let ignore = passThrough && !holdOpen
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
    }

    private func pointerMoved() {
        updateClickThrough()
        guard isOpen, !model.engaged, !holdOpen, !model.dragInFlight, model.reason == .hover else {
            hoverCloseWork?.cancel(); hoverCloseWork = nil
            return
        }
        if pointerIsOverShape(padding: 28) {
            hoverCloseWork?.cancel(); hoverCloseWork = nil
        } else if hoverCloseWork == nil {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.hoverCloseWork = nil
                if self.isOpen, !self.model.engaged, !self.holdOpen, !self.pointerIsOverShape(padding: 28) { self.close() }
            }
            hoverCloseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.hoverGrace, execute: work)
        }
    }

    // MARK: Event monitors

    private func installMonitors() {
        let moved: (NSEvent) -> Void = { [weak self] _ in self?.pointerMoved() }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved], handler: moved) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved], handler: { moved($0); return $0 }) { monitors.append(m) }

        // A click anywhere outside our windows dismisses the notch. A left press waits for its release:
        // if it turns into a drag instead (a file picked up in Finder, say), the open post stays put
        // so the drag can be dropped into it.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
            guard let self else { return }
            self.dragPasteboardCount = NSPasteboard(name: .drag).changeCount
            guard self.isOpen, !self.holdOpen else { return }
            if event.type == .leftMouseDown { self.closeOnRelease = true } else { self.close() }
        }) { monitors.append(m) }

        // A drag that carries content makes the notch offer itself as a target.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged], handler: { [weak self] _ in
            guard let self else { return }
            if !self.model.dragInFlight, NSPasteboard(name: .drag).changeCount != self.dragPasteboardCount {
                self.model.dragInFlight = true
                DropLog.log.notice("drag started phase=\(String(describing: self.model.phase), privacy: .public)")
            }
            if self.model.dragInFlight { self.dragMoved() }
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp], handler: { [weak self] _ in
            guard let self else { return }
            let pendingClose = self.closeOnRelease
            self.closeOnRelease = false
            if self.model.dragInFlight { self.dragEnded() }
            else if pendingClose, self.isOpen, !self.holdOpen { self.close() }
        }) { monitors.append(m) }
    }

    /// The drop zone is only offered when a drag comes close to the notch, and it's withdrawn as soon
    /// as the drag moves on. Everywhere else, a drag must behave as if NotchPress weren't running.
    private func dragMoved() {
        updateClickThrough()
        let pointer = NSEvent.mouseLocation
        let near = Self.dropApproach(model.geometry.notchRect)
        switch model.phase {
        case .collapsed:
            // Any display with a hot zone offers the drop zone; the panel moves to the one being approached.
            guard let display = sensors.first(where: { Self.dropApproach($0.value.notchRect).contains(pointer) })?.key else { return }
            placement = restingPlacement(display)
            orderOutWork?.cancel()
            showPanel(interactive: true, tight: true)
            generation += 1
            let mine = generation
            DispatchQueue.main.async { [self] in
                guard generation == mine, model.phase == .collapsed, model.dragInFlight else { return }
                withAnimation(Motion.peek) { model.phase = .peek }
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }
        case .peek:
            if model.peekMessage == nil, !model.isDropTargeted, !near.insetBy(dx: -60, dy: -60).contains(pointer) { close() }
        case .expanded:
            if model.reason == .drag, !model.engaged, !holdOpen, !pointerIsOverShape(padding: 40) { close() }
        }
    }

    /// The area around a notch where an approaching drag wakes the drop zone.
    private static func dropApproach(_ notch: CGRect) -> CGRect {
        CGRect(x: notch.midX - 300, y: notch.maxY - 170, width: 600, height: 172)
    }

    private func dragEnded() {
        guard model.dragInFlight else { return }
        DropLog.log.notice("drag ended phase=\(String(describing: self.model.phase), privacy: .public) targeted=\(self.model.isDropTargeted)")
        dragPasteboardCount = NSPasteboard(name: .drag).changeCount
        // Give a drop on the notch a moment to be handled before deciding nothing landed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            self.model.dragInFlight = false
            if self.model.phase == .peek, self.model.peekMessage == nil { self.close() }
            // Opened for a drag that was dropped somewhere else: get out of the way.
            else if self.isOpen, self.model.reason == .drag, !self.model.engaged { self.close() }
        }
    }

    // MARK: Displays

    /// Call when displays connect, disconnect, or rearrange, or when the display settings change.
    func displaysChanged() {
        layoutSensors()
        // Stay put while open; when closed, the next open picks the display again.
        if let current = placement, model.phase == .collapsed || NotchGeometry.screen(withID: current.display.id) == nil { placement = nil }
        layoutWindows()
    }

    private func currentDisplays() -> [DisplayDescription] { NSScreen.screens.map(NotchGeometry.describe) }

    private func restingPlacement(_ display: String) -> DisplayPlacement? {
        displayPreferences().resting(on: currentDisplays()).first { $0.display.id == display }
    }

    /// A hot zone on every display NotchPress is on, and a drawn notch on those set to show one.
    private func layoutSensors() {
        var keepSensors = Set<String>(), keepPills = Set<String>()
        for place in displayPreferences().resting(on: currentDisplays()) where place.style.hasSensor {
            guard let screen = NotchGeometry.screen(withID: place.display.id) else { continue }
            let id = place.display.id
            let geometry = NotchGeometry(screen: screen)
            var hot = geometry.notchRect
            if place.style == .hiddenEdge {
                // Nothing drawn, and a menu bar underneath: only claim a sliver at the very top.
                hot = CGRect(x: hot.minX, y: screen.frame.maxY - 5, width: hot.width, height: 5)
            }
            let sensor = sensors[id] ?? makeSensor(for: id)
            sensor.notchRect = geometry.notchRect
            sensor.setFrame(hot, display: true)
            sensor.orderFrontRegardless()
            keepSensors.insert(id)
            if place.style == .pill {
                let pill = pills[id] ?? NotchPillPanel()
                pills[id] = pill
                pill.place(over: geometry.notchRect)
                keepPills.insert(id)
            }
        }
        for (id, sensor) in sensors where !keepSensors.contains(id) { sensor.orderOut(nil); sensors[id] = nil }
        for (id, pill) in pills where !keepPills.contains(id) { pill.orderOut(nil); pills[id] = nil }
    }

    private func makeSensor(for display: String) -> NotchSensorPanel {
        let view = NotchSensorView(frame: .zero)
        view.onEnter = { [weak self] in self?.pointerReachedNotch(on: display) }
        view.onExit = { [weak self] in self?.pointerLeftNotch() }
        view.onClick = { [weak self] in self?.open(.menu) }
        // A drag reaching the notch itself offers the drop zone, even if the drag monitor missed its start.
        view.onDragEnter = { [weak self] in
            guard let self else { return }
            if self.model.phase == .collapsed { self.placement = self.restingPlacement(display) }
            self.model.dragInFlight = true
            self.dragMoved()
        }
        let sensor = NotchSensorPanel(view: view)
        sensors[display] = sensor
        return sensor
    }

    /// The display under the pointer when NotchPress is on it, else its first display.
    private func resolvePlacement() -> DisplayPlacement? {
        if let placement, NotchGeometry.screen(withID: placement.display.id) != nil { return placement }
        placement = displayPreferences().target(pointer: NSEvent.mouseLocation, displays: currentDisplays())
        return placement
    }

    /// Where the notch is centered on `screen`. Opened from the menu bar, it sits toward the menu bar
    /// icon, but never so far that the open notch runs off the screen.
    private func centerX(on screen: NSScreen, style: RestingStyle) -> CGFloat? {
        guard style == .menuBar else { return nil }
        let frame = screen.frame
        var x = frame.maxX - 300
        // The icon is at the same distance from the right edge on every display's menu bar.
        if let item = statusItemFrame(), let home = NSScreen.screens.first(where: { $0.frame.intersects(item) }) {
            x = frame.maxX - (home.frame.maxX - item.midX)
        }
        let half = Self.canvasWidth / 2
        guard frame.width > Self.canvasWidth else { return frame.midX }
        return min(max(x, frame.minX + half), frame.maxX - half)
    }

    private static let canvasWidth: CGFloat = 940

    // MARK: Layout

    /// - Parameter tight: Size the window to the drop zone only, so it covers nothing else on screen.
    private func layoutWindows(tight: Bool = false) {
        let place = resolvePlacement()
        guard let screen = place.flatMap({ NotchGeometry.screen(withID: $0.display.id) }) ?? NotchGeometry.preferredScreen() else { return }
        let geometry = NotchGeometry(screen: screen, centerX: place.flatMap { centerX(on: screen, style: $0.style) })
        if geometry != model.geometry { model.geometry = geometry }
        // Tall enough for long posts, but never taller than the screen can show.
        let fullHeight = min(max(screen.frame.height - 70, 480), 1100)
        let canvas = tight ? CGSize(width: 640, height: 250) : CGSize(width: Self.canvasWidth, height: fullHeight)
        let room = fullHeight - geometry.notchSize.height - 48
        if abs(model.maxContentHeight - room) > 0.5 { model.maxContentHeight = room }
        panel.setFrame(CGRect(x: geometry.centerX - canvas.width / 2, y: screen.frame.maxY - canvas.height,
                              width: canvas.width, height: canvas.height), display: true)
    }
}
