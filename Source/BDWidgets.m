/*
   Project: Builder
   Module:  BDWidgets

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDWidgets.h"

@implementation BDWidgets

+ (NSImage *)artworkNamed:(NSString *)name {
    static NSMutableDictionary *cache;
    if (!cache) cache = [NSMutableDictionary dictionary];
    NSImage *image = cache[name];
    if (!image) {
        NSString *path = [[NSBundle mainBundle] pathForResource:name ofType:@"tiff"];
        image = path ? [[NSImage alloc] initWithContentsOfFile:path] : nil;
        if (image) cache[name] = image;
    }
    return image;
}

+ (NSButton *)toolButtonWithImage:(NSString *)name title:(NSString *)title
                           target:(id)target action:(SEL)action {
    NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 40, 40)];
    NSImage *image = [self artworkNamed:name];
    [button setButtonType:NSMomentaryPushInButton];
    if (image) {
        [button setImage:image];
        [button setImagePosition:NSImageOnly];
    } else {
        [button setFont:[NSFont systemFontOfSize:9]];
        [button setTitle:title];
    }
    [button setToolTip:title];
    [button setTarget:target];
    [button setAction:action];
    return button;
}

+ (NSTextField *)labelWithText:(NSString *)text frame:(NSRect)frame
                     alignment:(NSTextAlignment)alignment {
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    [label setStringValue:text];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBezeled:NO];
    [label setBordered:NO];
    [label setDrawsBackground:NO];
    [label setFont:[NSFont systemFontOfSize:12]];
    [label setAlignment:alignment];
    return label;
}

+ (NSBox *)lineAt:(CGFloat)y width:(CGFloat)width {
    NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(0, y, width, 2)];
    [line setBoxType:NSBoxSeparator];
    [line setAutoresizingMask:NSViewWidthSizable];
    return line;
}

+ (NSColor *)sandColor {
    return [NSColor colorWithCalibratedRed:0.81 green:0.76 blue:0.57 alpha:1];
}

+ (NSImage *)iconOfFile:(NSString *)path {
    NSDictionary *names = @{ @"m" : @"mfile", @"mm" : @"mfile", @"h" : @"hfile", @"c" : @"cfile",
                             @"project" : @"projfile" };
    NSString *name = names[[path pathExtension]];
    return (name ? [self artworkNamed:name] : nil) ?: [[NSWorkspace sharedWorkspace] iconForFile:path];
}

@end

@implementation BDFlippedView
- (BOOL)isFlipped { return YES; }
@end

@implementation BDBrowserCell

- (id)copyWithZone:(NSZone *)zone {
    BDBrowserCell *copy = [super copyWithZone:zone];
    copy->_mark = _mark;
    return copy;
}

- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view {
    BOOL lit = [self isHighlighted] || [self state] == NSOnState;
    [(lit ? [NSColor whiteColor] : [NSColor lightGrayColor]) set];
    NSRectFill(frame);

    NSImage *arrow = nil;
    if (_mark == BDMarkModified) arrow = [BDWidgets artworkNamed:@"menuRightArrowRed"];
    if (_mark == BDMarkLoaded) arrow = [BDWidgets artworkNamed:@"menuRightArrowYellow"];
    if (!arrow && _mark != BDMarkNone) arrow = [NSImage imageNamed:@"NSMenuArrow"];
    CGFloat right = 2;
    if (arrow) {
        NSSize s = [arrow size];
        NSRect r = NSMakeRect(NSMaxX(frame) - s.width - 2, floor(NSMidY(frame) - s.height / 2),
                              s.width, s.height);
        [arrow drawInRect:r fromRect:NSZeroRect operation:NSCompositeSourceOver
                 fraction:1 respectFlipped:YES hints:nil];
        right = s.width + 3;
    }
    NSDictionary *attrs = @{ NSFontAttributeName : [self font] ?: [NSFont systemFontOfSize:12] };
    NSString *text = [self stringValue];
    CGFloat height = [text sizeWithAttributes:attrs].height;
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(NSMakeRect(NSMinX(frame), NSMinY(frame), NSWidth(frame) - right, NSHeight(frame)));
    [text drawAtPoint:NSMakePoint(NSMinX(frame) + 3, floor(NSMidY(frame) - height / 2)) withAttributes:attrs];
    [NSGraphicsContext restoreGraphicsState];
}

@end
