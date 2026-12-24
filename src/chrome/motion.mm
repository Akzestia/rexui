// Copyright (c) 2026-present アクゼスティア
// SPDX-License-Identifier: LicenseRef-rexui-1.0
#include <vector>

#include "chrome/chrome.h"

static BOOL (*orig_reduce_motion)(id, SEL);
static BOOL hook_reduce_motion(id self, SEL sel) {
    return g_config.pane_motion == 2 ? NO : orig_reduce_motion(self, sel);
}

void motion_config(void) {
    static bool installed;
    static int last;
    if (!installed) {
        swizzle(NSWorkspace.class, @selector(accessibilityDisplayShouldReduceMotion), (IMP)hook_reduce_motion,
                (IMP*)&orig_reduce_motion);
        installed = true;
        last = g_config.pane_motion;
        return;
    }
    if (last == g_config.pane_motion)
        return;
    last = g_config.pane_motion;
    [NSWorkspace.sharedWorkspace.notificationCenter
        postNotificationName:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification
                      object:NSWorkspace.sharedWorkspace];
}

static NSMutableArray<bool (^)(void)>* g_each;
static bool g_each_armed;

static void run_each(void) {
    g_each_armed = false;
    NSArray<bool (^)(void)>* now = g_each;
    g_each = [NSMutableArray array];
    for (bool (^f)(void) in now) {
        if (f())
            [g_each addObject:f];
    }
}

static void arm_each(void) {
    if (g_each_armed || !g_each.count)
        return;
    g_each_armed = true;
    static SEL sel = @selector(addCommitHandler:forPhase:);
    using Add = BOOL (*)(id, SEL, void (^)(void), int);
    if (![CATransaction respondsToSelector:sel]
        || !((Add)objc_msgSend)(
            [CATransaction class], sel,
            ^{
                run_each();
            },
            1)) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 120), dispatch_get_main_queue(), ^{
            run_each();
        });
    }
}

void each_commit(bool (^f)(void)) {
    if (!g_each)
        g_each = [NSMutableArray array];
    [g_each addObject:[f copy]];
    static CFRunLoopObserverRef observer;
    if (!observer) {
        observer = CFRunLoopObserverCreateWithHandler(nullptr, kCFRunLoopBeforeWaiting, true, 1999999,
                                                      ^(CFRunLoopObserverRef, CFRunLoopActivity) {
                                                          arm_each();
                                                      });
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, kCFRunLoopCommonModes);
    }
    arm_each();
}

static double g_ms = -1, g_curve[4];
static bool g_eased;
static CFTimeInterval g_until;

static CFTimeInterval g_dock_until;

void chrome_dock_slides(void) {
    g_dock_until = CACurrentMediaTime() + 0.5;
}
bool chrome_area_by_dock(void) {
    bool yes = CACurrentMediaTime() <= g_dock_until;
    g_dock_until = 0;
    return yes;
}

void chrome_glide_panes(double ms, const double* curve) {
    if (!g_config.pane_glide || ms <= 0)
        return;
    g_ms = ms;
    g_eased = !curve;
    if (curve)
        std::copy(curve, curve + 4, g_curve);
    g_until = CACurrentMediaTime() + 0.2;
}

static bool glides(NSView* v) {
    static NSMapTable<Class, NSNumber*>* seen = [NSMapTable strongToStrongObjectsMapTable];
    Class c = v.class;
    NSNumber* yes = [seen objectForKey:c];
    if (!yes) {
        NSString* n = NSStringFromClass(c);
        static NSString *pane = RXNS(RXN_202), *line = RXNS(RXN_192);
        yes = @([n hasPrefix:pane] || [n containsString:line]);
        [seen setObject:yes forKey:c];
    }
    return yes.boolValue;
}

static void collect(NSView* v, NSMutableArray<NSView*>* out, int depth) {
    for (NSView* s in v.subviews) {
        if (glides(s))
            [out addObject:s];
        else if (depth < 12)
            collect(s, out, depth + 1);
    }
}

static NSMapTable<NSView*, NSArray<NSValue*>*>* g_was;
static __weak NSView* g_chrome;
static double g_run_ms, g_run_curve[4];
static bool g_run_eased;
static CFTimeInterval g_wait_until;
static bool g_moved;
static NSView* (^g_arriving)(void);
static CGRect g_arrive_from;
static void (^g_unlift)(bool landed);

