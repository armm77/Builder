/*
   Project: Builder
   Module:  BDProjectPanel

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDProjectPanel.h"
#import "BDProject.h"
#import "BDProjectWindow.h"
#import "BDWidgets.h"

@implementation BDProjectPanel

+ (NSString *)title { return @""; }
+ (NSSize)size { return NSMakeSize(300, 200); }
+ (NSPoint)offset { return NSMakePoint(60, 60); }
+ (BOOL)isResizable { return NO; }
- (void)makeContents:(NSView *)content {}

- (instancetype)initWithProjectWindow:(BDProjectWindow *)owner {
    if ((self = [super init])) {
        _owner = owner;
        NSRect r = { NSZeroPoint, [[self class] size] };
        NSUInteger style = NSTitledWindowMask | NSClosableWindowMask;
        if ([[self class] isResizable]) style |= NSResizableWindowMask;
        _panel = [[NSPanel alloc] initWithContentRect:r styleMask:style backing:NSBackingStoreBuffered defer:NO];
        [_panel setTitle:[NSString stringWithFormat:@"%@ - %@", [owner.project name], [[self class] title]]];
        [_panel setReleasedWhenClosed:NO];
        [_panel setHidesOnDeactivate:YES];
        [_panel setFloatingPanel:YES];
        [_panel setDelegate:self];
        NSRect main = [[owner window] frame], screen = [[NSScreen mainScreen] visibleFrame];
        NSPoint offset = [[self class] offset];
        CGFloat x = MIN(NSMinX(main) + offset.x, NSMaxX(screen) - NSWidth([_panel frame]));
        CGFloat y = MAX(NSMaxY(main) - offset.y, NSMinY(screen) + NSHeight([_panel frame]));
        [_panel setFrameTopLeftPoint:NSMakePoint(MAX(x, NSMinX(screen)), y)];
        BDFlippedView *content = [[BDFlippedView alloc] initWithFrame:r];
        [_panel setContentView:content];
        [self makeContents:content];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_panel setDelegate:nil];
}

- (void)show { [_panel makeKeyAndOrderFront:nil]; }
- (void)close { [_panel orderOut:nil]; }

@end
