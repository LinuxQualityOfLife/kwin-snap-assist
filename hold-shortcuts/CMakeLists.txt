# SPDX-License-Identifier: MIT
cmake_minimum_required(VERSION 3.24)
project(kwin_meta_arrow_hold LANGUAGES CXX)

find_package(Qt6 REQUIRED COMPONENTS DBus Quick Widgets)
find_package(KWin 6.8 REQUIRED)
find_package(KF6KCMUtils REQUIRED)

set(CMAKE_AUTOMOC ON)

add_library(metaarrowhold MODULE metaarrowhold.cpp)
target_compile_features(metaarrowhold PRIVATE cxx_std_20)
target_link_libraries(metaarrowhold PRIVATE KWin::kwin)
set_target_properties(metaarrowhold PROPERTIES PREFIX "")
install(TARGETS metaarrowhold DESTINATION qt-plugins/kwin/effects/plugins)

add_library(kcm_metaarrowhold MODULE metaarrowholdconfig.cpp)
target_link_libraries(kcm_metaarrowhold PRIVATE
    KF6::KCMUtils KF6::ConfigCore KF6::CoreAddons Qt6::DBus Qt6::Widgets)
set_target_properties(kcm_metaarrowhold PROPERTIES PREFIX "")
install(TARGETS kcm_metaarrowhold DESTINATION qt-plugins/kwin/effects/configs)