static CGRect on_screen(CALayer* l, CALayer* root) {
    CALayer* p = l.presentationLayer ?: l;
    return [l.superlayer convertRect:p.frame toLayer:root];
}

static CGRect laid_out(CALayer* l, CALayer* root) {
    CGSize s = l.bounds.size;
    CGRect r = CGRectMake(l.position.x - l.anchorPoint.x * s.width, l.position.y - l.anchorPoint.y * s.height, s.width,
                          s.height);
    return [l.superlayer convertRect:r toLayer:root];
}

static void unlift(bool landed) {
    g_arriving = nil;
    if (auto u = g_unlift) {
        g_unlift = nil;
        u(landed);
    }
}

static void glide(NSView* v, CGRect was) {
    CALayer *l = v.layer, *sup = l.superlayer;
    if (!l || !sup || g_run_ms <= 0 || !CATransform3DIsIdentity(l.transform))
        return;
    CGRect now = l.frame, old = [sup convertRect:was fromLayer:g_chrome.layer];
    if (now.size.width < 1 || now.size.height < 1 || old.size.width < 1 || old.size.height < 1)
        return;
    if (fabs(old.origin.x - now.origin.x) < 0.5 && fabs(old.origin.y - now.origin.y) < 0.5
        && fabs(old.size.width - now.size.width) < 0.5 && fabs(old.size.height - now.size.height) < 0.5)
        return;
    CGFloat sx = old.size.width / now.size.width, sy = old.size.height / now.size.height;
    CGPoint pos = l.position, off = CGPointMake(pos.x - now.origin.x, pos.y - now.origin.y);
    CGPoint d = CGPointMake(old.origin.x + sx * off.x - pos.x, old.origin.y + sy * off.y - pos.y);
    CAMediaTimingFunction* f = g_run_eased
        ? [CAMediaTimingFunction functionWithControlPoints:0.65:0:0.35:1]
        : [CAMediaTimingFunction functionWithControlPoints:g_run_curve[0]:g_run_curve[1]:g_run_curve[2]:g_run_curve[3]];
    CABasicAnimation* move = [CABasicAnimation animationWithKeyPath:@"position"];
    move.additive = YES;
    move.fromValue = [NSValue valueWithPoint:NSMakePoint(d.x, d.y)];
    move.toValue = [NSValue valueWithPoint:NSZeroPoint];
    CABasicAnimation* scale = [CABasicAnimation animationWithKeyPath:@"transform"];
    scale.fromValue = [NSValue valueWithCATransform3D:CATransform3DMakeScale(sx, sy, 1)];
    scale.toValue = [NSValue valueWithCATransform3D:CATransform3DIdentity];
    for (CABasicAnimation* a in @[move, scale]) {
        a.duration = g_run_ms / 1000;
        a.timingFunction = f;
        a.fillMode = kCAFillModeBackwards;
    }
    [l addAnimation:move forKey:@"rexui.glide.position"];
    [l addAnimation:scale forKey:@"rexui.glide.transform"];
}

static void land(void);
static int g_landing;

static void arm_land(void) {
    int gen = ++g_landing;
    each_commit(^bool {
        if (gen != g_landing)
            return false;
        land();
        return gen == g_landing && (g_arriving || g_was.count);
    });
}

static void landed(CFTimeInterval now) {
    if (g_moved)
        return;
    g_moved = true;
    g_wait_until = MIN(g_wait_until, now + 0.25);
}

static void land(void) {
    NSView* chrome = g_chrome;
    if (!chrome) {
        g_was = nil;
        return unlift(false);
    }
    CALayer* root = chrome.layer;
    CFTimeInterval now = CACurrentMediaTime();
    NSView* arrived = g_arriving ? g_arriving() : nil;
    if (arrived && arrived.layer.superlayer) {
        auto from = g_arrive_from;
        unlift(true);
        landed(now);
        [g_was removeObjectForKey:arrived];
        glide(arrived, from);
    }
    NSMapTable<NSView*, NSArray<NSValue*>*>* still = [NSMapTable weakToStrongObjectsMapTable];
    for (NSView* v in g_was.keyEnumerator.allObjects) {
        CALayer* l = v.layer;
        if (!l.superlayer || !v.window)
            continue;
        NSArray<NSValue*>* snap = [g_was objectForKey:v];
        if (CGRectEqualToRect(CGRectIntegral(laid_out(l, root)), CGRectIntegral(snap[1].rectValue))) {
            [still setObject:snap forKey:v];
        } else {
            if (!g_arriving)
                landed(now);
            glide(v, snap[0].rectValue);
        }
    }
    g_was = still;
    if (!((g_arriving || still.count) && now < g_wait_until)) {
        g_was = nil;
        unlift(false);
    }
}

