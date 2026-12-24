// Copyright (c) 2026-present アクゼスティア
// SPDX-License-Identifier: LicenseRef-rexui-1.0
#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>

namespace rx::term {

struct CellFit {
    int width = 0, height = 0;
    int baseline = 0;
    double face_width = 0;
    double face_height = 0, face_y = 0;
    double icon = 0, icon_single = 0;
};

inline CellFit cell_fit(double ascent, double descent, double gap, double cap, double advance, int width, int height) {
    CellFit m;
    m.width = width, m.height = height;
    m.face_width = advance;
    m.face_height = ascent + descent + gap;
    const double below = gap / 2 + descent;
    m.baseline = int(std::round(below - (height - m.face_height) / 2));
    m.face_y = m.baseline - below;
    m.icon = m.face_height;
    m.icon_single = (2 * cap + m.face_height) / 3;
    return m;
}

struct GlyphBox {
    double x = 0, y = 0, w = 0, h = 0;
};

struct Fit {
    enum class Size : uint8_t { none, fit, cover, fit_cover1 } size = Size::none;
    bool center = false;
    bool icon = false;
    int max_cells = 2;
    double pad_x = 0, pad_y = 0;
    double rel_w = 1, rel_h = 1, rel_x = 0, rel_y = 0;
    bool center1 = false;
};

constexpr bool is_symbol(char32_t c) {
    return (c >= 0x2190 && c <= 0x21FF) || (c >= 0x2460 && c <= 0x24FF) || (c >= 0x2600 && c <= 0x27BF)
        || (c >= 0xE000 && c <= 0xF8FF) || (c >= 0x1F100 && c <= 0x1F1FF) || (c >= 0x1F300 && c <= 0x1F64F)
        || (c >= 0x1F680 && c <= 0x1F6FF) || (c >= 0xF0000 && c <= 0x10FFFD);
}
constexpr bool is_graphics(char32_t c) {
    return (c >= 0x2500 && c <= 0x259F) || (c >= 0x1FB00 && c <= 0x1FBFF) || (c >= 0x1CC00 && c <= 0x1CEBF)
        || (c >= 0xE0B0 && c <= 0xE0D7);
}

constexpr int fit_cells(char32_t c, int width, char32_t before, char32_t after, bool last) {
    if (width > 1)
        return width;
    if (!is_symbol(c) || last)
        return 1;
    if (is_symbol(before) && !is_graphics(before))
        return 1;
    return after == 0 || after == U' ' || after == 0x2002 ? 2 : 1;
}

constexpr Fit fit_of(char32_t c, bool emoji) {
    Fit f;
    if (emoji) {
        f.size = Fit::Size::cover, f.center = true, f.pad_x = 0.025;
    } else if (c >= 0x276C && c <= 0x2771) {
        f.size = Fit::Size::cover, f.center = f.center1 = true, f.max_cells = 1, f.pad_y = 0.15;
        if (c <= 0x276D)
            f.rel_w = 0.7142857142857143, f.rel_h = 0.8910614525139665, f.rel_x = 0.1428571428571428,
            f.rel_y = 0.0349162011173184;
        else if (c <= 0x276F)
            f.rel_w = 0.9885714285714285, f.rel_h = 0.8910614525139665, f.rel_x = 0.0057142857142857,
            f.rel_y = 0.0125698324022346;
    } else if (c == 0x2630) {
        f.size = Fit::Size::cover, f.center = f.center1 = true, f.icon = true, f.max_cells = 1,
        f.pad_x = f.pad_y = 0.05;
    } else if (((c >= 0xE000 && c <= 0xF8FF) || (c >= 0xF0001 && c <= 0xF1AF0)) && !(c >= 0xE0B0 && c <= 0xE0D7)) {
        f.size = Fit::Size::fit_cover1, f.center = f.center1 = true, f.icon = !(c >= 0xE0A0 && c <= 0xE0A3);
    } else if (is_symbol(c) && !is_graphics(c)) {
        f.size = Fit::Size::fit;
    }
    return f;
}

inline GlyphBox fit_glyph(const Fit& f, GlyphBox g, const CellFit& m, int cells) {
    g.y += m.baseline;
    if (f.size != Fit::Size::none && g.w > 0 && g.h > 0) {
        const int n = std::min(f.max_cells, cells);
        GlyphBox s{0, 0, g.w / f.rel_w, g.h / f.rel_h};
        s.x = g.x - s.w * f.rel_x, s.y = g.y - s.h * f.rel_y;
        auto scale = [&](int across) {
            const double tall = f.icon ? (across > 1 ? m.icon : m.icon_single) : m.face_height;
            return std::min((across - 2 * f.pad_x) * m.face_width / s.w, (1 - 2 * f.pad_y) * tall / s.h);
        };
        double k = scale(n);
        if (f.size == Fit::Size::fit)
            k = std::min(1.0, k);
        else if (f.size == Fit::Size::fit_cover1 && n > 1 && k > 1)
            k = std::max(1.0, scale(1));
        s.x += s.w * (1 - k) / 2, s.y += s.h * (1 - k) / 2, s.w *= k, s.h *= k;
        const double y0 = m.face_y + f.pad_y * m.face_height, y1 = m.face_y + m.face_height * (1 - f.pad_y) - s.h;
        const double span = m.face_width + (n - 1) * m.width;
        const double x0 = f.pad_x * m.face_width, x1 = span - s.w - f.pad_x * m.face_width;
        const double one = m.face_width - s.w - f.pad_x * m.face_width;
        s.y = f.center || y1 < y0 ? (y0 + y1) / 2 : std::max(y0, std::min(s.y, y1));
        s.x = f.center1 ? std::max(x0, (x0 + one) / 2) : f.center ? (x0 + x1) / 2 : std::max(x0, std::min(s.x, x1));
        g = {s.x + s.w * f.rel_x, s.y + s.h * f.rel_y, g.w * k, g.h * k};
    }
    return g;
}

}
