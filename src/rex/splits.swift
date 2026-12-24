// Copyright (c) 2026-present アクゼスティア
// SPDX-License-Identifier: LicenseRef-rexui-1.0
import AppKit

private struct PositionUpdate {
    var divider: UUID
    var to: CGFloat
    var centred: Bool
}

enum Splits {
    private struct Split {
        let view: NSView
        let id: UUID
        let vertical: Bool
        let frame: CGRect
        let position: CGFloat
        let divider: CGFloat
        let min1: CGFloat, min2: CGFloat
    }

    struct Grow { var top: CGFloat, bottom: CGFloat, left: CGFloat, right: CGFloat }

    private static var updateOK: Bool?

    private static func updateChecked() -> Bool {
        if let ok = updateOK { return ok }
        var ok = false
        if let image = RexImage.find(),
            let meta = image.metadata(rxs(RXN_243), kind: 17, qualified: rxs(RXN_244))
        {
            let names = image.descriptor(of: meta).fieldNames
            let offsets = structFieldOffsets(meta)
            let size = meta.load(fromByteOffset: -8, as: UnsafeRawPointer.self).load(fromByteOffset: 64, as: Int.self)
            ok =
                names == [rxs(RXN_245), rxs(RXN_250), rxs(RXN_254)] && offsets == [0, 16, 24]
                && size == MemoryLayout<PositionUpdate>.size
            if !ok {
                rexLog(
                    "pane area: Rex's divider update is \(names) at \(offsets), \(size) bytes, not rexui's; pane_area_edge off"
                )
            }
        } else {
            rexLog("pane area: Rex's divider update not found; pane_area_edge off")
        }
        updateOK = ok
        return ok
    }

    private static func dividers(_ v: NSView, _ cls: AnyClass, _ out: inout [NSView]) {
        for s in v.subviews {
            if s.isKind(of: cls) { out.append(s) } else { dividers(s, cls, &out) }
        }
    }

    private static func read(_ d: NSView) -> Split? {
        guard let id = field(d, rxs(RXN_245)) as? UUID, let pl = unwrap(field(d, rxs(RXN_246))),
            let axis = field(pl, rxs(RXN_247)), let frame = field(pl, rxs(RXN_248)) as? CGRect,
            let g = field(pl, rxs(RXN_249)), let p = field(g, rxs(RXN_250)) as? CGFloat,
            let len = field(g, rxs(RXN_251)) as? CGFloat,
            let m1 = field(g, rxs(RXN_252)) as? CGFloat,
            let m2 = field(g, rxs(RXN_253)) as? CGFloat
        else { return nil }
        return Split(
            view: d, id: id, vertical: "\(axis)" == "vertical", frame: frame, position: p, divider: len, min1: m1,
            min2: m2)
    }