static void snapshot(NSView* chrome, NSView* content) {
    g_chrome = chrome;
    g_moved = false;
    g_was = [NSMapTable weakToStrongObjectsMapTable];
    NSMutableArray<NSView*>* views = [NSMutableArray array];
    collect(content, views, 0);
    for (NSView* v in views) {
        CALayer* l = v.layer;
        if (!l.superlayer || v.hiddenOrHasHiddenAncestor)
            continue;
        [g_was setObject:@[
            [NSValue valueWithRect:on_screen(l, chrome.layer)], [NSValue valueWithRect:laid_out(l, chrome.layer)]
        ]
                  forKey:v];
    }
}

static CFTimeInterval g_area_at;

void glide_before(NSView* chrome, NSView* content, NSRect to) {
    if (!NSEqualRects(content.frame, to))
        g_area_at = CACurrentMediaTime();
    if (g_ms < 0)
        return;
    if (g_config.pane_area_edge && !g_area_shared) {
        g_ms = -1;
        return;
    }
    if (CACurrentMediaTime() > g_until || !g_config.pane_glide) {
        g_ms = -1;
        return;
    }
    if (NSEqualRects(content.frame, to) || chrome.inLiveResize || !chrome.layer)
        return;
    unlift(false);
    g_run_ms = g_ms;
    g_run_eased = g_eased;
    std::copy(g_curve, g_curve + 4, g_run_curve);
    g_ms = -1;
    snapshot(chrome, content);
    g_wait_until = CACurrentMediaTime() + 0.25;
    if (g_was.count)
        arm_land();
}

static CFTimeInterval g_still_until;
void glide_drop(NSView* content, NSRect to) {
    CFTimeInterval now = CACurrentMediaTime();
    if (!NSEqualRects(content.frame, to))
        g_area_at = now;
    g_ms = -1;
    g_still_until = now + 0.3;
}

namespace {
enum : int { kCropTop = 1, kCropBottom = 2, kCropLeft = 4, kCropRight = 8 };
struct CropWait {
    NSRect from;
    int sides;
};
std::vector<std::pair<__weak NSView*, CropWait>> g_crop_after;
NSMapTable<NSView*, NSArray*>* g_crop_clip;
double g_crop_ms;
CFTimeInterval g_crop_start, g_crop_until;
CAMediaTimingFunction* g_crop_timing;
}

static CGFloat round_corner(CALayer* l, int depth) {
    if (l.masksToBounds && l.cornerRadius > 0)
        return l.cornerRadius;
    if (depth < 8)
        for (CALayer* s in l.sublayers)
            if (CGFloat r = round_corner(s, depth + 1))
                return r;
    return 0;
}

static void crop_end(NSView* v) {
    NSArray* was = [g_crop_clip objectForKey:v];
    CALayer* l = v.layer;
    if (!was || !l)
        return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [l removeAnimationForKey:@"rexui.crop.bounds"];
    [l removeAnimationForKey:@"rexui.crop.position"];
    l.masksToBounds = [was[0] boolValue];
    l.cornerRadius = [was[1] doubleValue];
    [CATransaction commit];
    [g_crop_clip removeObjectForKey:v];
}

