// Copyright (c) 2026-present アクゼスティア
// SPDX-License-Identifier: LicenseRef-rexui-1.0
#import "base/rexui.h"
#import "chrome/chrome.h"

static BOOL hook_no(id, SEL) {
    return NO;
}

static void hook_check(id, SEL) {
    rexui_log(@"updates: Rex's update check is off in Rex UI (Rex itself updates; just app::install after)");
}

static void hook_quiet(id, SEL) {
}

void updates_init(void) {
    Class updater = NSClassFromString(@"SPUUpdater");
    if (!updater) {
        rexui_log(@"updates: no SPUUpdater (Rex's updater not found; nothing turned off)");
        return;
    }
    IMP orig = nullptr;
    for (NSString* sel in @[@"automaticallyChecksForUpdates", @"automaticallyDownloadsUpdates", @"canCheckForUpdates"])
        swizzle(updater, NSSelectorFromString(sel), (IMP)hook_no, &orig);
    swizzle(updater, NSSelectorFromString(@"checkForUpdates"), (IMP)hook_check, &orig);
    swizzle(updater, NSSelectorFromString(@"checkForUpdatesInBackground"), (IMP)hook_quiet, &orig);
    rexui_log(@"updates: Rex's updater off in Rex UI (Rex itself keeps its own)");
}
