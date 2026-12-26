/*
   Project: Builder
   Module:  BDConsole

   Copyright (C) 2020-2026 Andres Morales

   A text where a program writes, and where what is typed goes to it.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface BDConsole : NSTextView <NSTextViewDelegate>
+ (BDConsole *)consoleInScrollView:(NSScrollView *_Nonnull *_Nonnull)scroll frame:(NSRect)frame;
/// With each line typed, without its end.
@property (nonatomic, copy, nullable) void (^typed)(NSString *line);
- (void)append:(NSString *)text;
- (void)clear;
@end

NS_ASSUME_NONNULL_END
