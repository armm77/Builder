/*
   Project: Builder
   Module:  BDTaskInspector

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDTaskInspector.h"
#import "BDBreakpoints.h"
#import "BDDebugger.h"
#import "BDProjectWindow.h"
#import "BDResultsView.h"
#import "BDWidgets.h"

@implementation BDTaskInspector {
    NSPopUpButton *_pages;
    NSTextField *_status;
    BDNameList *_stackList, *_pointList;
    NSScrollView *_stackScroll, *_pointScroll;
    NSButton *_switch, *_remove;
    NSArray<BDFrame *> *_stack;
    NSArray<BDBreakpoint *> *_points;
    NSString *_statusText;
    NSInteger _selected;
}

+ (NSString *)title { return @"Task Inspector"; }
+ (NSSize)size { return NSMakeSize(300, 300); }
+ (NSPoint)offset { return NSMakePoint(420, 120); }
+ (BOOL)isResizable { return YES; }

- (void)makeContents:(NSView *)content {
    [self.panel setMinSize:NSMakeSize(260, 200)];
    _pages = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(89, 9, 122, 20) pullsDown:NO];
    [_pages addItemsWithTitles:@[ @"Stack", @"Breakpoints" ]];
    [_pages setTarget:self];
    [_pages setAction:@selector(_showPage:)];
    [_pages setAutoresizingMask:NSViewMinXMargin | NSViewMaxXMargin];
    [content addSubview:_pages];
    NSBox *line = [BDWidgets lineAt:37 width:300];
    [line setAutoresizingMask:NSViewWidthSizable];
    [content addSubview:line];
    _status = [BDWidgets labelWithText:_statusText ?: @"" frame:NSMakeRect(8, 45, 284, 17) alignment:NSLeftTextAlignment];
    [_status setAutoresizingMask:NSViewWidthSizable];
    [content addSubview:_status];
    NSScrollView *scroll;
    _stackList = [BDNameList listInScrollView:&scroll frame:NSMakeRect(8, 66, 284, 226)];
    _stackScroll = scroll;
    _pointList = [BDNameList listInScrollView:&scroll frame:NSMakeRect(8, 45, 284, 213)];
    _pointScroll = scroll;
    for (NSScrollView *each in @[ _stackScroll, _pointScroll ]) {
        [each setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [content addSubview:each];
    }
    __weak BDTaskInspector *weak = self;
    _stackList.picked = ^(NSInteger index) { [weak _pickFrame:index]; };
    _pointList.picked = ^(NSInteger index) { [weak _pickPoint:index]; };
    _switch = [[NSButton alloc] initWithFrame:NSMakeRect(165, 267, 61, 24)];
    [_switch setAction:@selector(_switch:)];
    _remove = [[NSButton alloc] initWithFrame:NSMakeRect(231, 267, 61, 24)];
    [_remove setTitle:@"Remove"];
    [_remove setAction:@selector(_remove:)];
    for (NSButton *button in @[ _switch, _remove ]) {
        [button setTarget:self];
        [button setAutoresizingMask:NSViewMinXMargin | NSViewMinYMargin];
        [content addSubview:button];
    }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_pointsChanged:)
                                                 name:BDBreakpointsDidChangeNotification object:self.owner.breakpoints];
    [self _showPage:nil];
    [self _pointsChanged:nil];
}

- (void)_showPage:(id)sender {
    BOOL points = [_pages indexOfSelectedItem] == 1;
    for (NSView *view in @[ _status, _stackScroll ]) [view setHidden:points];
    for (NSView *view in @[ _pointScroll, _switch, _remove ]) [view setHidden:!points];
}

- (void)setStatus:(NSString *)status stack:(NSArray *)stack selected:(NSInteger)selected {
    _stack = stack;
    _statusText = status;
    [_status setStringValue:status];
    NSMutableArray *names = [NSMutableArray array];
    NSInteger row = -1;
    for (BDFrame *frame in stack) {
        if (frame.index == selected) row = [names count];
        [names addObject:frame.file
            ? [NSString stringWithFormat:@"%ld  %@  %@:%lu", (long)frame.index, frame.function, [frame.file lastPathComponent],
                                         (unsigned long)frame.line]
            : [NSString stringWithFormat:@"%ld  %@  (%@)", (long)frame.index, frame.function, frame.module]];
    }
    [_stackList setNames:names images:nil selected:row];
}

- (void)_pickFrame:(NSInteger)index {
    if (index >= 0 && index < (NSInteger)[_stack count] && _picked) _picked(_stack[index]);
}

- (void)_pointsChanged:(NSNotification *)note {
    _points = self.owner.breakpoints.all;
    NSMutableArray *names = [NSMutableArray array];
    for (BDBreakpoint *point in _points) {
        [names addObject:[NSString stringWithFormat:@"%@:%lu%@", [point.file lastPathComponent], (unsigned long)point.line,
                                                    point.enabled ? @"" : @"  (disabled)"]];
    }
    if (_selected >= (NSInteger)[_points count]) _selected = (NSInteger)[_points count] - 1;
    if (_selected < 0 && [_points count]) _selected = 0;
    [_pointList setNames:names images:nil selected:_selected];
    [self _showButtons];
}

- (void)_showButtons {
    BDBreakpoint *point = _selected >= 0 && _selected < (NSInteger)[_points count] ? _points[_selected] : nil;
    [_switch setTitle:point && !point.enabled ? @"Enable" : @"Disable"];
    [_switch setEnabled:point != nil];
    [_remove setEnabled:point != nil];
}

- (void)_pickPoint:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_points count]) return;
    _selected = index;
    BDBreakpoint *point = _points[index];
    [self _pointsChanged:nil];
    [self.owner showFileAtPath:point.file line:point.line message:nil];
}

- (void)_switch:(id)sender { [self.owner.breakpoints setEnabled:!_points[_selected].enabled of:_points[_selected]]; }
- (void)_remove:(id)sender { [self.owner.breakpoints remove:_points[_selected]]; }

@end
