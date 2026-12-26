/*
   Project: Builder
   Module:  BDTerminal

   Copyright (C) 2020-2026 Andres Morales

   The terminal of a program run from here. With one, and not with a pipe,
   programs write each line when it ends.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface BDTerminal : NSObject
/// Nil when the system has no more.
+ (nullable BDTerminal *)terminal;
@property (nonatomic, readonly) NSString *path;
/// The side of the program.
@property (nonatomic, readonly) NSFileHandle *side;
@property (nonatomic, copy, nullable) void (^written)(NSString *text);
- (void)type:(NSString *)line;
@end

NS_ASSUME_NONNULL_END