static void crop(NSView* v, NSRect from_w, NSRect to_w, int sides, bool hold) {
    CALayer* l = v.layer;
    NSView* sup = v.superview;
    if (!l || !sup || l.superlayer != sup.layer || !g_crop_timing)
        return;
    NSRect from = [sup convertRect:from_w fromView:nil], to = [sup convertRect:to_w fromView:nil];
    if (NSEqualRects(from, to) || from.size.width < 1 || from.size.height < 1 || to.size.width < 1
        || to.size.height < 1)
        return;
    CGSize c = l.bounds.size;
    bool top = sides & kCropTop, bottom = sides & kCropBottom;
    auto box = [&](NSRect r) {
        CGFloat ox = (sides & kCropRight) && !(sides & kCropLeft) ? c.width - r.size.width : 0;
        CGFloat oy = (v.isFlipped ? bottom && !top : top && !bottom) ? c.height - r.size.height : 0;
        return [NSValue valueWithRect:NSMakeRect(ox, oy, r.size.width, r.size.height)];
    };
    auto at = [&](NSRect r) {
        return [NSValue valueWithPoint:NSMakePoint(r.origin.x + l.anchorPoint.x * r.size.width,
                                                   r.origin.y + l.anchorPoint.y * r.size.height)];
    };
    if (![g_crop_clip objectForKey:v]) {
        if (!g_crop_clip)
            g_crop_clip = [NSMapTable weakToStrongObjectsMapTable];
        [g_crop_clip setObject:@[@(l.masksToBounds), @(l.cornerRadius)] forKey:v];
    }
    CGFloat corner = round_corner(l, 0);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    l.masksToBounds = YES;
    if (corner > 0)
        l.cornerRadius = corner;
    CABasicAnimation *b = [CABasicAnimation animationWithKeyPath:@"bounds"],
                     *p = [CABasicAnimation animationWithKeyPath:@"position"];
    b.fromValue = box(from), b.toValue = box(to);
    p.fromValue = at(from), p.toValue = at(to);
    for (CABasicAnimation* a in @[b, p]) {
        a.duration = g_crop_ms / 1000;
        a.timingFunction = g_crop_timing;
        a.beginTime = [l convertTime:g_crop_start fromLayer:nil];
        a.fillMode = kCAFillModeBoth;
        a.removedOnCompletion = NO;
    }
    [l addAnimation:b forKey:@"rexui.crop.bounds"];
    [l addAnimation:p forKey:@"rexui.crop.position"];
    [CATransaction commit];
    if (!hold) {
        __weak NSView* weak = v;
        CFTimeInterval until = g_crop_until;
        dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)((g_crop_until - CACurrentMediaTime() + 0.05) * NSEC_PER_SEC)),
            dispatch_get_main_queue(), ^{
                if (NSView* x = weak; x && until == g_crop_until)
                    crop_end(x);
            });
    }
}

static void crop_frame_set(NSView* v) {
    if (g_crop_after.empty() && !g_crop_clip.count)
        return;
    if ([g_crop_clip objectForKey:v] && [v.layer animationForKey:@"rexui.crop.bounds"]
        && CACurrentMediaTime() >= g_crop_until - 0.02) {
        crop_end(v);
        return;
    }
    if (CACurrentMediaTime() > g_crop_until + 0.5) {
        g_crop_after.clear();
        return;
    }
    for (auto& [w, wait] : g_crop_after) {
        if (w != v)
            continue;
        static bool armed;
        if (armed)
            return;
        armed = true;
        each_commit(^bool {
            armed = false;
            auto waiting = std::move(g_crop_after);
            g_crop_after.clear();
            for (auto& [x, cw] : waiting)
                if (NSView* view = x) {
                    NSRect now = [view convertRect:view.bounds toView:nil];
                    if (!NSEqualRects(now, cw.from))
                        crop(view, cw.from, now, cw.sides, false);
                    else
                        g_crop_after.push_back({view, cw});
                }
            return false;
        });
        return;
    }
}

bool edge_crop_timing(void) {
    if (g_ms < 0 || CACurrentMediaTime() > g_until)
        return false;
    g_crop_ms = g_ms;
    g_crop_timing = g_eased ? [CAMediaTimingFunction functionWithControlPoints:0.65:0:0.35:1]
                            : [CAMediaTimingFunction functionWithControlPoints:g_curve[0]:g_curve[1]:g_curve[2
    ]:g_curve[3]];
    g_crop_start = CACurrentMediaTime();
    g_crop_until = g_crop_start + g_crop_ms / 1000;
    return true;
}

double edge_crop_ms(void) {
    return g_crop_ms;
}

static void collect(NSView* v, NSMutableArray<NSView*>* out, int depth);

