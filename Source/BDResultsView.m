/*
   Project: Builder
   Module:  BDResultsView

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDResultsView.h"

static const CGFloat kRow = 18.0;

@implementation BDResult
@end

@implementation BDResultsView {
    NSMutableArray *_rows;    // a file name, or the number of a result
    NSColor *_color;
}

+ (BDResultsView *)viewInScrollView:(NSScrollView **)result frame:(NSRect)frame color:(NSColor *)color {
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSBezelBorder];
    [scroll setBackgroundColor:color];
    NSSize size = [scroll contentSize];
    BDResultsView *view = [[self alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    view->_color = color;
    view->_selected = -1;
    [view setAutoresizingMask:NSViewWidthSizable];
    [scroll setDocumentView:view];
    *result = scroll;
    return view;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (void)setSelected:(NSInteger)selected {
    _selected = selected;
    for (NSUInteger row = 0; row < [_rows count]; row++) {
        if ([_rows[row] isKindOfClass:[NSNumber class]] && [_rows[row] integerValue] == selected) {
            [self scrollRectToVisible:NSMakeRect(0, row * kRow, 1, kRow + 2)];
        }
    }
    [self setNeedsDisplay:YES];
}

- (void)reload {
    _rows = [NSMutableArray array];
    NSString *file = nil;
    for (NSUInteger i = 0; i < [_results count]; i++) {
        NSString *own = _results[i].file ?: @"";
        if (![own isEqualToString:file]) {
            if ([own length]) [_rows addObject:[own lastPathComponent]];
            file = own;
        }
        [_rows addObject:@(i)];
    }
    NSRect frame = [self frame];
    frame.size.height = MAX([_rows count] * kRow + 4, NSHeight([[self superview] bounds]));
    frame.size.width = NSWidth([[self superview] bounds]);
    [self setFrame:frame];
    [self setNeedsDisplay:YES];
}

- (void)_drawSignAt:(CGFloat)y warning:(BOOL)warning {
    NSBezierPath *sign = [NSBezierPath bezierPath];
    [sign moveToPoint:NSMakePoint(18, y + 3)];
    [sign lineToPoint:NSMakePoint(24, y + 14)];
    [sign lineToPoint:NSMakePoint(12, y + 14)];
    [sign closePath];
    [[NSColor colorWithCalibratedRed:1 green:0.85 blue:0.2 alpha:1] set];
    [sign fill];
    [sign setLineWidth:warning ? 1 : 2];
    [(warning ? [NSColor darkGrayColor] : [NSColor colorWithCalibratedRed:0.7 green:0 blue:0 alpha:1]) set];
    [sign stroke];
}

- (void)drawRect:(NSRect)dirty {
    [_color set];
    NSRectFill(dirty);
    NSFont *font = [NSFont systemFontOfSize:12];
    NSUInteger first = MAX(0, floor((NSMinY(dirty) - 1) / kRow));
    for (NSUInteger r = first; r < [_rows count] && 1 + r * kRow < NSMaxY(dirty); r++) {
        id row = _rows[r];
        CGFloat y = 1 + r * kRow;
        if ([row isKindOfClass:[NSString class]]) {
            [row drawAtPoint:NSMakePoint(10, y + 1)
               withAttributes:@{ NSFontAttributeName : font, NSUnderlineStyleAttributeName : @1 }];
            continue;
        }
        BDResult *result = _results[[row integerValue]];
        if ([row integerValue] == _selected) {
            [[NSColor whiteColor] set];
            NSRectFill(NSMakeRect(0, y, NSWidth([self bounds]), kRow));
        }
        if (result.kind != BDResultMatch) [self _drawSignAt:y warning:result.kind == BDResultWarning];
        NSColor *color = result.kind == BDResultError ? [NSColor colorWithCalibratedRed:0.45 green:0.1 blue:0.05 alpha:1]
                                                      : [NSColor blackColor];
        [result.message drawAtPoint:NSMakePoint(result.kind == BDResultMatch ? 22 : 30, y + 1)
                     withAttributes:@{ NSFontAttributeName : font, NSForegroundColorAttributeName : color }];
    }
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    NSInteger row = (NSInteger)floor((p.y - 1) / kRow);
    if (row < 0 || row >= (NSInteger)[_rows count] || ![_rows[row] isKindOfClass:[NSNumber class]]) return;
    _picked([_rows[row] integerValue]);
}

@end

@implementation BDNameList {
    NSArray<NSString *> *_names;
    NSArray<NSImage *> *_images;
}

+ (BDNameList *)listInScrollView:(NSScrollView **)result frame:(NSRect)frame {
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSBezelBorder];
    [scroll setBackgroundColor:[NSColor lightGrayColor]];
    NSSize size = [scroll contentSize];
    BDNameList *list = [[self alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    list->_selected = -1;
    [list setAutoresizingMask:NSViewWidthSizable];
    [scroll setDocumentView:list];
    *result = scroll;
    return list;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (CGFloat)_rowHeight { return _images ? 20 : 16; }

- (void)setNames:(NSArray *)names images:(NSArray *)images selected:(NSInteger)selected {
    _names = [names copy];
    _images = [images copy];
    _selected = selected;
    NSSize clip = [[self superview] bounds].size;
    [self setFrameSize:NSMakeSize(clip.width, MAX([names count] * [self _rowHeight], clip.height))];
    if (selected >= 0) [self scrollRectToVisible:NSMakeRect(0, selected * [self _rowHeight], 1, [self _rowHeight])];
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirty {
    CGFloat height = [self _rowHeight];
    [[NSColor lightGrayColor] set];
    NSRectFill(dirty);
    NSDictionary *attributes = @{ NSFontAttributeName : [NSFont systemFontOfSize:12] };
    for (NSUInteger i = 0; i < [_names count]; i++) {
        CGFloat y = i * height;
        if ((NSInteger)i == _selected) {
            [[NSColor whiteColor] set];
            NSRectFill(NSMakeRect(0, y, NSWidth([self bounds]), height));
        }
        if (_images) {
            [_images[i] drawInRect:NSMakeRect(2, y + 1, 18, 18) fromRect:NSZeroRect
                         operation:NSCompositeSourceOver fraction:1 respectFlipped:YES hints:nil];
        }
        [_names[i] drawAtPoint:NSMakePoint(_images ? 22 : 3, y + (_images ? 2 : 0)) withAttributes:attributes];
    }
}

- (void)mouseDown:(NSEvent *)event {
    NSInteger row = (NSInteger)floor([self convertPoint:[event locationInWindow] fromView:nil].y / [self _rowHeight]);
    if (row < 0) return;
    _selected = row < (NSInteger)[_names count] ? row : -1;
    [self setNeedsDisplay:YES];
    if (_selected >= 0 && _picked) _picked(_selected);
}

@end
