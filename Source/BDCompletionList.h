/*
   Project: Builder
   Module:  BDCompletionList

   Copyright (C) 2020-2026 Andres Morales

   The list of what may be written, under the insertion point.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <AppKit/AppKit.h>

@class BDCompletion;

NS_ASSUME_NONNULL_BEGIN

/// The keys stay in the editor: the window of the list never takes them.
@interface BDCompletionList : NSObject
@property (nonatomic, copy, nullable) void (^picked)(BDCompletion *completion);
@property (nonatomic, readonly) BOOL visible;
@property (nonatomic, readonly, nullable) BDCompletion *selected;
@property (nonatomic, readonly) NSUInteger count;
/// The line is that of the insertion point, in the screen: it is not covered.
- (void)show:(NSArray<BDCompletion *> *)completions under:(NSRect)line;
- (void)move:(NSInteger)rows;
- (void)close;
/// The first characters found of those, the best ones first.
+ (NSArray<BDCompletion *> *)completions:(NSArray<BDCompletion *> *)all matching:(NSString *)typed
                               wordsUsed:(NSSet<NSString *> *)words;
@end

NS_ASSUME_NONNULL_END
