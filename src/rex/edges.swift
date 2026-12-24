// Copyright (c) 2026-present アクゼスティア
// SPDX-License-Identifier: LicenseRef-rexui-1.0
import Foundation

struct EdgeMemory {
    enum Answer: Equatable {
        case share
        case tell([String: Double])
    }
    struct Note: Equatable { var side: Int, was: [String: Double], then: [String: Double] }
    var notes: [Note] = []
    var out: Set<Int> = []

    private static func same(_ a: [String: Double], _ b: [String: Double]) -> Bool {
        a.count == b.count && a.allSatisfy { k, v in b[k].map { abs($0 - v) < 0.004 } ?? false }
    }
    private static func moved(_ from: [String: Double], _ to: [String: Double]) -> Answer {
        let m = to.filter { k, v in abs((from[k] ?? v) - v) > 1e-6 }
        return m.isEmpty ? .share : .tell(m)
    }

    mutating func change(
        side: Int, by: Double, now: [String: Double], edgePane: Double, launching: Bool = false,
        plan: () -> [String: Double]?
    ) -> Answer {
        if launching {
            if by < 0 { out.insert(side) }
            return .share
        }
        if by < 0 {
            let to = plan()
            notes.removeAll { $0.side == side && Set($0.was.keys) == Set(now.keys) }
            notes.append(Note(side: side, was: now, then: now.merging(to ?? [:]) { $1 }))
            if notes.count > 64 { notes.removeFirst() }
            out.insert(side)
            return to.map { Self.moved(now, $0) } ?? .share
        }
        if let i = notes.firstIndex(where: { $0.side == side && Set($0.was.keys) == Set(now.keys) }) {
            let n = notes.remove(at: i)
            out.remove(side)
            return Self.same(now, n.then) ? Self.moved(now, n.was) : .share
        }
        if out.remove(side) != nil { return .share }
        return by <= edgePane / 2 ? plan().map { Self.moved(now, $0) } ?? .share : .share
    }

    mutating func shown(now: [String: Double]) -> Answer {
        guard let i = notes.firstIndex(where: { !out.contains($0.side) && Set($0.was.keys) == Set(now.keys) }) else {
            return .share
        }
        let n = notes.remove(at: i)
        return Self.same(now, n.then) ? Self.moved(now, n.was) : .share
    }

    init() {}
    init(_ kept: Any?) {
        guard let d = kept as? [String: Any] else { return }
        out = Set(d["out"] as? [Int] ?? [])
        notes = (d["notes"] as? [[String: Any]] ?? []).compactMap { n in
            guard let s = n["side"] as? Int, let w = n["was"] as? [String: Double],
                let t = n["then"] as? [String: Double]
            else { return nil }
            return Note(side: s, was: w, then: t)
        }
    }
    var kept: [String: Any] {
        ["out": Array(out), "notes": notes.map { ["side": $0.side, "was": $0.was, "then": $0.then] as [String: Any] }]
    }
}
