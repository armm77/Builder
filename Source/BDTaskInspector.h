/*
   Project: Builder
   Module:  BDTaskInspector

   Copyright (C) 2020-2026 Andres Morales

   What the program in the debugger is doing: its stack, and its breakpoints.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDProjectPanel.h"

@class BDFrame;

NS_ASSUME_NONNULL_BEGIN

@interface BDTaskInspector : BDProjectPanel
- (void)setStatus:(NSString *)status stack:(NSArray<BDFrame *> *)stack selected:(NSInteger)selected;
@property (nonatomic, copy, nullable) void (^picked)(BDFrame *frame);
@end

NS_ASSUME_NONNULL_END
