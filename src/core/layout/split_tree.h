// Copyright (c) 2026-present アクゼスティア
// SPDX-License-Identifier: LicenseRef-rexui-1.0
#pragma once

#include <cstdint>
#include <vector>

namespace rx::layout {

struct Box {
    double x = 0, y = 0, w = 0, h = 0;
};

struct SplitTree {
    struct Node {
        int32_t a = -1, b = -1, parent = -1;
        bool across = false;
        double ratio = 0.5;
    };
    std::vector<Node> nodes;
    int32_t root = -1;

    int32_t pane() {
        nodes.push_back({});
        return static_cast<int32_t>(nodes.size()) - 1;
    }
    int32_t split(int32_t a, int32_t b, bool across, double ratio) {
        nodes.push_back({a, b, -1, across, ratio});
        const int32_t n = static_cast<int32_t>(nodes.size()) - 1;
        at(a).parent = at(b).parent = n;
        return n;
    }

    int32_t split_off(int32_t pane, bool across, bool before, bool balance) {
        const int32_t up = at(pane).parent, made = this->pane();
        const int32_t n = before ? split(made, pane, across, 0.5) : split(pane, made, across, 0.5);
        at(n).parent = up;
        if (up < 0)
            root = n;
        else
            (at(up).a == pane ? at(up).a : at(up).b) = n;
        if (balance) {
            int32_t top = n;
            while (at(top).parent >= 0 && at(at(top).parent).across == across)
                top = at(top).parent;
            even_out(top);
        }
        return made;
    }

    template<class F>
    void each_in_row(int32_t pane, F f) const {
        int32_t top = at(pane).parent;
        if (top < 0)
            return;
        while (at(top).parent >= 0 && at(at(top).parent).across == at(top).across)
            top = at(top).parent;
        row(top, f);
    }
    int32_t first_pane(int32_t n) const { return at(n).a < 0 ? n : first_pane(at(n).a); }

    Box place(int32_t node, Box all, double gap) const {
        const int32_t up = at(node).parent;
        if (up < 0)
            return all;
        const Node& s = at(up);
        Box r = place(up, all, gap);
        const double len = s.across ? r.w : r.h, first = (len - gap) * s.ratio, off = first + gap;
        const bool is_first = s.a == node;
        if (s.across)
            r.x += is_first ? 0 : off, r.w = is_first ? first : len - off;
        else
            r.y += is_first ? 0 : off, r.h = is_first ? first : len - off;
        return r;
    }

  private:
    Node& at(int32_t i) { return nodes[static_cast<size_t>(i)]; }
    const Node& at(int32_t i) const { return nodes[static_cast<size_t>(i)]; }
    template<class F>
    void row(int32_t n, F& f) const {
        f(n);
        for (const int32_t s : {at(n).a, at(n).b})
            if (at(s).a >= 0 && at(s).across == at(n).across)
                row(s, f);
    }
    int even_out(int32_t n) {
        if (at(n).a < 0)
            return 1;
        const bool across = at(n).across;
        auto side = [&](int32_t s) { return at(s).a >= 0 && at(s).across == across ? even_out(s) : 1; };
        const int a = side(at(n).a), b = side(at(n).b);
        at(n).ratio = static_cast<double>(a) / (a + b);
        return a + b;
    }
};

}
