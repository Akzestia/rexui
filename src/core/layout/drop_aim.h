// Copyright (c) 2026-present アクゼスティア
// SPDX-License-Identifier: LicenseRef-rexui-1.0
#pragma once

#include <array>
#include <cmath>
#include <cstdint>
#include <span>

#include "core/layout/split_tree.h"

namespace rx::layout {

enum class Side : uint8_t { none, left, right, top, bottom, middle };

struct DropAim {
    static constexpr double kGrip = 18, kGone = 0.05;
    static constexpr double kGap = 14;

    struct Choice {
        int32_t pane = -1;
        Side side = Side::none;
        bool operator==(const Choice&) const = default;
        bool beside() const { return side != Side::none && side != Side::middle; }
    };

    Choice now;
    bool waiting = false;

    Choice move(double x, double y, double t, std::span<const Box> panes, bool split) {
        waiting = false;
        const Choice c = wanted(x, y, panes, split);
        _split = split;
        if (c == now)
            return _off = -1, now;
        if (c.side == Side::none) {
            if (_off < 0)
                _off = t;
            waiting = t - _off < kGone;
            if (waiting)
                return now;
        }
        now = c, _x = x, _y = y, _off = -1;
        return now;
    }
    Choice release(double x, double y, std::span<const Box> panes, bool split) const {
        return wanted(x, y, panes, split);
    }

    static Choice at(double x, double y, std::span<const Box> panes, bool split) {
        Choice c;
        double best = kGap;
        for (size_t i = 0; i < panes.size(); i++) {
            const double d = off(panes[i], x, y);
            if (d < best || (d == 0 && best == 0))
                best = d, c.pane = static_cast<int32_t>(i);
        }
        if (c.pane < 0)
            return c;
        c.side = Side::middle;
        if (!split)
            return c;
        const Box& r = panes[static_cast<size_t>(c.pane)];
        const std::array<double, 4> in = {(x - r.x) / r.w, (r.x + r.w - x) / r.w, (y - r.y) / r.h,
                                          (r.y + r.h - y) / r.h};
        size_t k = 0;
        for (size_t i = 1; i < 4; i++)
            if (in[i] < in[k])
                k = i;
        c.side = std::array{Side::left, Side::right, Side::top, Side::bottom}[k];
        return c;
    }

  private:
    double _x = 0, _y = 0;
    double _off = -1;
    bool _split = false;

    static double off(const Box& r, double x, double y) {
        const double dx = std::fmax(std::fmax(r.x - x, x - r.x - r.w), 0),
                     dy = std::fmax(std::fmax(r.y - y, y - r.y - r.h), 0);
        return std::hypot(dx, dy);
    }
    static bool across(Side s) { return s == Side::left || s == Side::right; }
    Choice wanted(double x, double y, std::span<const Box> panes, bool split) const {
        if (now.side != Side::none && split == _split && std::hypot(x - _x, y - _y) < kGrip)
            return now;
        const Choice c = at(x, y, panes, split);
        return facing(c, panes) ? now : c;
    }
    bool facing(Choice c, std::span<const Box> panes) const {
        if (!now.beside() || !c.beside() || c.pane == now.pane || across(c.side) != across(now.side)
            || c.side == now.side)
            return false;
        const bool first = now.side == Side::right || now.side == Side::bottom;
        const Box &a = panes[static_cast<size_t>(first ? now.pane : c.pane)],
                  &b = panes[static_cast<size_t>(first ? c.pane : now.pane)];
        auto near = [](double p, double q, double by) { return std::fabs(p - q) <= by; };
        return across(c.side) ? near(a.x + a.w, b.x, kGap) && near(a.y, b.y, 2) && near(a.h, b.h, 2)
                              : near(a.y + a.h, b.y, kGap) && near(a.x, b.x, 2) && near(a.w, b.w, 2);
    }
};

}
