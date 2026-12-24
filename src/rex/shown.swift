// Copyright (c) 2026-present アクゼスティア
// SPDX-License-Identifier: LicenseRef-rexui-1.0
import AppKit

enum Shown {
    private static let containerClass: AnyClass? = NSClassFromString(rxs(RXN_256))
    private static weak var view: NSView?
    private static var configOffset: Int?
    private static var watched = 0..<0
    private static var last = [UInt8]()
    private static weak var lastView: NSView?
    private static var observer: CFRunLoopObserver?

    static func captured() -> Any? {
        if containerClass != nil {
            guard let v = container() else { return nil }
            return unwrap(field(v, rxs(RXN_257)))
        }
        guard let rex = Rex.shared, let src = rex_body_capture() else { return nil }
        return swiftValue(at: src, meta: rex.stack)
    }

    private static func container() -> NSView? {
        guard let cls = containerClass else { return nil }
        let main = NSApp.mainWindow
        if let v = view, v.window != nil, main == nil || v.window === main { return v }
        let windows = (main.map { [$0] } ?? []) + NSApp.orderedWindows.filter { $0.isVisible }
        for w in windows {
            if let root = w.contentView?.superview, let v = find(root, cls) {
                view = v
                return v
            }
        }
        return nil
    }

    private static func find(_ v: NSView, _ cls: AnyClass) -> NSView? {
        if v.isKind(of: cls) { return v }
        for s in v.subviews { if let f = find(s, cls) { return f } }
        return nil
    }

    private static func layout(_ v: NSView) -> Bool {
        if configOffset != nil { return !watched.isEmpty }
        guard let iv = class_getInstanceVariable(type(of: v), rxs(RXN_257)), let cfg = unwrap(field(v, rxs(RXN_257)))
        else { return false }
        configOffset = ivar_getOffset(iv)
        let meta = unsafeBitCast(type(of: cfg) as Any.Type, to: UnsafeRawPointer.self)
        let labels = Mirror(reflecting: cfg).children.map { $0.label ?? "" }
        let offsets = structFieldOffsets(meta)
        guard offsets.count == labels.count, let s = labels.firstIndex(of: rxs(RXN_139)),
            let w = labels.firstIndex(of: rxs(RXN_044)),
            w + 1 < offsets.count, offsets[s] < offsets[w + 1], offsets[s] >= 8
        else {
            rexLog(
                "tabs: \(rxs(RXN_257)) of an unexpected shape (\(labels.count) fields): the tab Rex shows is read on Rex's renders only"
            )
            return false
        }
        watched = offsets[s]..<offsets[w + 1]
        rexLog(
            "tabs: Rex's tab read off its split container (bytes \(watched.lowerBound)..<\(watched.upperBound) of its config, each turn)"
        )
        return true
    }

    private static func turn() {
        guard let v = container(), layout(v), let off = configOffset else { return }
        let base = UnsafeRawPointer(Unmanaged.passUnretained(v).toOpaque()) + off
        guard base.load(as: UInt.self) != 0 else { return }
        let now = UnsafeRawBufferPointer(start: base + watched.lowerBound, count: watched.count)
        if v === lastView, last.elementsEqual(now) { return }
        last = Array(now)
        lastView = v
        Slide.rendered()
        rexui_tabs_rendered()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if let c = Slide.content { Splits.shown(c) } }
    }

    static func start() {
        guard containerClass != nil, observer == nil else { return }
        let o = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 1_999_998) {
            _, _ in turn()
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
        observer = o
    }
}