int edge_crop(NSView* content, NSRect was, NSRect now, bool hold) {
    CGFloat d[4] = {NSMaxY(now) - NSMaxY(was), NSMinY(was) - NSMinY(now), NSMinX(was) - NSMinX(now),
                    NSMaxX(now) - NSMaxX(was)};
    NSMutableArray<NSView*>* views = [NSMutableArray array];
    collect(content, views, 0);
    CGFloat ext[4] = {-CGFLOAT_MAX, CGFLOAT_MAX, CGFLOAT_MAX, -CGFLOAT_MAX};
    std::vector<NSRect> rects;
    for (NSView* v in views) {
        NSRect r = v.hiddenOrHasHiddenAncestor || !v.window ? NSZeroRect : [v convertRect:v.bounds toView:nil];
        rects.push_back(r);
        if (r.size.width < 30 || r.size.height < 30)
            continue;
        ext[0] = MAX(ext[0], NSMaxY(r)), ext[1] = MIN(ext[1], NSMinY(r)), ext[2] = MIN(ext[2], NSMinX(r)),
        ext[3] = MAX(ext[3], NSMaxX(r));
    }
    int n = 0;
    for (NSUInteger i = 0; i < views.count; i++) {
        NSRect r = rects[i], to = r;
        if (r.size.width < 1)
            continue;
        int sides = 0;
        if (d[0] && fabs(NSMaxY(r) - ext[0]) < 2)
            sides |= kCropTop, to.size.height += d[0];
        if (d[1] && fabs(NSMinY(r) - ext[1]) < 2)
            sides |= kCropBottom, to.origin.y -= d[1], to.size.height += d[1];
        if (d[2] && fabs(NSMinX(r) - ext[2]) < 2)
            sides |= kCropLeft, to.origin.x -= d[2], to.size.width += d[2];
        if (d[3] && fabs(NSMaxX(r) - ext[3]) < 2)
            sides |= kCropRight, to.size.width += d[3];
        if (!sides)
            continue;
        n++;
        if (hold)
            crop(views[i], r, to, sides, true);
        else
            g_crop_after.push_back({views[i], {r, sides}});
    }
    return n;
}

void edge_crop_cancel(void) {
    g_crop_after.clear();
    for (NSView* v in [[g_crop_clip keyEnumerator] allObjects])
        crop_end(v);
}

void glide_panes_from_now(NSView* chrome, NSView* content, double wait_s, bool others, CGRect from,
                          NSView* (^arriving)(void), void (^unlift_)(bool landed)) {
    unlift(false);
    if (!chrome.layer) {
        if (unlift_)
            unlift_(false);
        return;
    }
    g_run_ms = g_config.pane_glide ? g_config.pane_glide_ms : 0;
    g_run_eased = false;
    std::copy(g_config.pane_glide_curve, g_config.pane_glide_curve + 4, g_run_curve);
    snapshot(chrome, content);
    if (!others)
        [g_was removeAllObjects];
    g_arriving = arriving;
    g_arrive_from = from;
    g_unlift = unlift_;
    g_wait_until = CACurrentMediaTime() + wait_s;
    arm_land();
}

void glide_panes_abandon(void) {
    g_was = nil;
    unlift(false);
}

namespace {
struct HostOrig {
    Class cls;
    IMP frame, origin, size;
};
HostOrig g_host_orig[8];
int g_host_origs;
NSHashTable<NSView*>* g_layouts;
__weak NSWindow* g_note_window;
__weak NSView* g_note_chrome;
}

static const HostOrig* host_orig(id self) {
    for (Class c = object_getClass(self); c; c = class_getSuperclass(c))
        for (int i = 0; i < g_host_origs; i++)
            if (g_host_orig[i].cls == c)
                return &g_host_orig[i];
    return nullptr;
}

static void pop(NSView* v) {
    CALayer* l = v.layer;
    CGRect now = laid_out(l, g_chrome.layer);
    if (now.size.width < 1 || now.size.height < 1)
        return;
    glide(v, CGRectInset(now, now.size.width * 0.035, now.size.height * 0.035));
    CABasicAnimation* fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0;
    fade.toValue = @(l.opacity);
    fade.duration = g_run_ms / 1000 * 0.6;
    fade.timingFunction = [CAMediaTimingFunction functionWithControlPoints:g_run_curve[0]:g_run_curve[1]:g_run_curve[2
    ]:MIN(1.0, g_run_curve[3])];
    fade.fillMode = kCAFillModeBackwards;
    [l addAnimation:fade forKey:@"rexui.glide.opacity"];
}

