/*
   Project: Builder
   Module:  BDWidgets

   Copyright (C) 2020-2026 Andres Morales

   Artwork and the small controls shared by the windows.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface BDWidgets : NSObject
/// A TIFF of the bundle, or nil.
+ (nullable NSImage *)artworkNamed:(NSString *)name;
/// A 40×40 button of a tool bar; it has the title when the image is missing.
+ (NSButton *)toolButtonWithImage:(NSString *)image title:(NSString *)title
                           target:(id)target action:(SEL)action;
+ (NSTextField *)labelWithText:(NSString *)text frame:(NSRect)frame
                     alignment:(NSTextAlignment)alignment;
/// A groove across the view.
+ (NSBox *)lineAt:(CGFloat)y width:(CGFloat)width;
/// The background of the lists of results.
+ (NSColor *)sandColor;
+ (NSImage *)iconOfFile:(NSString *)path;
@end

/// A flipped view, to lay out from the top.
@interface BDFlippedView : NSView
@end

/// The mark at the right of an entry of the browser.
typedef NS_ENUM(NSInteger, BDMark) { BDMarkNone, BDMarkBranch, BDMarkLoaded, BDMarkModified };

@interface BDBrowserCell : NSBrowserCell
@property (nonatomic) BDMark mark;
@end

NS_ASSUME_NONNULL_END
