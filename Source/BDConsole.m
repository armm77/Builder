/*
   Project: Builder
   Module:  BDConsole

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDConsole.h"
#import <objc/runtime.h>

static const NSUInteger kMost = 400000;

@implementation BDConsole {
    NSUInteger _start;    // of what is being typed
}

+ (BDConsole *)consoleInScrollView:(NSScrollView **)scroll frame:(NSRect)frame {
    NSScrollView *view = *scroll = [[NSScrollView alloc] initWithFrame:frame];
    [view setHasVerticalScroller:YES];
    [view setBorderType:NSBezelBorder];
    NSSize size = [view contentSize];
    BDConsole *console = [[BDConsole alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    [console setMinSize:NSMakeSize(0, size.height)];
    [console setMaxSize:NSMakeSize(1e7, 1e7)];
    [console setVerticallyResizable:YES];
    [console setHorizontallyResizable:NO];
    [console setAutoresizingMask:NSViewWidthSizable];
    [[console textContainer] setWidthTracksTextView:YES];
    [console setRichText:NO];
    [console setUsesFindPanel:YES];
    [console setAllowsUndo:NO];
    [console setFont:[NSFont userFixedPitchFontOfSize:12]];
    [console setDelegate:console];
    [view setDocumentView:console];
    return console;
}

- (NSDictionary *)_attributes { return @{ NSFontAttributeName : [NSFont userFixedPitchFontOfSize:12] }; }

- (void)append:(NSString *)text {
    if (![text length]) return;
    BOOL atEnd = NSMaxY([self visibleRect]) >= NSMaxY([self bounds]) - 30;
    NSTextStorage *storage = [self textStorage];
    NSRange selected = [self selectedRange];
    [storage beginEditing];
    [storage insertAttributedString:[[NSAttributedString alloc] initWithString:text attributes:[self _attributes]]
                            atIndex:_start];
    if (selected.location >= _start) selected.location += [text length];
    _start += [text length];
    if (_start > kMost) {
        NSUInteger cut = _start - kMost * 3 / 4;
        [storage deleteCharactersInRange:NSMakeRange(0, cut)];
        _start -= cut;
        selected = NSMakeRange(selected.location > cut ? selected.location - cut : 0, 0);
    }
    [storage endEditing];
    [self setSelectedRange:selected];
    if (atEnd) [self scrollRangeToVisible:NSMakeRange([storage length], 0)];
}

- (void)clear {
    [[self textStorage] setAttributedString:[[NSAttributedString alloc] initWithString:@"" attributes:[self _attributes]]];
    _start = 0;
    [self setSelectedRange:NSMakeRange(0, 0)];
}

// What was written is not changed: typing there goes to the end.
- (void)insertText:(id)text {
    if ([self selectedRange].location < _start) [self setSelectedRange:NSMakeRange([[self string] length], 0)];
    [self setTypingAttributes:[self _attributes]];
    [super insertText:text];
}

- (BOOL)textView:(NSTextView *)view shouldChangeTextInRange:(NSRange)range replacementString:(NSString *)string {
    return range.location >= _start;
}

- (BOOL)textView:(NSTextView *)view doCommandBySelector:(SEL)command {
    if (!sel_isEqual(command, @selector(insertNewline:))) return NO;
    NSString *line = [[self string] substringFromIndex:_start];
    [[self textStorage] appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:[self _attributes]]];
    _start = [[self string] length];
    [self setSelectedRange:NSMakeRange(_start, 0)];
    [self scrollRangeToVisible:NSMakeRange(_start, 0)];
    if (_typed) _typed(line);
    return YES;
}

@end
