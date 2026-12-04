// SPDX-License-Identifier: MIT
#pragma once

#include <algorithm>

namespace MetaArrowHold
{
inline constexpr auto configGroup = "Effect-MetaArrowHold";
inline constexpr auto delayKey = "HoldDelay";
inline constexpr int defaultDelay = 350;
inline constexpr int minimumDelay = 100;
inline constexpr int maximumDelay = 2000;

inline int clampDelay(int milliseconds)
{
    return std::clamp(milliseconds, minimumDelay, maximumDelay);
}
}