static constexpr double kRevealMs = 90;
static NSRect g_expected;
static CFTimeInterval g_expected_until;
static __weak NSView* g_expected_view;
static NSHashTable<NSView*>* g_before;
static bool pane_sized(NSRect r) {
    return r.size.width >= 30 && r.size.height >= 30;
}
static bool expecting(void) {
    return g_before && !g_expected_view && CACurrentMediaTime() <= g_expected_until;
}
static bool expected(NSView* v) {
    NSView* came = g_expected_view;
    if (v == came)
        return true;
    if (came || !expecting() || [g_before containsObject:v] || v.hiddenOrHasHiddenAncestor || !v.window)
        return false;
    NSRect r = [v convertRect:v.bounds toView:nil];
    if (!pane_sized(r) || !NSIntersectsRect(r, g_expected))
        return false;
    g_expected_view = v;
    CALayer* l = v.layer;
    for (NSString* key in @[@"rexui.glide.position", @"rexui.glide.transform", @"rexui.glide.opacity"])
        [l removeAnimationForKey:key];
    CABasicAnimation* a = [CABasicAnimation animationWithKeyPath:@"opacity"];
    a.fromValue = a.toValue = @0;
    a.duration = MAX(0.1, g_expected_until - CACurrentMediaTime());
    [l addAnimation:a forKey:@"rexui.arrival"];
    return true;
}
static void hook_host_class(Class c);
void motion_arrival(NSRect anchor, double secs) {
    g_expected = anchor, g_expected_until = CACurrentMediaTime() + secs, g_expected_view = nil;
    g_before = [NSHashTable weakObjectsHashTable];
    NSMutableArray<NSView*>* now = [NSMutableArray array];
    for (NSWindow* w in NSApp.windows) {
        NSView* chrome = is_rex_window(w) && w.isVisible ? chrome_of(w) : nil;
        if (NSView* content = chrome ? chrome_content(chrome) : nil)
            collect(content, now, 0);
    }
    for (NSView* v in now) {
        if (!v.hiddenOrHasHiddenAncestor)
            [g_before addObject:v];
        if (!host_orig(v))
            hook_host_class(object_getClass(v));
    }
    room_settle(secs);
    const CFTimeInterval mine = g_expected_until;
    each_commit(^bool {
        if (mine != g_expected_until || !expecting())
            return false;
        NSMutableArray<NSView*>* all = [NSMutableArray array];
        for (NSWindow* w in NSApp.windows) {
            NSView* chrome = is_rex_window(w) && w.isVisible ? chrome_of(w) : nil;
            if (NSView* content = chrome ? chrome_content(chrome) : nil)
                collect(content, all, 0);
        }
        for (NSView* v in all)
            if (expected(v))
                return false;
        return true;
    });
}
NSRect motion_arrived(void) {
    NSView* v = g_expected_view;
    return v.window ? [v convertRect:v.bounds toView:nil] : NSZeroRect;
}
void motion_arrival_done(void) {
    if (CALayer* l = g_expected_view.layer; [l animationForKey:@"rexui.arrival"]) {
        CABasicAnimation* a = [CABasicAnimation animationWithKeyPath:@"opacity"];
        a.fromValue = @0, a.toValue = @(l.opacity);
        a.duration = kRevealMs / 1000;
        [l addAnimation:a forKey:@"rexui.arrival"];
    }
    g_expected_view = nil, g_expected_until = 0, g_before = nil;
    room_end();
}

static void pop_new(void) {
    if (!g_layouts.count || g_run_ms <= 0 || !g_chrome)
        return;
    for (NSView* sup in g_layouts) {
        for (NSView* s in sup.subviews) {
            CALayer* l = s.layer;
            if (glides(s) && l && !l.presentationLayer && !s.hiddenOrHasHiddenAncestor && s.window && !expected(s))
                pop(s);
        }
    }
}

static bool in_content(NSView* v, NSView* content) {
    for (NSView* s = v.superview; s; s = s.superview)
        if (s == content)
            return true;
    return false;
}

