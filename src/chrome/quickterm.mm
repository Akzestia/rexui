// Copyright (c) 2026-present アクゼスティア
// SPDX-License-Identifier: LicenseRef-rexui-1.0
#include <objc/message.h>
#include "chrome/chrome.h"
#include "ui/ui.h"

static IMP orig_order;
static IMP orig_front_regardless, orig_key_front, orig_front;
static int g_showing;
static IMP orig_set_frame_display;
static IMP orig_constrain;
static IMP orig_corner_mask;

@interface RXQuickSlide : NSObject
@property(nonatomic, weak) NSWindow* panel;
@property(nonatomic) NSRect target, from;
@property(nonatomic) NSRect begin;
@property(nonatomic) double start, duration;
@property(nonatomic) bool leaving;
@property(nonatomic) bool turned;
@property(nonatomic, strong) CADisplayLink* link;
- (void)tick:(CADisplayLink*)link;
@end

static RXQuickSlide* g_slide;
static bool g_ours;
static bool g_hide_turn;

static NSScreen* screen_of(NSWindow* w, NSRect r) {
    NSPoint mid = NSMakePoint(NSMidX(r), NSMidY(r));
    for (NSScreen* c in NSScreen.screens)
        if (NSPointInRect(mid, c.frame))
            return c;
    return w.screen ?: NSScreen.mainScreen;
}

static NSString* edge(void) {
    NSString* p = g_config.quick_terminal_position;
    if ([p isEqualToString:@"rex"])
        p = [NSUserDefaults.standardUserDefaults stringForKey:RXNS(RXN_259)] ?: @"off";
    return [@[@"bottom", @"left", @"right"] containsObject:p] ? p : @"top";
}

static NSRect placed(NSWindow* w, NSRect rex) {
    NSString* p = g_config.quick_terminal_position;
    if ([p isEqualToString:@"rex"])
        return rex;
    NSRect vf = screen_of(w, rex).visibleFrame;
    CGFloat m = g_config.quick_terminal_margin;
    CGFloat width = round(MAX(200, MIN(vf.size.width - 2 * m, vf.size.width * g_config.quick_terminal_width / 100)));
    CGFloat height =
        round(MAX(120, MIN(vf.size.height - 2 * m, vf.size.height * g_config.quick_terminal_height / 100)));
    CGFloat x = round(NSMidX(vf) - width / 2), y = round(NSMidY(vf) - height / 2);
    if ([p isEqualToString:@"top"])
        y = NSMaxY(vf) - m - height;
    else if ([p isEqualToString:@"bottom"])
        y = NSMinY(vf) + m;
    else if ([p isEqualToString:@"left"])
        x = NSMinX(vf) + m;
    else if ([p isEqualToString:@"right"])
        x = NSMaxX(vf) - m - width;
    return NSMakeRect(x, y, width, height);
}

static NSRect offscreen(NSWindow* w, NSRect target) {
    NSRect sf = screen_of(w, target).frame, r = target;
    NSString* e = edge();
    if ([e isEqualToString:@"bottom"])
        r.origin.y = NSMinY(sf) - r.size.height;
    else if ([e isEqualToString:@"left"])
        r.origin.x = NSMinX(sf) - r.size.width;
    else if ([e isEqualToString:@"right"])
        r.origin.x = NSMaxX(sf);
    else
        r.origin.y = NSMaxY(sf);
    return r;
}

static void put_frame(NSWindow* w, NSRect r) {
    g_ours = true;
    bool resized = !NSEqualSizes(w.frame.size, r.size);
    ((void (*)(id, SEL, NSRect, BOOL))orig_set_frame_display)(w, @selector(setFrame:display:), r, resized);
    g_ours = false;
}

static void order(NSWindow* w, NSWindowOrderingMode place, NSInteger other) {
    ((void (*)(id, SEL, NSWindowOrderingMode, NSInteger))orig_order)(w, @selector(orderWindow:relativeTo:), place,
                                                                     other);
}

@implementation RXQuickSlide
- (void)tick:(CADisplayLink*)link {
    NSWindow* w = self.panel;
    if (self.start <= 0)
        self.start = link.timestamp;
    double t = self.duration > 0 ? (link.targetTimestamp - self.start) / self.duration : 1;
    if (!w || t >= 1)
        return [self finish];
    static const double in[4] = {0.33, 1, 0.68, 1}, out[4] = {0.32, 0, 0.67, 0};
    double p = curve_at(self.leaving && !self.turned ? out : in, MAX(0, t));
    NSRect a = self.begin, b = self.leaving ? self.from : self.target;
    put_frame(w,
              NSMakeRect(round(a.origin.x + (b.origin.x - a.origin.x) * p),
                         round(a.origin.y + (b.origin.y - a.origin.y) * p), b.size.width, b.size.height));
}
- (void)finish {
    [self.link invalidate];
    self.link = nil;
    if (g_slide == self)
        g_slide = nil;
    NSWindow* w = self.panel;
    if (!w)
        return;
    if (self.leaving)
        order(w, NSWindowOut, 0), pane_styles_focus();
    put_frame(w, self.target);
}
@end

