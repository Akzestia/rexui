// Copyright (c) 2026-present アクゼスティア
// SPDX-License-Identifier: LicenseRef-rexui-1.0
#include <string_view>
#include <vector>
#include "base/rexui.h"

static NSString* own_dir(void) {
    return [ui_dir() stringByAppendingPathComponent:@"keyboard_layouts"];
}

static NSString* shared_dir(void) {
    NSString* home = NSProcessInfo.processInfo.environment[@"REXUI_HOME"];
    return home.length
        ? [home.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"distros/shared/keyboard_layouts"]
        : nil;
}

static NSString* file_of(NSString* name) {
    for (NSString* dir in @[own_dir(), shared_dir() ?: @""]) {
        NSString* p = [dir stringByAppendingPathComponent:name];
        if (dir.length && [NSFileManager.defaultManager fileExistsAtPath:p])
            return p;
    }
    return nil;
}

static NSString *g_name, *g_stamp;
static NSString* stamp(void) {
    NSString* file = file_of(g_name);
    NSFileManager* fm = NSFileManager.defaultManager;
    return [NSString
        stringWithFormat:@"%@ %f %f", file,
                         [fm attributesOfItemAtPath:file ?: @"" error:nil].fileModificationDate.timeIntervalSince1970,
                         [fm attributesOfItemAtPath:own_dir() error:nil].fileModificationDate.timeIntervalSince1970];
}
bool keymap_changed(void) {
    return g_name && ![stamp() isEqualToString:g_stamp];
}

static NSString* file_name(NSString* value) {
    NSString* v = value.lastPathComponent;
    if ([v.lowercaseString isEqualToString:@"rex"])
        return @"rex";
    return !v.length ? @"dvorak.json" : v.pathExtension.length ? v : [v stringByAppendingPathExtension:@"json"];
}

struct Member {
    NSString* key;
    id value;
    int line;
};
static std::vector<Member> key_members(NSData* data) {
    std::vector<Member> out;
    std::string_view s((const char*)data.bytes, data.length);
    auto text = [&](size_t a, size_t b) -> id {
        return [NSJSONSerialization JSONObjectWithData:[data subdataWithRange:NSMakeRange(a, b - a)]
                                               options:NSJSONReadingFragmentsAllowed
                                                 error:nil];
    };
    int depth = 0, line = 1, key_line = 0;
    bool in_keys = false;
    NSString* key = nil;
    size_t from = 0;
    auto end = [&](size_t i) {
        if (in_keys && depth == 2 && key && from)
            out.push_back({key, text(from, i), key_line});
        key = nil, from = 0;
    };
    for (size_t i = 0; i < s.size(); i++) {
        char c = s[i];
        if (c == '\n')
            line++;
        if (c == '"') {
            size_t a = i;
            for (i++; i < s.size() && s[i] != '"'; i++)
                if (s[i] == '\\')
                    i++;
            if (!key && depth <= 2)
                key = text(a, i + 1), key_line = line;
        } else if (c == ':' && key && !from) {
            from = i + 1;
        } else if (c == '{' || c == '[') {
            if (depth == 1 && c == '{')
                in_keys = [key isEqual:@"keys"], key = nil, from = 0;
            depth++;
        } else if (c == '}' || c == ']') {
            if (depth <= 2)
                end(i);
            if (depth == 2)
                in_keys = false;
            depth--;
        } else if (c == ',' && depth <= 2) {
            end(i);
        }
    }
    return out;
}

static NSString* option_text(id v) {
    if ([v isKindOfClass:NSString.class])
        return v;
    if ([v isKindOfClass:NSNumber.class])
        return CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID() ? ([v boolValue] ? @"true" : @"false")
                                                                          : [v stringValue];
    if (![v isKindOfClass:NSArray.class])
        return nil;
    NSMutableArray* parts = [NSMutableArray array];
    for (id x in v) {
        NSString* t = [x isKindOfClass:NSArray.class] ? nil : option_text(x);
        if (!t)
            return nil;
        [parts addObject:t];
    }
    return [parts componentsJoinedByString:@","];
}

