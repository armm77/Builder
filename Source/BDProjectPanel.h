/*
   Project: Builder
   Module:  BDProjectPanel

   Copyright (C) 2020-2026 Andres Morales

   What the panels of a project share: one of each kind, for each project.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <AppKit/AppKit.h>

@class BDProjectWindow;

NS_ASSUME_NONNULL_BEGIN

@interface BDProjectPanel : NSObject <NSWindowDelegate>
- (instancetype)initWithProjectWindow:(BDProjectWindow *)owner;
@property (nonatomic, readonly, weak) BDProjectWindow *owner;
@property (nonatomic, readonly) NSPanel *panel;
- (void)show;
- (void)close;

/// To override: the title, after the name of the project; the size, and the
/// place from the top left of the project window; and the contents.
+ (NSString *)title;
+ (NSSize)size;
+ (NSPoint)offset;
+ (BOOL)isResizable;
- (void)makeContents:(NSView *)content;
@end

NS_ASSUME_NONNULL_END
