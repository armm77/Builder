/*
   Project: Builder
   Module:  BDTheme

   Copyright (C) 2020-2026 Andres Morales

   The colours of the text being edited: a light theme and a dark one.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <AppKit/AppKit.h>
#import "BDSource.h"

NS_ASSUME_NONNULL_BEGIN

@interface BDTheme : NSObject

+ (NSArray<NSString *> *)names;
/// The one of the preferences; while something is printed, the light one.
+ (BDTheme *)current;
+ (BDTheme *)light;
+ (BOOL)printing;
+ (void)setPrinting:(BOOL)printing;

@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSColor *background, *text, *caret, *selection, *currentLine;
@property (nonatomic, readonly) NSColor *marked;         // the line of an error of a build
@property (nonatomic, readonly) NSColor *use;            // the other uses of a word
@property (nonatomic, readonly) NSColor *bracket;        // the one that matches
@property (nonatomic, readonly) NSColor *placeholder;    // an argument to be written
@property (nonatomic, readonly) NSColor *margin, *marginEdge, *lineNumber;
@property (nonatomic, readonly) NSColor *error, *warning;
- (NSColor *)colourOf:(BDToken)token;

@end

NS_ASSUME_NONNULL_END
