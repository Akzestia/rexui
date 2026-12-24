// Copyright (c) 2026-present アクゼスティア
// SPDX-License-Identifier: LicenseRef-rexui-1.0
#include "chrome/chrome.h"

double room_secs(void) {
    return 0.16;
}
CAMediaTimingFunction* room_curve(void) {
    return [CAMediaTimingFunction functionWithControlPoints:0.16:1:0.3:1];
}

namespace {

NSMapTable<NSView*, NSValue*>* g_places;
NSMapTable<NSView*, NSArray*>* g_clips;
NSMapTable<NSView*, NSValue*>* g_asked;
NSHashTable<NSView*>* g_lines;
__weak NSView* g_sup;
NSRect g_slot;
bool g_settling;
int g_gen;

bool near(NSRect a, NSRect b, CGFloat by) {
    return fabs(a.origin.x - b.origin.x) <= by && fabs(a.origin.y - b.origin.y) <= by
        && fabs(a.size.width - b.size.width) <= by && fabs(a.size.height - b.size.height) <= by;
}

CGFloat corner(CALayer* l, int depth) {
    if (l.masksToBounds && l.cornerRadius > 0)
        return l.cornerRadius;
    if (depth < 8)
        for (CALayer* s in l.sublayers)
            if (CGFloat r = corner(s, depth + 1))
                return r;
    return 0;
}

void restore(NSView* v) {
    NSArray* was = [g_clips objectForKey:v];
    CALayer* l = v.layer;
    if (!was || !l)
        return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [l removeAnimationForKey:@"rexui.room.bounds"];
    [l removeAnimationForKey:@"rexui.room.position"];
    l.masksToBounds = [was[0] boolValue];
    l.cornerRadius = [was[1] doubleValue];
    [CATransaction commit];
    [g_clips removeObjectForKey:v];
}

void show_at(NSView* v, NSRect r) {
    CALayer *l = v.layer, *now = l.presentationLayer ?: l;
    if (!l.superlayer || r.size.width < 1 || r.size.height < 1)
        return;
    if (![g_clips objectForKey:v]) {
        if (near(v.frame, r, 0.5))
            return;
        [g_clips setObject:@[@(l.masksToBounds), @(l.cornerRadius)] forKey:v];
        const CGFloat c = corner(l, 0);
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        l.masksToBounds = YES;
        if (c > 0)
            l.cornerRadius = c;
        [CATransaction commit];
    }
    const CGPoint a = l.anchorPoint;
    CABasicAnimation *b = [CABasicAnimation animationWithKeyPath:@"bounds"],
                     *p = [CABasicAnimation animationWithKeyPath:@"position"];
    b.fromValue = [NSValue valueWithRect:NSRectFromCGRect(now.bounds)];
    b.toValue = [NSValue valueWithRect:NSMakeRect(0, 0, r.size.width, r.size.height)];
    p.fromValue = [NSValue valueWithPoint:NSPointFromCGPoint(now.position)];
    p.toValue = [NSValue valueWithPoint:NSMakePoint(r.origin.x + a.x * r.size.width, r.origin.y + a.y * r.size.height)];
    for (CABasicAnimation* x in @[b, p]) {
        x.duration = room_secs();
        x.timingFunction = room_curve();
        x.fillMode = kCAFillModeBoth;
        x.removedOnCompletion = NO;
    }
    [l addAnimation:b forKey:@"rexui.room.bounds"];
    [l addAnimation:p forKey:@"rexui.room.position"];
}

void lines_hidden(NSView* content) {
    if (g_lines.count || !content)
        return;
    NSMutableArray<NSView*>* lines = [NSMutableArray array];
    pane_lines(content, lines);
    for (NSView* v in lines) {
        CABasicAnimation* a = [CABasicAnimation animationWithKeyPath:@"opacity"];
        a.fromValue = a.toValue = @0;
        a.duration = 60;
        [v.layer addAnimation:a forKey:@"rexui.room.opacity"];
        [g_lines addObject:v];
    }
}

void back(void) {
    const int gen = ++g_gen;
    g_places = nil;
    for (NSView* v in g_clips.keyEnumerator.allObjects) {
        CALayer *l = v.layer, *now = l.presentationLayer;
        const CGRect b = now.bounds,
                     f = now ? CGRectMake(now.position.x - l.anchorPoint.x * b.size.width,
                                          now.position.y - l.anchorPoint.y * b.size.height, b.size.width, b.size.height)
                             : v.frame;
        if (near(NSRectFromCGRect(f), v.frame, 0.5))
            restore(v);
        else
            show_at(v, v.frame);
    }
    for (NSView* v in g_lines.allObjects)
        [v.layer removeAnimationForKey:@"rexui.room.opacity"];
    [g_lines removeAllObjects];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((room_secs() + 0.03) * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
                       if (gen != g_gen)
                           return;
                       for (NSView* v in g_clips.keyEnumerator.allObjects)
                           restore(v);
                   });
}

}

