// Copyright (c) 2026-present アクゼスティア
// SPDX-License-Identifier: LicenseRef-rexui-1.0
#pragma once

#include <algorithm>
#include <cmath>
#include <numbers>

namespace rx::motion {

struct Bounce {
    double x = 0, v = 0;
    bool hit = false;

    bool still() const { return x == 0 && v == 0; }

    void caught() { hit = false, v = 0; }
    void let_go() { hit = hit || x != 0; }

    double take_in(double step) {
        if (x == 0 || step * x >= 0)
            return step;
        const double back = std::fabs(step) < std::fabs(x) ? step : -x;
        x += back;
        return step - back;
    }
    void pull(double left, double max) {
        const double give = 1 - std::min(std::fabs(x) / max, 1.0);
        x = std::clamp(x + left * give * give, -max, max);
        v = 0;
    }
    bool meet(double left, double dt, double max, double omega) {
        if (hit)
            return false;
        const double vmax = max * omega * std::numbers::e;
        v = std::clamp(v + left / dt, -vmax, vmax);
        return hit = true;
    }
    void step(double dt, double max, double omega, double zeta) {
        for (double t = dt; t > 0; t -= 1.0 / 480) {
            const double h = std::min(t, 1.0 / 480);
            v += (-omega * omega * x - 2 * zeta * omega * v) * h;
            x += v * h;
        }
        x = std::clamp(x, -max, max);
        if (std::fabs(x) < 0.2 && std::fabs(v) < 8)
            x = v = 0;
    }
};

}