static NSDictionary* read_json(NSString* path, NSString** why) {
    NSData* data = path ? [NSData dataWithContentsOfFile:path] : nil;
    if (!data)
        return *why = @"there's no such file in the distro's keyboard_layouts", nil;
    NSError* error;
    id o = [NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
    if (![o isKindOfClass:NSDictionary.class])
        return *why = error.userInfo[NSDebugDescriptionErrorKey] ?: @"not an object", nil;
    return o;
}

static NSArray<NSDictionary*>* every_layout(void) {
    NSMutableDictionary<NSString*, NSString*>* found = [NSMutableDictionary dictionary];
    for (NSString* dir in @[shared_dir() ?: @"", own_dir()]) {
        for (NSString* f in dir.length ? [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil] : @[]) {
            if (![f.pathExtension isEqualToString:@"json"] || [f hasPrefix:@"."])
                continue;
            NSString *why, *name = read_json([dir stringByAppendingPathComponent:f], &why)[@"name"];
            found[f] = [name isKindOfClass:NSString.class] && name.length ? name : f.stringByDeletingPathExtension;
        }
    }
    NSMutableArray* out = [NSMutableArray array];
    for (NSString* f in [found.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)])
        [out addObject:@{@"file": f, @"name": found[f]}];
    return out;
}

NSDictionary<NSString*, NSString*>* keymap_read(Config* c, NSDictionary<NSString*, NSString*>* values) {
    static NSArray<NSDictionary*>* had_keys;
    static NSDictionary<NSString*, NSString*>* had_options;
    static NSString* had;
    g_name = file_name(values[@"keyboard-layout"] ?: @"dvorak.json");
    g_stamp = stamp();
    c->keyboard_layout = g_name;
    c->keyboard_layouts = every_layout();
    NSMutableArray<NSDictionary*>* keys = [NSMutableArray array];
    NSMutableDictionary<NSString*, NSString*>* options = [NSMutableDictionary dictionary];
    NSMutableArray<NSString*>* errors = [NSMutableArray array];
    if (![g_name isEqualToString:@"rex"]) {
        NSString *file = file_of(g_name), *why;
        NSDictionary* map = read_json(file, &why);
        if (!map) {
            [errors addObject:[NSString stringWithFormat:@"%@: %@", g_name, why]];
            if (file && [had isEqualToString:file])
                [keys setArray:had_keys], [options setDictionary:had_options];
        } else {
            for (const Member& m : key_members([NSData dataWithContentsOfFile:file])) {
                NSDictionary* d = [m.value isKindOfClass:NSDictionary.class] ? m.value : nil;
                id action = d ? d[@"action"] : m.value, args = d[@"args"];
                NSString* source = [NSString stringWithFormat:@"%@:%d", g_name, m.line];
                if (![action isKindOfClass:NSString.class] || ![action length]
                    || (args && ![args isKindOfClass:NSDictionary.class])) {
                    [errors addObject:[NSString stringWithFormat:@"%@: %@ needs a Rex action, \"pane.focus.left\" or "
                                                                 @"{\"action\": ..., \"args\": {...}}",
                                                                 source, m.key]];
                    continue;
                }
                [keys addObject:@{@"key": m.key, @"action": action, @"args": args ?: @{}, @"source": source}];
            }
            NSDictionary* o = [map[@"options"] isKindOfClass:NSDictionary.class] ? map[@"options"] : @{};
            for (NSString* k in o) {
                NSString *name = [k stringByReplacingOccurrencesOfString:@"_" withString:@"-"], *t = option_text(o[k]);
                if (t && ![name isEqualToString:@"keyboard-layout"])
                    options[name] = t;
                else
                    [errors addObject:[NSString stringWithFormat:@"%@: the option %@ can't be set here", g_name, k]];
            }
            had = file, had_keys = [keys copy], had_options = [options copy];
        }
    }
    for (NSString* e in errors)
        rexui_log([@"keyboard_layout: " stringByAppendingString:e]);
    c->keymap = keys;
    c->keymap_errors = errors;
    [options addEntriesFromDictionary:values];
    if (values[@"keyboard-layout"])
        options[@"keyboard-layout"] = g_name;
    return options;
}
