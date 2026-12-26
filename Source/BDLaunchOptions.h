/*
   Project: Builder
   Module:  BDLaunchOptions

   Copyright (C) 2020-2026 Andres Morales

   The Launch Options panel: which program is run, and with what.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDProjectPanel.h"

NS_ASSUME_NONNULL_BEGIN

@interface BDLaunchOptions : BDProjectPanel
/// The one to run; it may not be built yet.
@property (nonatomic, readonly, nullable) NSString *executable;
@property (nonatomic, readonly) NSArray<NSString *> *arguments;
@property (nonatomic, readonly) NSDictionary<NSString *, NSString *> *environment;
/// Where the sources are looked for when they are not where they were compiled.
@property (nonatomic, readonly) NSArray<NSString *> *folders;
@property (nonatomic, copy, nullable) void (^changed)(void);
@end

NS_ASSUME_NONNULL_END