static void note(NSView* v) {
    if (g_config.pane_motion != 1)
        return;
    CALayer* l = v.layer;
    if (!l.superlayer || (g_was && [g_was objectForKey:v]))
        return;
    if (v.hiddenOrHasHiddenAncestor || (g_before && ![g_before containsObject:v] && pane_sized(v.frame)))
        return;
    NSWindow* w = v.window;
    if (!w || w.inLiveResize || NSEvent.pressedMouseButtons)
        return;
    CFTimeInterval now = CACurrentMediaTime();
    if (!g_config.pane_glide && now - g_area_at < 0.1)
        return;
    if (now < g_still_until)
        return;
    if (g_note_window != w)
        g_note_window = w, g_note_chrome = chrome_of(w);
    NSView *chrome = g_note_chrome, *content = chrome ? chrome_content(chrome) : nil;
    if (!content || !chrome.layer || !in_content(v, content))
        return;
    if (auto* gliding = g_chrome; g_was && gliding && gliding != chrome)
        return;
    CGRect was = laid_out(l, chrome.layer);
    if (was.size.width < 1 || was.size.height < 1)
        return;
    if (!l.presentationLayer)
        return;
    bool fresh = !g_was;
    if (fresh) {
        g_chrome = chrome;
        g_moved = false;
        g_was = [NSMapTable weakToStrongObjectsMapTable];
        g_run_ms = g_config.pane_glide_ms;
        g_run_eased = false;
        std::copy(g_config.pane_glide_curve, g_config.pane_glide_curve + 4, g_run_curve);
        g_wait_until = now + 0.1;
    } else {
        g_wait_until = MAX(g_wait_until, now + 0.1);
    }
    [g_was setObject:@[[NSValue valueWithRect:on_screen(l, chrome.layer)], [NSValue valueWithRect:was]] forKey:v];
    if (!g_layouts)
        g_layouts = [NSHashTable weakObjectsHashTable];
    if (v.superview)
        [g_layouts addObject:v.superview];
    if (fresh) {
        arm_land();
        each_commit(^bool {
            pop_new();
            if (g_was)
                return true;
            g_layouts = nil;
            return false;
        });
    }
}

static NSRect (^g_frame_filter)(NSView* v, NSRect asked);
void motion_frame_filter(NSRect (^f)(NSView* v, NSRect asked)) {
    g_frame_filter = [f copy];
}

static __unsafe_unretained NSView* g_framing;

static void host_set_frame(NSView* self, SEL sel, NSRect r) {
    const HostOrig* o = host_orig(self);
    if (auto f = g_frame_filter)
        r = f(self, r);
    if (!NSEqualRects(self.frame, r))
        note(self), crop_frame_set(self);
    NSView* outer = g_framing;
    g_framing = self;
    if (o)
        ((void (*)(id, SEL, NSRect))o->frame)(self, sel, r);
    g_framing = outer;
}

static void host_set_origin(NSView* self, SEL sel, NSPoint p) {
    const HostOrig* o = host_orig(self);
    if (auto f = g_frame_filter; f && g_framing != self)
        p = f(self, NSMakeRect(p.x, p.y, self.frame.size.width, self.frame.size.height)).origin;
    if (!NSEqualPoints(self.frame.origin, p))
        note(self), crop_frame_set(self);
    if (o)
        ((void (*)(id, SEL, NSPoint))o->origin)(self, sel, p);
}

static void host_set_size(NSView* self, SEL sel, NSSize z) {
    const HostOrig* o = host_orig(self);
    if (auto f = g_frame_filter; f && g_framing != self)
        z = f(self, NSMakeRect(self.frame.origin.x, self.frame.origin.y, z.width, z.height)).size;
    if (!NSEqualSizes(self.frame.size, z))
        note(self), crop_frame_set(self);
    if (o)
        ((void (*)(id, SEL, NSSize))o->size)(self, sel, z);
}

static void hook_host_class(Class c) {
    if (g_host_origs == 8)
        return;
    for (Class s = c; s; s = class_getSuperclass(s))
        for (int i = 0; i < g_host_origs; i++)
            if (g_host_orig[i].cls == s)
                return;
    for (SEL sel : { @selector(setFrame:), @selector(setFrameOrigin:), @selector(setFrameSize:) })
        if (!class_getInstanceMethod(c, sel))
            return;
    HostOrig& o = g_host_orig[g_host_origs];
    o.cls = c;
    g_host_origs++;
    swizzle(c, @selector(setFrame:), (IMP)host_set_frame, &o.frame);
    swizzle(c, @selector(setFrameOrigin:), (IMP)host_set_origin, &o.origin);
    swizzle(c, @selector(setFrameSize:), (IMP)host_set_size, &o.size);
    if (c)
        rexui_log_file([NSString stringWithFormat:@"pane motion: %@ glides", NSStringFromClass(c)]);
}

void motion_watch(NSView* content) {
    if ((g_config.pane_motion != 1 && !g_config.pane_resize) || !content)
        return;
    static CFTimeInterval last;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - last < 2)
        return;
    last = now;
    NSMutableArray<NSView*>* views = [NSMutableArray array];
    collect(content, views, 0);
    for (NSView* v in views)
        if (!host_orig(v))
            hook_host_class(object_getClass(v));
}
