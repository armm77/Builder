/*
   Project: Builder
   Module:  BDIndex

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDIndex.h"
#import "BDResultsView.h"
#import "BDSource.h"

@implementation BDIndex {
    NSMutableDictionary<NSString *, NSArray<BDSymbol *> *> *_symbols;    // by path
    NSMutableDictionary<NSString *, NSMutableArray<BDResult *> *> *_names;    // made when it is asked
    NSUInteger _round;
    BOOL _isSystem;
}

+ (BDIndex *)systemIndex {
    static BDIndex *index;
    if (!index) {
        index = [[BDIndex alloc] init];
        index->_isSystem = YES;
    }
    return index;
}

- (instancetype)init {
    if ((self = [super init])) {
        _symbols = [NSMutableDictionary dictionary];
        // What it needs is made here, before another thread uses it.
        [BDSource definitionsOfText:@"int a;"];
    }
    return self;
}

- (void)indexSystemHeaders {
    if (_busy || [_symbols count]) return;
    NSMutableArray *paths = [NSMutableArray array];
    NSMutableSet *names = [NSMutableSet set];
    NSFileManager *manager = [NSFileManager defaultManager];
    NSMutableArray *folders = [NSMutableArray array];
    for (NSString *library in NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSAllDomainsMask, YES)) {
        [folders addObject:[library stringByAppendingPathComponent:@"Headers"]];
    }
    [folders addObject:@"/Developer/Headers"];
    [folders addObject:@"/usr/NextSpace/include"];
    for (NSString *folder in folders) {
        for (NSString *file in [manager enumeratorAtPath:folder]) {
            if (![[file pathExtension] isEqualToString:@"h"] || [names containsObject:file]) continue;
            [names addObject:file];
            [paths addObject:[folder stringByAppendingPathComponent:file]];
        }
    }
    [self indexFiles:paths texts:@{} done:nil];
}

- (void)indexFiles:(NSArray *)paths texts:(NSDictionary *)texts done:(void (^)(void))done {
    _busy = YES;
    _round++;
    [NSThread detachNewThreadSelector:@selector(_work:) toTarget:self
                           withObject:@[ [paths copy], [texts copy], @(_round), done ? (id)[done copy] : [NSNull null] ]];
}

- (void)_work:(NSArray *)work {
    @autoreleasepool {
        NSMutableDictionary *found = [NSMutableDictionary dictionary];
        for (NSString *path in work[0]) {
            @autoreleasepool {
                NSString *text = work[1][path] ?: [BDSource textOfFile:path];
                if (text) found[path] = [BDSource definitionsOfText:text];
            }
        }
        [self performSelectorOnMainThread:@selector(_take:) withObject:@[ found, work[2], work[3] ] waitUntilDone:NO];
    }
}

- (void)_take:(NSArray *)result {
    if ([result[1] unsignedIntegerValue] != _round) return;    // purged, or begun again
    [_symbols addEntriesFromDictionary:result[0]];
    _names = nil;
    _busy = NO;
    if (result[2] != [NSNull null]) ((void (^)(void))result[2])();
}

- (void)indexText:(NSString *)text ofFile:(NSString *)path {
    _symbols[path] = [BDSource definitionsOfText:text];
    _names = nil;
}

- (void)purge {
    _round++;
    _busy = NO;
    [_symbols removeAllObjects];
    _names = nil;
}

- (NSArray *)files { return [[_symbols allKeys] sortedArrayUsingSelector:@selector(compare:)]; }
- (NSUInteger)countInFile:(NSString *)path { return [_symbols[path] count]; }

// A method is found by its first word.
static NSString *BDKey(NSString *name) {
    if ([name hasPrefix:@"- "] || [name hasPrefix:@"+ "]) name = [name substringFromIndex:2];
    NSUInteger end = 0;
    while (end < [name length]) {
        unichar c = [name characterAtIndex:end];
        if (c == ':' || c == '(' || c == ' ') break;
        end++;
    }
    return [name substringToIndex:end];
}

- (NSArray *)definitionsOf:(NSString *)word {
    if (!_names) {
        _names = [NSMutableDictionary dictionary];
        for (NSString *path in [self files]) {
            for (BDSymbol *symbol in _symbols[path]) {
                NSString *key = BDKey(symbol.name);
                if (![key length]) continue;
                BDResult *result = [[BDResult alloc] init];
                result.kind = BDResultMatch;
                result.file = path;
                result.line = symbol.line;
                result.message = symbol.name;
                if (!_names[key]) _names[key] = [NSMutableArray array];
                [_names[key] addObject:result];
            }
        }
    }
    NSArray *found = _names[BDKey(word)];
    if (![found count]) return _isSystem ? @[] : [[BDIndex systemIndex] definitionsOf:word];
    // Where it is written before where it is declared, and a class before its categories.
    return [found sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(BDResult *a, BDResult *b) {
        NSInteger (^rank)(BDResult *) = ^NSInteger(BDResult *result) {
            return ([[result.file pathExtension] isEqualToString:@"h"] ? 2 : 0) +
                   ([result.message rangeOfString:@" ("].length ? 1 : 0);
        };
        NSInteger x = rank(a), y = rank(b);
        return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame;
    }];
}

@end
