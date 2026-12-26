/*
   Project: Builder
   Module:  BDLaunchPanel

   Copyright (C) 2020-2026 Andres Morales

   The Launch panel: runs what the project makes, alone or in the debugger.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDProjectPanel.h"

NS_ASSUME_NONNULL_BEGIN

@interface BDLaunchPanel : BDProjectPanel
/// A program, or the debugger.
@property (nonatomic, readonly) BOOL running;
- (void)run:(nullable id)sender;
- (void)debug:(nullable id)sender;
@end

NS_ASSUME_NONNULL_END