    private static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 1.5 && abs(a.minY - b.minY) < 1.5 && abs(a.width - b.width) < 1.5
            && abs(a.height - b.height) < 1.5
    }

    private static func plan(_ frame: CGRect, _ g: Grow, _ all: [Split], _ out: inout [(Split, CGFloat)]) -> Bool {
        guard let s = all.first(where: { same($0.frame, frame) }) else { return true }
        let span = s.vertical ? frame.height : frame.width
        let avail = span - s.divider
        let first = avail * s.position
        let second = avail - first
        let nf = first + (s.vertical ? g.top : g.left)
        let ns = second + (s.vertical ? g.bottom : g.right)
        guard nf >= s.min1, ns >= s.min2, nf + ns > 0 else { return false }
        out.append((s, nf / (nf + ns)))
        let a: CGRect
        let b: CGRect
        let ga: Grow
        let gb: Grow
        if s.vertical {
            a = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: first)
            b = CGRect(x: frame.minX, y: frame.minY + first + s.divider, width: frame.width, height: second)
            ga = Grow(top: g.top, bottom: 0, left: g.left, right: g.right)
            gb = Grow(top: 0, bottom: g.bottom, left: g.left, right: g.right)
        } else {
            a = CGRect(x: frame.minX, y: frame.minY, width: first, height: frame.height)
            b = CGRect(x: frame.minX + first + s.divider, y: frame.minY, width: second, height: frame.height)
            ga = Grow(top: g.top, bottom: g.bottom, left: g.left, right: 0)
            gb = Grow(top: g.top, bottom: g.bottom, left: 0, right: g.right)
        }
        return plan(a, ga, all, &out) && plan(b, gb, all, &out)
    }

    private static func tell(_ s: Split, _ position: CGFloat) -> Bool {
        guard let iv = class_getInstanceVariable(type(of: s.view), rxs(RXN_255)) else { return false }
        let off = ivar_getOffset(iv)
        let base = UnsafeRawPointer(Unmanaged.passUnretained(s.view).toOpaque())
        guard let fn = base.load(fromByteOffset: off, as: UnsafeRawPointer?.self), let image = RexImage.find(),
            image.contains(fn)
        else {
            rexLog("pane area: a divider's \(rxs(RXN_255)) isn't Rex's code here; not called")
            return false
        }
        let ctx = base.load(fromByteOffset: off + 8, as: UnsafeRawPointer?.self)
        let updates = [PositionUpdate(divider: s.id, to: position, centred: false)]
        withExtendedLifetime(updates) {
            _ = rx_call_self(fn, ctx, unsafeBitCast(updates, to: UnsafeRawPointer.self), nil)
        }
        return true
    }

    private static func tiled(_ content: NSView) -> [Split] {
        guard let cls = NSClassFromString(rxs(RXN_242)), updateChecked() else { return [] }
        var views: [NSView] = []
        dividers(content, cls, &views)
        let found = views.filter { $0.window != nil && !$0.isHiddenOrHasHiddenAncestor }.compactMap(read)
        guard let root = found.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else {
            return []
        }
        return [root] + found.filter { $0.view.superview === root.view.superview && $0.view !== root.view }
    }

    private static func panes(_ frame: CGRect, _ all: [Split]) -> [CGRect] {
        guard let s = all.first(where: { same($0.frame, frame) }) else { return [frame] }
        let span = s.vertical ? frame.height : frame.width
        let first = (span - s.divider) * s.position
        let off = first + s.divider
        let a =
            s.vertical
            ? CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: first)
            : CGRect(x: frame.minX, y: frame.minY, width: first, height: frame.height)
        let b =
            s.vertical
            ? CGRect(x: frame.minX, y: frame.minY + off, width: frame.width, height: span - off)
            : CGRect(x: frame.minX + off, y: frame.minY, width: span - off, height: frame.height)
        return panes(a, all) + panes(b, all)
    }

    private static let store = UserDefaults(
        suiteName: ProcessInfo.processInfo.environment["REXUI_SUITE"].flatMap { $0.isEmpty ? nil : $0 } ?? "rexui")
    private static var memory = EdgeMemory(store?.dictionary(forKey: "paneEdges"))

    private static let launched: Double = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return ProcessInfo.processInfo.systemUptime }
        let t = info.kp_proc.p_starttime
        return ProcessInfo.processInfo.systemUptime
            - (Date().timeIntervalSince1970 - Double(t.tv_sec) - Double(t.tv_usec) / 1e6)
    }()

    private static func tell(_ all: [Split], _ to: [String: Double], _ why: String) -> Bool {
        let moved = all.filter { to[$0.id.uuidString] != nil }
        var told = 0
        for s in moved where tell(s, to[s.id.uuidString]!) { told += 1 }
        rexLog(
            "pane area: \(why): "
                + moved.map {
                    String(
                        format: "%@ %.4f -> %.4f", String($0.id.uuidString.suffix(4)), $0.position,
                        to[$0.id.uuidString]!)
                }.joined(separator: ", ")
                + (told == moved.count ? "" : " (\(moved.count - told) not told)"))
        return told == moved.count
    }

    static func edges(_ content: NSView, _ g: Grow, dry: Bool) -> Bool {
        let all = tiled(content)
        guard let root = all.first else { return false }
        let now = Dictionary(all.map { ($0.id.uuidString, Double($0.position)) }) { a, _ in a }
        let planned = { () -> [String: Double]? in
            var out: [(Split, CGFloat)] = []
            guard plan(root.frame, g, all, &out) else { return nil }
            return Dictionary(out.map { ($0.0.id.uuidString, Double($0.1)) }) { a, _ in a }
        }
        let sides = [g.top, g.bottom, g.left, g.right]
        let going = sides.indices.filter { abs(sides[$0]) > 0.01 }
        var kept = memory
        var answer = EdgeMemory.Answer.share
        if going.count == 1 {
            let i = going[0]
            let f = root.frame
            let along = panes(f, all).filter { r in
                switch i {
                case 0: return abs(r.minY - f.minY) < 2
                case 1: return abs(r.maxY - f.maxY) < 2
                case 2: return abs(r.minX - f.minX) < 2
                default: return abs(r.maxX - f.maxX) < 2
                }
            }
            answer = kept.change(
                side: i, by: Double(sides[i]), now: now,
                edgePane: Double(along.map { i < 2 ? $0.height : $0.width }.min() ?? 0),
                launching: ProcessInfo.processInfo.systemUptime - launched < 5, plan: planned)
        } else if let to = planned() {
            answer = .tell(to.filter { abs((now[$0.key] ?? $0.value) - $0.value) > 1e-6 })
        }
        if !dry {
            memory = kept
            store?.set(memory.kept, forKey: "paneEdges")
        }
        let why = "edges \(Int(g.top)) \(Int(g.bottom)) \(Int(g.left)) \(Int(g.right)) (top bottom left right)"
        guard case .tell(let to) = answer else {
            if !dry { rexLog("pane area: \(why): shared by every pane") }
            return false
        }
        return dry || tell(all, to, why)
    }

    static func shown(_ content: NSView) {
        guard !memory.notes.isEmpty else { return }
        let all = tiled(content)
        guard !all.isEmpty else { return }
        let answer = memory.shown(now: Dictionary(all.map { ($0.id.uuidString, Double($0.position)) }) { a, _ in a })
        store?.set(memory.kept, forKey: "paneEdges")
        if case .tell(let to) = answer { _ = tell(all, to, "a dock gone while another tab was shown") }
    }
}

@_cdecl("rex_split_edges") public func rexSplitEdges(
    _ content: UnsafeRawPointer, _ top: Double, _ bottom: Double, _ left: Double,
    _ right: Double, _ dry: Bool
) -> Bool {
    let v = Unmanaged<NSView>.fromOpaque(content).takeUnretainedValue()
    return Splits.edges(v, .init(top: top, bottom: bottom, left: left, right: right), dry: dry)
}
