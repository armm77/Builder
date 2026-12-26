/*
   Project: Builder
   Module:  BDBreakpoints

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDBreakpoints.h"

NSString *const BDBreakpointsDidChangeNotification = @"BDBreakpointsDidChangeNotification";
static NSString *const kDefault = @"BDBreakpoints";

@implementation BDBreakpoint
@end

@implementation BDBreakpoints {
    NSString *_folder;
    NSMutableArray<BDBreakpoint *> *_all;
}

- (instancetype)initWithFolder:(NSString *)folder {
    if ((self = [super init])) {
        _folder = [folder copy];
        _all = [NSMutableArray array];
        for (NSDictionary *saved in [[NSUserDefaults standardUserDefaults] dictionaryForKey:kDefault][folder]) {
            BDBreakpoint *breakpoint = [[BDBreakpoint alloc] init];
            breakpoint.file = [folder stringByAppendingPathComponent:saved[@"file"]];
            if ([saved[@"file"] isAbsolutePath]) breakpoint.file = saved[@"file"];
            breakpoint.line = [saved[@"line"] integerValue];
            breakpoint.enabled = [saved[@"enabled"] boolValue];
            [_all addObject:breakpoint];
        }
    }
    return self;
}

- (void)_changed {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *saved = [([defaults dictionaryForKey:kDefault] ?: @{}) mutableCopy];
    NSMutableArray *list = [NSMutableArray array];
    NSString *inside = [_folder stringByAppendingString:@"/"];
    for (BDBreakpoint *breakpoint in _all) {
        NSString *file = breakpoint.file;
        if ([file hasPrefix:inside]) file = [file substringFromIndex:[inside length]];
        [list addObject:@{ @"file" : file, @"line" : [@(breakpoint.line) description],
                           @"enabled" : breakpoint.enabled ? @"YES" : @"NO" }];
    }
    if ([list count]) saved[_folder] = list;
    else [saved removeObjectForKey:_folder];
    [defaults setObject:saved forKey:kDefault];
    [self _show];
}

- (void)_show {
    [[NSNotificationCenter defaultCenter] postNotificationName:BDBreakpointsDidChangeNotification object:self];
}

- (NSArray *)all { return [_all copy]; }

- (NSArray *)inFile:(NSString *)path {
    NSMutableArray *found = [NSMutableArray array];
    for (BDBreakpoint *breakpoint in _all) if ([breakpoint.file isEqualToString:path]) [found addObject:breakpoint];
    return found;
}

- (BDBreakpoint *)inFile:(NSString *)path line:(NSUInteger)line {
    for (BDBreakpoint *breakpoint in [self inFile:path]) if (breakpoint.line == line) return breakpoint;
    return nil;
}

- (void)addInFile:(NSString *)path line:(NSUInteger)line {
    if ([self inFile:path line:line]) return;
    BDBreakpoint *breakpoint = [[BDBreakpoint alloc] init];
    breakpoint.file = path;
    breakpoint.line = line;
    breakpoint.enabled = YES;
    [_all addObject:breakpoint];
    [self _changed];
    if (_added) _added(breakpoint);
}

- (void)remove:(BDBreakpoint *)breakpoint {
    [_all removeObject:breakpoint];
    [self _changed];
    if (_removed) _removed(breakpoint);
}

- (void)setEnabled:(BOOL)enabled of:(BDBreakpoint *)breakpoint {
    breakpoint.enabled = enabled;
    [self _changed];
    if (_switched) _switched(breakpoint);
}

- (void)file:(NSString *)path movedBy:(NSInteger)lines after:(NSUInteger)line {
    BOOL moved = NO;
    for (BDBreakpoint *breakpoint in [self inFile:path]) {
        if (breakpoint.line <= line) continue;
        breakpoint.line = MAX((NSInteger)line, (NSInteger)breakpoint.line + lines);
        moved = YES;
    }
    if ([_stoppedFile isEqualToString:path] && _stoppedLine > line) {
        _stoppedLine = MAX((NSInteger)line, (NSInteger)_stoppedLine + lines);
        moved = YES;
    }
    if (moved) [self _changed];
}

- (void)file:(NSString *)path renamedTo:(NSString *)newPath {
    for (BDBreakpoint *breakpoint in [self inFile:path]) breakpoint.file = newPath;
    [self _changed];
}

- (void)setShown:(BOOL)shown {
    _shown = shown;
    [self _show];
}

- (void)setStoppedInFile:(NSString *)path line:(NSUInteger)line {
    _stoppedFile = [path copy];
    _stoppedLine = line;
    [self _show];
}

@end
