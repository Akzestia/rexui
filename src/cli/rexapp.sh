#!/usr/bin/env bash
# Copyright (c) 2026-present アクゼスティア
# SPDX-License-Identifier: LicenseRef-rexui-1.0
set -uo pipefail
best='' newest=-1
for app in "/Applications/Rex.app" "/Applications/Rex Beta.app"; do
    [ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Contents/Info.plist" 2>/dev/null)" = com.superlogical.rex ] || continue
    build=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$app/Contents/Info.plist" 2>/dev/null)
    case $build in '' | *[!0-9]*) build=0 ;; esac
    if [ "$build" -gt "$newest" ]; then best=$app newest=$build; fi
done
[ -n "$best" ] && printf '%s\n' "$best"
