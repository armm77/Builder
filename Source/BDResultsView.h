/*
   Project: Builder
   Module:  BDResultsView

   Copyright (C) 2020-2026 Andres Morales

   The lists of the panels: errors of a build and matches of a search, by file;
   and plain lists of names with an icon.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, BDResultKind) { BDResultError, BDResultWarning, BDResultMatch };

@interface BDResult : NSObject
@property (nonatomic) BDResultKind kind;
@property (nonatomic, copy, nullable) NSString *file;    // the full path
@property (nonatomic) NSUInteger line;                   // from 1
@property (nonatomic, copy) NSString *message;
/// Of a match: where it was, and its text.
@property (nonatomic) NSRange range;
@property (nonatomic, copy, nullable) NSString *text;
@end

@interface BDResultsView : NSView
/// In a scroll view with that background.
+ (BDResultsView *)viewInScrollView:(NSScrollView *_Nonnull *_Nonnull)scroll frame:(NSRect)frame
                              color:(NSColor *)color;
@property (nonatomic, strong) NSArray<BDResult *> *results;
@property (nonatomic) NSInteger selected;    // -1 for none
@property (nonatomic, copy) void (^picked)(NSInteger index);
- (void)reload;
@end

/// Names with an icon of 16 points.
@interface BDNameList : NSView
+ (BDNameList *)listInScrollView:(NSScrollView *_Nonnull *_Nonnull)scroll frame:(NSRect)frame;
- (void)setNames:(NSArray<NSString *> *)names images:(nullable NSArray<NSImage *> *)images selected:(NSInteger)selected;
@property (nonatomic, readonly) NSInteger selected;
@property (nonatomic, copy, nullable) void (^picked)(NSInteger index);
@end

NS_ASSUME_NONNULL_END
