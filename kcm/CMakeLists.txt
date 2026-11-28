# SPDX-FileCopyrightText: 2026 Paulzgi
# SPDX-License-Identifier: MIT
# Settings page for the Snap Assist KWin script (System Settings -> KWin Scripts -> configure).
# Built and installed by ../install.sh; not needed for the script itself to work.
cmake_minimum_required(VERSION 3.16)
project(kcm_snapassist LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Widgets DBus)
find_package(KF6KCMUtils REQUIRED)
find_package(KF6Config REQUIRED)
find_package(KF6CoreAddons REQUIRED)

add_library(kcm_snapassist MODULE snapassistconfig.cpp)
target_link_libraries(kcm_snapassist PRIVATE
    Qt6::Core Qt6::Gui Qt6::Widgets Qt6::DBus
    KF6::KCMUtils KF6::ConfigCore KF6::CoreAddons)
set_target_properties(kcm_snapassist PROPERTIES PREFIX "")
