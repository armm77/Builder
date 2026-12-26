/*
   Project: Builder
   Module:  BDBuildPanel

   Copyright (C) 2020-2026 Andres Morales

   The Project Build panel: runs the build tool, lists the errors and warnings
   by file, and shows the whole output below.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <AppKit/AppKit.h>

@class BDProjectWindow;

NS_ASSUME_NONNULL_BEGIN

@interface BDBuildPanel : NSObject <NSWindowDelegate, NSSplitViewDelegate>
- (instancetype)initWithProjectWindow:(BDProjectWindow *)window;
@property (nonatomic, readonly) BOOL building;
- (void)show;
- (void)build:(nullable id)sender;
- (void)clean:(nullable id)sender;
- (void)stop:(nullable id)sender;
- (void)close;
/// 1 for the next error, -1 for the previous one.
- (void)goToIssue:(NSInteger)step;
@property (nonatomic, readonly) BOOL hasIssues;
@end

NS_ASSUME_NONNULL_END