static RXQuickSlide* slide(NSWindow* w, NSRect target, NSRect from, bool leaving, NSRect begin, bool turned) {
    [g_slide.link invalidate];
    RXQuickSlide* s = [RXQuickSlide new];
    s.panel = w, s.target = target, s.from = from, s.leaving = leaving, s.begin = begin, s.turned = turned;
    NSRect end = leaving ? from : target;
    CGFloat span = fabs(target.origin.x - from.origin.x) + fabs(target.origin.y - from.origin.y);
    CGFloat way = fabs(end.origin.x - begin.origin.x) + fabs(end.origin.y - begin.origin.y);
    double full = g_config.quick_terminal_slide_ms / 1000.0;
    s.duration = turned && span > 0 ? MAX(0.08, full * way / span) : full;
    s.start = 0;
    s.link = [screen_of(w, target) displayLinkWithTarget:s selector:@selector(tick:)];
    [s.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    g_slide = s;
    return s;
}

static bool slides(void) {
    return g_config.quick_terminal_slide && g_config.quick_terminal_slide_ms > 0;
}

static void show(NSWindow* self, void (^go)(void)) {
    if (g_showing || !is_quick_terminal(self))
        return go();
    g_showing++;
    RXQuickSlide* now = g_slide.panel == self ? g_slide : nil;
    if (now || !self.isVisible)
        rexui_log([NSString stringWithFormat:@"quick terminal: show%@",
                                             now.leaving ? @", turned round from going"
                                                 : now   ? @", coming in already"
                                                         : @""]);
    if (now.leaving) {
        go();
        slide(self, now.target, now.from, false, self.frame, true);
    } else if (self.isVisible || now) {
        go();
    } else {
        pane_styles_quick_show(self);
        NSRect target = placed(self, self.frame);
        if (!slides()) {
            if (!NSEqualRects(target, self.frame))
                put_frame(self, target);
            go();
        } else {
            NSRect from = offscreen(self, target);
            put_frame(self, from);
            go();
            slide(self, target, from, false, from, false);
        }
    }
    g_showing--;
}

static void hook_order(NSWindow* self, SEL sel, NSWindowOrderingMode place, NSInteger other) {
    if (!is_quick_terminal(self))
        return order(self, place, other);
    RXQuickSlide* now = g_slide.panel == self ? g_slide : nil;
    if (place == NSWindowOut) {
        drawers_window_gone(self);
        if (now.leaving) {
            if (g_hide_turn)
                return;
            rexui_log(@"quick terminal: show, turned round from going (a press while it went)");
            slide(self, now.target, now.from, false, self.frame, true);
            g_showing++;
            ((void (*)(id, SEL, id))orig_key_front)(self, @selector(makeKeyAndOrderFront:), nil);
            g_showing--;
            return;
        }
        if (self.isVisible)
            rexui_log(
                [NSString stringWithFormat:@"quick terminal: hide%@", now ? @", turned round from coming in" : @""]);
        if (!self.isVisible || !slides()) {
            [now.link invalidate];
            if (now)
                g_slide = nil, put_frame(self, now.target);
            order(self, place, other);
            return pane_styles_focus();
        }
        NSRect target = now ? now.target : self.frame;
        slide(self, target, offscreen(self, target), true, self.frame, now != nil);
        g_hide_turn = true;
        dispatch_async(dispatch_get_main_queue(), ^{
            g_hide_turn = false;
        });
        return;
    }
    show(self, ^{
        order(self, place, other);
    });
}

static void hook_front_regardless(NSWindow* self, SEL sel) {
    show(self, ^{
        ((void (*)(id, SEL))orig_front_regardless)(self, sel);
    });
}
static void hook_key_front(NSWindow* self, SEL sel, id sender) {
    show(self, ^{
        ((void (*)(id, SEL, id))orig_key_front)(self, sel, sender);
    });
}
static void hook_front(NSWindow* self, SEL sel, id sender) {
    show(self, ^{
        ((void (*)(id, SEL, id))orig_front)(self, sel, sender);
    });
}

static void hook_set_frame_display(NSWindow* self, SEL sel, NSRect r, BOOL display) {
    if (!g_ours && g_slide.panel == self) {
        NSRect target = placed(self, r);
        g_slide.target = target;
        if (!g_slide.leaving)
            g_slide.from = offscreen(self, target);
        return;
    }
    ((void (*)(id, SEL, NSRect, BOOL))orig_set_frame_display)(self, sel, r, display);
}

static NSRect hook_constrain(NSWindow* self, SEL sel, NSRect r, NSScreen* screen) {
    if (g_slide.panel == self || ![g_config.quick_terminal_position isEqualToString:@"rex"])
        return r;
    return ((NSRect(*)(id, SEL, NSRect, NSScreen*))orig_constrain)(self, sel, r, screen);
}

static bool corners_set(void) {
    return g_config.quick_terminal_radius[0] >= 0;
}

static NSImage* corner_mask(void) {
    static NSImage* cached;
    static double made[4] = {-2, -2, -2, -2};
    const double* r = g_config.quick_terminal_radius;
    if (cached && !memcmp(made, r, sizeof made))
        return cached;
    double tl = r[0], tr = r[1], br = r[2], bl = r[3];
    CGFloat top = ceil(MAX(tl, tr)), bottom = ceil(MAX(bl, br)), left = ceil(MAX(tl, bl)), right = ceil(MAX(tr, br));
    NSSize size = NSMakeSize(left + right + 1, top + bottom + 1);
    NSImage* image = [NSImage
         imageWithSize:size
               flipped:NO
        drawingHandler:^BOOL(NSRect rect) {
            CGFloat w = rect.size.width, h = rect.size.height;
            NSBezierPath* p = [NSBezierPath bezierPath];
            [p moveToPoint:NSMakePoint(bl, 0)];
            [p lineToPoint:NSMakePoint(w - br, 0)];
            if (br > 0)
                [p appendBezierPathWithArcWithCenter:NSMakePoint(w - br, br) radius:br startAngle:270 endAngle:360];
            [p lineToPoint:NSMakePoint(w, h - tr)];
            if (tr > 0)
                [p appendBezierPathWithArcWithCenter:NSMakePoint(w - tr, h - tr) radius:tr startAngle:0 endAngle:90];
            [p lineToPoint:NSMakePoint(tl, h)];
            if (tl > 0)
                [p appendBezierPathWithArcWithCenter:NSMakePoint(tl, h - tl) radius:tl startAngle:90 endAngle:180];
            [p lineToPoint:NSMakePoint(0, bl)];
            if (bl > 0)
                [p appendBezierPathWithArcWithCenter:NSMakePoint(bl, bl) radius:bl startAngle:180 endAngle:270];
            [p closePath];
            [NSColor.blackColor set];
            [p fill];
            return YES;
        }];
    image.capInsets = NSEdgeInsetsMake(top, left, bottom, right);
    image.resizingMode = NSImageResizingModeStretch;
    memcpy(made, r, sizeof made);
    return cached = image;
}

static NSImage* hook_corner_mask(NSWindow* self, SEL sel) {
    if (corners_set())
        return corner_mask();
    return ((NSImage * (*)(id, SEL)) orig_corner_mask)(self, sel);
}

void quick_terminal_corners_sync(void) {
    static double last[4] = {-1, -1, -1, -1};
    if (!memcmp(last, g_config.quick_terminal_radius, sizeof last))
        return;
    memcpy(last, g_config.quick_terminal_radius, sizeof last);
    SEL changed = NSSelectorFromString(@"_cornerMaskChanged");
    for (NSWindow* w in NSApp.windows)
        if (is_quick_terminal(w) && [w respondsToSelector:changed]) {
            ((void (*)(id, SEL))objc_msgSend)(w, changed);
            [w invalidateShadow];
        }
}

void quick_terminal_init(void) {
    Class panel = NSClassFromString(RXNS(RXN_258));
    if (!panel) {
        rexui_log(@"quick terminal: Rex's panel class not found (quick_terminal_position and _slide have no effect)");
        return;
    }
    swizzle(panel, @selector(orderWindow:relativeTo:), (IMP)hook_order, &orig_order);
    swizzle(panel, @selector(orderFrontRegardless), (IMP)hook_front_regardless, &orig_front_regardless);
    swizzle(panel, @selector(makeKeyAndOrderFront:), (IMP)hook_key_front, &orig_key_front);
    swizzle(panel, @selector(orderFront:), (IMP)hook_front, &orig_front);
    swizzle(panel, @selector(setFrame:display:), (IMP)hook_set_frame_display, &orig_set_frame_display);
    swizzle(panel, @selector(constrainFrameRect:toScreen:), (IMP)hook_constrain, &orig_constrain);
    swizzle(panel, NSSelectorFromString(@"_cornerMask"), (IMP)hook_corner_mask, &orig_corner_mask);
}