void room_make(NSMapTable<NSView*, NSValue*>* places, NSRect slot, NSView* content) {
    if (g_settling)
        return;
    if (!places.count) {
        if (g_places)
            back();
        return;
    }
    if (!g_clips) {
        g_clips = [NSMapTable weakToStrongObjectsMapTable];
        g_lines = [NSHashTable weakObjectsHashTable];
    }
    NSView* sup = [places.keyEnumerator.allObjects.firstObject superview];
    const NSRect at = [sup convertRect:slot fromView:nil];
    if (g_places && g_sup == sup && near(at, g_slot, 0.5))
        return;
    g_gen++;
    g_sup = sup, g_slot = at;
    g_places = [NSMapTable weakToStrongObjectsMapTable];
    for (NSView* v in places.keyEnumerator.allObjects) {
        const NSRect r = [v.superview convertRect:[places objectForKey:v].rectValue fromView:nil];
        [g_places setObject:[NSValue valueWithRect:r] forKey:v];
        show_at(v, r);
    }
    lines_hidden(content);
}

bool room_made(void) {
    return g_places != nil;
}

void room_settle(double secs) {
    if (!g_places || g_settling)
        return;
    g_settling = true;
    g_asked = [NSMapTable weakToStrongObjectsMapTable];
    motion_frame_filter(^NSRect(NSView* v, NSRect asked) {
        static NSString* line = RXNS(RXN_192);
        NSValue* t = [g_places objectForKey:v];
        if (!t) {
            if (asked.size.width < 1 || [NSStringFromClass(v.class) containsString:line])
                return asked;
            t = [NSValue valueWithRect:g_slot];
        }
        [g_asked setObject:[NSValue valueWithRect:asked] forKey:v];
        return t.rectValue;
    });
    const int gen = ++g_gen;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(secs * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (g_settling && gen == g_gen)
            room_end();
    });
}

bool room_settled(void) {
    if (!g_settling)
        return true;
    bool came = false;
    for (NSView* v in g_asked.keyEnumerator.allObjects)
        came |= ![g_places objectForKey:v] && !v.hiddenOrHasHiddenAncestor
            && near([g_asked objectForKey:v].rectValue, g_slot, 1.5);
    if (!came)
        return false;
    for (NSView* v in g_places.keyEnumerator.allObjects) {
        NSValue* a = [g_asked objectForKey:v];
        if (!near(a ? a.rectValue : v.frame, [g_places objectForKey:v].rectValue, 1.5))
            return false;
    }
    return true;
}

void room_end(void) {
    if (!g_settling)
        return;
    const bool right = room_settled();
    g_settling = false;
    motion_frame_filter(nil);
    NSMapTable<NSView*, NSValue*>* asked = g_asked;
    g_asked = nil;
    for (NSView* v in asked.keyEnumerator.allObjects) {
        const NSRect r = [asked objectForKey:v].rectValue;
        if (NSEqualRects(v.frame, r))
            [v setFrameSize:NSMakeSize(r.size.width, MAX(1, r.size.height - 1))];
        v.frame = r;
    }
    if (!right)
        rexui_log(@"pane room: Rex laid the panes out otherwise than their room was made");
    back();
}
