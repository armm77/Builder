/*
   Project: Builder
   Module:  BDCompletionList

   Copyright (C) 2020-2026 Andres Morales

   The list of what may be written, under the insertion point.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDCompletionList.h"
#import "BDCompiler.h"
#import "BDPreferences.h"
#import "BDTheme.h"

static const NSInteger kRows = 9;

@interface BDCompletionView : NSView
@property (nonatomic, strong) NSArray<BDCompletion *> *completions;
@property (nonatomic) NSInteger selected, top;
@property (nonatomic) CGFloat rowHeight;
@property (nonatomic, copy) void (^picked)(NSInteger index);
- (void)_scrollTo:(NSInteger)top;
- (void)redraw;
@end

@interface BDCompletionList ()
+ (NSFont *)font;
+ (NSString *)titleOf:(BDCompletion *)completion;
@end

@implementation BDCompletionView

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (NSInteger)_rows { return MIN(kRows, (NSInteger)[_completions count]); }

- (void)_scrollTo:(NSInteger)top {
    _top = MAX(0, MIN(top, (NSInteger)[_completions count] - [self _rows]));
    [self redraw];
}

// A window of this kind is not painted unless it is flushed too.
- (void)redraw {
    [self display];
    [[self window] flushWindow];
}

- (void)drawRect:(NSRect)dirty {
    BDTheme *theme = [BDTheme current];
    NSRect r = [self bounds];
    [theme.marginEdge set];
    NSRectFill(r);
    [theme.background set];
    NSRectFill(NSInsetRect(r, 1, 1));
    NSFont *font = [BDCompletionList font];
    NSMutableParagraphStyle *cut = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
    [cut setLineBreakMode:NSLineBreakByTruncatingTail];
    NSDictionary *plain = @{ NSFontAttributeName : font, NSForegroundColorAttributeName : theme.text,
                             NSParagraphStyleAttributeName : cut };
    NSDictionary *faint = @{ NSFontAttributeName : font, NSForegroundColorAttributeName : theme.lineNumber };
    NSInteger rows = [self _rows];
    CGFloat right = NSMaxX(r) - ((NSInteger)[_completions count] > rows ? 12 : 6);
    for (NSInteger i = 0; i < rows && _top + i < (NSInteger)[_completions count]; i++) {
        BDCompletion *completion = _completions[_top + i];
        NSRect row = NSMakeRect(1, 1 + i * _rowHeight, NSWidth(r) - 2, _rowHeight);
        if (_top + i == _selected) {
            [theme.selection set];
            NSRectFill(row);
        }
        NSString *title = [BDCompletionList titleOf:completion];
        CGFloat type = MIN([completion.type sizeWithAttributes:faint].width, 160);
        CGFloat space = right - 6 - ([completion.type length] ? type + 14 : 0);
        [title drawInRect:NSMakeRect(6, NSMinY(row) + 1, space, _rowHeight - 1) withAttributes:plain];
        if ([completion.type length]) {
            [completion.type drawInRect:NSMakeRect(right - type, NSMinY(row) + 1, type + 1, _rowHeight - 1) withAttributes:faint];
        }
    }
    if ((NSInteger)[_completions count] > rows) {
        CGFloat height = rows * _rowHeight, knob = MAX(10, height * rows / [_completions count]);
        [theme.marginEdge set];
        NSRectFill(NSMakeRect(NSMaxX(r) - 7,
            1 + floor((height - knob) * _top / ([_completions count] - rows)), 5, floor(knob)));
    }
}

- (void)mouseDown:(NSEvent *)event {
    NSInteger row = _top + (NSInteger)(([self convertPoint:[event locationInWindow] fromView:nil].y - 1) / _rowHeight);
    if (row >= 0 && row < (NSInteger)[_completions count] && _picked) _picked(row);
}

- (void)scrollWheel:(NSEvent *)event { [self _scrollTo:_top - (NSInteger)([event deltaY] > 0 ? 3 : -3)]; }

@end

@implementation BDCompletionList {
    NSPanel *_panel;
    BDCompletionView *_view;
}

- (void)dealloc { [NSObject cancelPreviousPerformRequestsWithTarget:self]; }

+ (NSFont *)font {
    NSFont *font = [BDPreferences font];
    return [font pointSize] > 13 ? [NSFont fontWithName:[font fontName] size:13] : font;
}

// In one line, and without the marks of the arguments.
+ (NSString *)titleOf:(BDCompletion *)completion {
    NSString *title = [completion.text componentsSeparatedByString:@"\n"][0];
    title = [title stringByReplacingOccurrencesOfString:@"<#" withString:@""];
    return [title stringByReplacingOccurrencesOfString:@"#>" withString:@""];
}

+ (NSArray *)completions:(NSArray<BDCompletion *> *)all matching:(NSString *)typed wordsUsed:(NSSet *)words {
    NSMutableArray<NSArray *> *found = [NSMutableArray array];
    for (BDCompletion *completion in all) {
        NSString *name = completion.name;
        NSInteger rank = 0;
        if ([typed length]) {
            NSRange r = [name rangeOfString:typed options:NSCaseInsensitiveSearch];
            if (!r.length || (r.location && [typed length] < 3)) continue;
            rank = r.location ? 8 : [name hasPrefix:typed] ? 0 : 4;
        } else if ([name hasPrefix:@"_"]) {
            continue;
        }
        if ([name hasPrefix:@"_"] && ![typed hasPrefix:@"_"]) rank += 8;
        if (completion.inherited) rank += 1;
        // What is already used in the file is probably what is wanted.
        NSRange colon = [name rangeOfString:@":"];
        if (![words containsObject:colon.length ? [name substringToIndex:colon.location] : name]) rank += 2;
        [found addObject:@[ @(rank), completion ]];
    }
    [found sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
        NSComparisonResult order = [a[0] compare:b[0]];
        return order != NSOrderedSame ? order : [[a[1] name] caseInsensitiveCompare:[b[1] name]];
    }];
    if ([found count] > 300) [found removeObjectsInRange:NSMakeRange(300, [found count] - 300)];
    NSMutableArray *sorted = [NSMutableArray array];
    for (NSArray *pair in found) [sorted addObject:pair[1]];
    return sorted;
}

- (void)_make {
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 300, 100) styleMask:NSBorderlessWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setReleasedWhenClosed:NO];
    [_panel setBecomesKeyOnlyIfNeeded:YES];
    [_panel setHidesOnDeactivate:YES];
    [_panel setLevel:NSPopUpMenuWindowLevel];
    [_panel setExcludedFromWindowsMenu:YES];
    _view = [[BDCompletionView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    [_panel setContentView:_view];
    __weak BDCompletionList *weak = self;
    _view.picked = ^(NSInteger index) {
        BDCompletionList *list = weak;
        if (list.picked) list.picked(list->_view.completions[index]);
    };
}

- (BOOL)visible { return [_panel isVisible]; }
- (NSUInteger)count { return [_view.completions count]; }
- (BDCompletion *)selected {
    return self.visible && _view.selected < (NSInteger)[_view.completions count] ? _view.completions[_view.selected] : nil;
}

- (void)show:(NSArray<BDCompletion *> *)completions under:(NSRect)line {
    if (![completions count]) {
        [self close];
        return;
    }
    if (!_panel) [self _make];
    NSDictionary *attributes = @{ NSFontAttributeName : [BDCompletionList font] };
    _view.completions = completions;
    _view.selected = _view.top = 0;
    _view.rowHeight = ceil([@"Ág" sizeWithAttributes:attributes].height) + 2;
    CGFloat width = 0;
    for (NSUInteger i = 0; i < MIN([completions count], 40); i++) {
        CGFloat type = MIN([completions[i].type sizeWithAttributes:attributes].width, 160);
        width = MAX(width, [[BDCompletionList titleOf:completions[i]] sizeWithAttributes:attributes].width + type + 36);
    }
    width = ceil(MAX(180, MIN(width, 560)));
    CGFloat height = MIN(kRows, (NSInteger)[completions count]) * _view.rowHeight + 2;
    NSRect screen = [[NSScreen mainScreen] frame];
    CGFloat x = MAX(NSMinX(screen), MIN(NSMinX(line) - 7, NSMaxX(screen) - width));
    CGFloat y = NSMinY(line) - height - 1;
    if (y < NSMinY(screen)) y = NSMaxY(line) + 1;
    [_panel setFrame:NSMakeRect(x, y, width, height) display:NO];
    if (![_panel isVisible]) [_panel orderFront:nil];
    [_view setFrame:NSMakeRect(0, 0, width, height)];
    [_view redraw];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [self performSelector:@selector(_drawAgain) withObject:nil afterDelay:0.05];
}

// The server may give the window its size after it was drawn.
- (void)_drawAgain { [_view redraw]; }

- (void)move:(NSInteger)rows {
    NSInteger last = (NSInteger)[_view.completions count] - 1, row = _view.selected + rows;
    // One by one it goes round; by pages it stops at the ends.
    if (row < 0) row = rows == -1 ? last : 0;
    if (row > last) row = rows == 1 ? 0 : last;
    _view.selected = row;
    if (row < _view.top) [_view _scrollTo:row];
    else if (row >= _view.top + kRows) [_view _scrollTo:row - kRows + 1];
    [_view redraw];
}

- (void)close {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    if ([_panel isVisible]) [_panel orderOut:nil];
}

@end
