/*
   Project: Builder
   Module:  BDEditor

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDEditor.h"
#import <objc/runtime.h>
#import "BDBreakpoints.h"
#import "BDCompiler.h"
#import "BDCompletionList.h"
#import "BDPreferences.h"
#import "BDTheme.h"
#import "BDWidgets.h"

NSString *const BDEditorStateDidChangeNotification = @"BDEditorStateDidChangeNotification";
NSString *const BDEditorPlaceDidChangeNotification = @"BDEditorPlaceDidChangeNotification";

static BOOL gShowsInvisibles;
static void (^gFound)(BDEditor *, NSString *);

static const CGFloat kMargin = 22;    // of the breakpoints; with the numbers it may be wider

@interface BDEditor ()
- (void)_viewIsUsed:(NSTextView *)view;
- (void)_viewIsLeft:(NSTextView *)view;
- (NSRange)_rangeOfLine:(NSUInteger)line;
- (NSUInteger)_lineOf:(NSUInteger)place;
- (NSUInteger)_countOfLines;
- (NSArray<BDProblem *> *)_problems;
- (NSRange)_bracketsAt:(NSUInteger)place;
- (void)_changeTheme;
- (BOOL)_view:(NSTextView *)view key:(NSEvent *)event;
- (BOOL)_view:(NSTextView *)view willType:(NSString *)string;
- (void)_view:(NSTextView *)view typed:(NSString *)string;
@end

static BOOL BDIsWord(unichar c) {
    static NSCharacterSet *letters;
    if (!letters) letters = [NSCharacterSet alphanumericCharacterSet];
    return c == '_' || [letters characterIsMember:c];
}

// ── The view ──────────────────────────────────────────────────────────────────

@interface BDTextView : NSTextView
@property (nonatomic, weak) BDEditor *editor;
- (void)checkMargin;
- (void)updateMargin;
- (void)placeChanged;
@end

@implementation BDTextView {
    CGFloat _margin;
    NSRect _dirty;
    BOOL _typing;
    NSRect _currentLine;    // as they are drawn
    NSRange _brackets;
    NSString *_word;
}

- (BOOL)_hasMargin {
    if (![BDSource isSourceFile:_editor.path] || _editor.rich || [BDTheme printing]) return NO;
    return _editor.breakpoints.shown || [BDPreferences showsLineNumbers];
}

- (NSDictionary *)_numberAttributes {
    NSFont *font = [BDPreferences font];
    return @{ NSFontAttributeName : [NSFont fontWithName:[font fontName] size:MIN(11, MAX(8, [font pointSize] - 1))] ?: font,
              NSForegroundColorAttributeName : [BDTheme current].lineNumber };
}

// An even number, for the inset is half of it.
- (CGFloat)_newMargin {
    if (![self _hasMargin]) return 0;
    if (![BDPreferences showsLineNumbers]) return kMargin;
    NSString *last = [NSString stringWithFormat:@"%lu", (unsigned long)MAX(100, [_editor _countOfLines])];
    return MAX(kMargin, 2 * ceil(([last sizeWithAttributes:[self _numberAttributes]].width + 14) / 2));
}

// The inset is at both sides: half of the margin, all of it at the left.
- (void)invalidateTextContainerOrigin {
    [super invalidateTextContainerOrigin];
    _textContainerOrigin.x += [self textContainerInset].width;
}

// When there is one digit more, or less.
- (void)checkMargin {
    if ([self _newMargin] != _margin) [self updateMargin];
}

- (void)updateMargin {
    _margin = [self _newMargin];
    CGFloat inset = _margin / 2;
    if ([self textContainerInset].width != inset) {
        [self setTextContainerInset:NSMakeSize(inset, 0)];
        [self invalidateTextContainerOrigin];
        [[self textContainer] setContainerSize:NSMakeSize(NSWidth([self bounds]) - 2 * inset, 1e7)];
    }
    [[self window] invalidateCursorRectsForView:self];
    [self placeChanged];
    [self setNeedsDisplay:YES];
}

- (NSRect)_rectOfLine:(NSUInteger)line {
    NSRange range = [_editor _rangeOfLine:line];
    NSLayoutManager *layout = [self layoutManager];
    NSUInteger length = [[self string] length];
    NSRect r;
    if (range.location >= length) r = [layout extraLineFragmentRect];
    else {
        NSRange glyphs = [layout glyphRangeForCharacterRange:NSMakeRange(range.location, 1) actualCharacterRange:NULL];
        r = [layout lineFragmentRectForGlyphAtIndex:glyphs.location effectiveRange:NULL];
    }
    return NSMakeRect(0, NSMinY(r) + [self textContainerOrigin].y, _margin, NSHeight(r));
}

- (NSUInteger)_lineAt:(NSPoint)point {
    return [_editor _lineOf:[self _characterAt:NSMakePoint(_margin + 1, point.y)]];
}

- (NSUInteger)_characterAt:(NSPoint)point {
    NSLayoutManager *layout = [self layoutManager];
    NSUInteger length = [[self string] length];
    if (!length) return 0;
    NSPoint origin = [self textContainerOrigin];
    point = NSMakePoint(point.x - origin.x, point.y - origin.y);
    NSUInteger glyph = [layout glyphIndexForPoint:point inTextContainer:[self textContainer]];
    if (glyph >= [layout numberOfGlyphs]) return length;
    if (point.y > NSMaxY([layout lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL])) return length;
    return [layout characterIndexForGlyphAtIndex:glyph];
}

static void BDDrawTag(NSString *name, NSRect line, CGFloat width, CGFloat height, NSColor *color) {
    NSRect r = NSMakeRect(floor((kMargin - width) / 2), floor(NSMidY(line) - height / 2), width, height);
    NSImage *image = [BDWidgets artworkNamed:name];
    if (image) {
        [image drawInRect:r fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1 respectFlipped:YES hints:nil];
        return;
    }
    NSBezierPath *tag = [NSBezierPath bezierPath];
    [tag moveToPoint:NSMakePoint(NSMinX(r), NSMinY(r) + 2)];
    [tag lineToPoint:NSMakePoint(NSMaxX(r) - 5, NSMinY(r) + 2)];
    [tag lineToPoint:NSMakePoint(NSMaxX(r) - 1, NSMidY(r))];
    [tag lineToPoint:NSMakePoint(NSMaxX(r) - 5, NSMaxY(r) - 2)];
    [tag lineToPoint:NSMakePoint(NSMinX(r), NSMaxY(r) - 2)];
    [tag closePath];
    [color set];
    [tag fill];
}

// The characters of the lines that are seen in a part of the view.
- (NSRange)_linesIn:(NSRect)rect {
    NSLayoutManager *layout = [self layoutManager];
    NSPoint origin = [self textContainerOrigin];
    rect = NSMakeRect(0, NSMinY(rect) - origin.y, NSWidth([self bounds]), NSHeight(rect));
    NSRange glyphs = [layout glyphRangeForBoundingRect:rect inTextContainer:[self textContainer]];
    return [[self string] lineRangeForRange:[layout characterRangeForGlyphRange:glyphs actualGlyphRange:NULL]];
}

- (void)_drawMargin:(NSRect)dirty {
    BDTheme *theme = [BDTheme current];
    [theme.margin set];
    NSRectFill(NSMakeRect(0, NSMinY(dirty), _margin - 2, NSHeight(dirty)));
    [theme.marginEdge set];
    NSRectFill(NSMakeRect(_margin - 2, NSMinY(dirty), 1, NSHeight(dirty)));
    BDBreakpoints *breakpoints = _editor.breakpoints.shown ? _editor.breakpoints : nil;
    NSRange seen = [self _linesIn:dirty];
    NSUInteger first = [_editor _lineOf:seen.location], last = [_editor _lineOf:NSMaxRange(seen)];
    NSMutableIndexSet *tagged = [NSMutableIndexSet indexSet];
    for (BDBreakpoint *breakpoint in [breakpoints inFile:_editor.path]) [tagged addIndex:breakpoint.line];
    if ([breakpoints.stoppedFile isEqualToString:_editor.path]) [tagged addIndex:breakpoints.stoppedLine];

    NSMutableDictionary<NSNumber *, NSColor *> *problems = [NSMutableDictionary dictionary];
    for (BDProblem *problem in [_editor _problems]) {
        NSNumber *line = @([_editor _lineOf:problem.range.location]);
        if (problem.error || !problems[line]) problems[line] = problem.error ? theme.error : theme.warning;
    }
    if ([BDPreferences showsLineNumbers]) {
        NSMutableDictionary *attributes = [[self _numberAttributes] mutableCopy];
        NSUInteger current = [_editor _lineOf:[self selectedRange].location];
        for (NSUInteger line = first; line <= last; line++) {
            if ([tagged containsIndex:line]) continue;
            attributes[NSForegroundColorAttributeName] =
                problems[@(line)] ?: line == current ? theme.text : theme.lineNumber;
            NSString *number = [NSString stringWithFormat:@"%lu", (unsigned long)line];
            NSSize size = [number sizeWithAttributes:attributes];
            NSRect r = [self _rectOfLine:line];
            [number drawAtPoint:NSMakePoint(_margin - 5 - size.width, floor(NSMidY(r) - size.height / 2)) withAttributes:attributes];
        }
    }
    for (NSNumber *line in problems) {
        if ([line unsignedIntegerValue] < first || [line unsignedIntegerValue] > last) continue;
        NSRect r = [self _rectOfLine:[line unsignedIntegerValue]];
        [problems[line] set];
        NSRectFill(NSMakeRect(0, NSMinY(r), 3, NSHeight(r)));
    }
    for (BDBreakpoint *breakpoint in [breakpoints inFile:_editor.path]) {
        BDDrawTag(breakpoint.enabled ? @"BreakPoint" : @"BreakPointDis", [self _rectOfLine:breakpoint.line], 19, 12,
                  breakpoint.enabled ? [NSColor colorWithCalibratedRed:0.25 green:0.28 blue:0.42 alpha:1]
                                     : [NSColor grayColor]);
    }
    if ([breakpoints.stoppedFile isEqualToString:_editor.path]) {
        BDDrawTag(@"PC", [self _rectOfLine:breakpoints.stoppedLine], 11, 12,
                  [NSColor colorWithCalibratedRed:0.7 green:0 blue:0 alpha:1]);
    }
}

#pragma mark Behind the text

// The parts of the lines that a range takes.
- (void)_rectsOf:(NSRange)range do:(void (^)(NSRect rect))found {
    if (!range.length || NSMaxRange(range) > [[self string] length]) return;
    NSLayoutManager *layout = [self layoutManager];
    NSPoint origin = [self textContainerOrigin];
    NSRange glyphs = [layout glyphRangeForCharacterRange:range actualCharacterRange:NULL];
    while (glyphs.length) {
        NSRange line;
        [layout lineFragmentRectForGlyphAtIndex:glyphs.location effectiveRange:&line];
        NSRange part = NSIntersectionRange(line, glyphs);
        if (!part.length) break;
        NSRect r = [layout boundingRectForGlyphRange:part inTextContainer:[self textContainer]];
        found(NSIntegralRect(NSOffsetRect(r, origin.x, origin.y)));
        glyphs = NSMakeRange(NSMaxRange(part), NSMaxRange(glyphs) - NSMaxRange(part));
    }
}

- (void)drawViewBackgroundInRect:(NSRect)rect {
    if (_editor.rich) {
        [super drawViewBackgroundInRect:rect];
        return;
    }
    BDTheme *theme = [BDTheme current];
    rect = NSIntersectionRect(rect, _dirty);
    [theme.background set];
    NSRectFill(rect);
    if (![BDSource isSourceFile:_editor.path] || [BDTheme printing]) return;
    NSString *text = [self string];
    NSRange seen = [self _linesIn:rect];
    if (NSIntersectsRect(_currentLine, rect)) {
        [theme.currentLine set];
        NSRectFill(NSIntersectionRect(NSMakeRect(_margin, NSMinY(_currentLine), NSWidth(_currentLine), NSHeight(_currentLine)), rect));
    }
    void (^fill)(NSRect) = ^(NSRect r) { NSRectFill(NSIntersectionRect(r, rect)); };
    if (_word) {
        [theme.use set];
        for (NSRange all = seen;;) {
            NSRange use = [text rangeOfString:_word options:NSLiteralSearch range:all];
            if (!use.length) break;
            all = NSMakeRange(NSMaxRange(use), NSMaxRange(seen) - NSMaxRange(use));
            if (use.location && BDIsWord([text characterAtIndex:use.location - 1])) continue;
            if (NSMaxRange(use) < [text length] && BDIsWord([text characterAtIndex:NSMaxRange(use)])) continue;
            [self _rectsOf:use do:fill];
        }
    }
    if (_brackets.length) {
        [theme.bracket set];
        [self _rectsOf:NSMakeRange(_brackets.location, 1) do:fill];
        [self _rectsOf:NSMakeRange(NSMaxRange(_brackets) - 1, 1) do:fill];
    }
    [theme.placeholder set];
    for (NSRange left = seen;;) {
        NSRange start = [text rangeOfString:@"<#" options:NSLiteralSearch range:left];
        if (!start.length) break;
        NSRange end = [text rangeOfString:@"#>" options:NSLiteralSearch range:NSMakeRange(NSMaxRange(start), NSMaxRange(seen) - NSMaxRange(start))];
        if (!end.length) break;
        [self _rectsOf:NSMakeRange(start.location, NSMaxRange(end) - start.location) do:fill];
        left = NSMakeRange(NSMaxRange(end), NSMaxRange(seen) - NSMaxRange(end));
    }
}

#pragma mark The insertion point

- (NSRect)_newCurrentLine {
    NSRange selection = [self selectedRange];
    if (![BDPreferences showsCurrentLine] || selection.length || [[self window] firstResponder] != self) return NSZeroRect;
    NSRange line = [_editor _rangeOfLine:[_editor _lineOf:selection.location]];
    NSRect r = [self _rectOfLine:[_editor _lineOf:selection.location]];
    if (line.length) {    // a long one takes several
        NSLayoutManager *layout = [self layoutManager];
        NSUInteger last = [layout glyphRangeForCharacterRange:NSMakeRange(NSMaxRange(line) - 1, 1) actualCharacterRange:NULL].location;
        NSRect end = [layout lineFragmentRectForGlyphAtIndex:last effectiveRange:NULL];
        r.size.height = MAX(NSHeight(r), NSMaxY(end) + [self textContainerOrigin].y - NSMinY(r));
    }
    r.size.width = NSWidth([self bounds]);
    return r;
}

- (void)_redrawBrackets {
    if (!_brackets.length) return;
    void (^redraw)(NSRect) = ^(NSRect r) { [self setNeedsDisplayInRect:NSInsetRect(r, -1, -1)]; };
    [self _rectsOf:NSMakeRange(_brackets.location, 1) do:redraw];
    [self _rectsOf:NSMakeRange(NSMaxRange(_brackets) - 1, 1) do:redraw];
}

// Only what is not as it was is drawn again; the uses of the word, when the
// keys rest.
- (void)placeChanged {
    if (_editor.rich || ![BDSource isSourceFile:_editor.path]) return;
    NSRect line = [self _newCurrentLine];
    if (!NSEqualRects(line, _currentLine)) {
        [self setNeedsDisplayInRect:_currentLine];
        [self setNeedsDisplayInRect:line];
        _currentLine = line;
    }
    NSRange selection = [self selectedRange];
    NSRange brackets = selection.length || ![BDPreferences showsUsesOfWord] ? NSMakeRange(NSNotFound, 0)
                                                                            : [_editor _bracketsAt:selection.location];
    if (!NSEqualRanges(brackets, _brackets)) {
        [self _redrawBrackets];
        _brackets = brackets;
        [self _redrawBrackets];
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_showUses) object:nil];
    [self performSelector:@selector(_showUses) withObject:nil afterDelay:0.25];
}

- (void)_showUses {
    NSString *word = [BDPreferences showsUsesOfWord] && _editor.textView == self ? _editor.selectedWord : @"";
    BOOL isWord = [word length] > 1 && [word length] < 100 && !isdigit([word characterAtIndex:0]);
    for (NSUInteger i = 0; isWord && i < [word length]; i++) isWord = BDIsWord([word characterAtIndex:i]);
    if (!isWord) word = nil;
    if (word == _word || [word isEqualToString:_word]) return;
    _word = [word copy];
    [self setNeedsDisplayInRect:[self visibleRect]];
}

#pragma mark Problems

// A wave under what is wrong and, if there is room, the message after the line.
- (void)_drawProblems:(NSRect)dirty {
    NSArray<BDProblem *> *problems = [_editor _problems];
    if (![problems count]) return;
    BDTheme *theme = [BDTheme current];
    NSRange seen = [self _linesIn:dirty];
    NSString *text = [self string];
    NSMutableIndexSet *said = [NSMutableIndexSet indexSet];
    for (BDProblem *problem in problems) {
        NSUInteger place = problem.range.location;
        if (place < seen.location || place > NSMaxRange(seen)) continue;
        NSColor *colour = problem.error ? theme.error : theme.warning;
        NSRange range = problem.range;
        if (!range.length && place && (place >= [text length] || [text characterAtIndex:place] == '\n')) range.location--;
        range.length = MAX(range.length, 1);
        [self _rectsOf:range do:^(NSRect r) {
            NSBezierPath *wave = [NSBezierPath bezierPath];
            CGFloat y = NSMaxY(r) - 1.5, right = MAX(NSMaxX(r), NSMinX(r) + 7);
            [wave moveToPoint:NSMakePoint(NSMinX(r), y)];
            for (CGFloat x = NSMinX(r) + 2, up = -2; x <= right; x += 2, up = -2 - up) {
                [wave lineToPoint:NSMakePoint(x, y + up)];
            }
            [colour set];
            [wave setLineWidth:1];
            [wave stroke];
        }];
        // One message for each line.
        NSUInteger line = [_editor _lineOf:place];
        if ([said containsIndex:line]) continue;
        [said addIndex:line];
        NSRange whole = [_editor _rangeOfLine:line];
        NSUInteger end = NSMaxRange(whole);
        if (end > whole.location && [text characterAtIndex:end - 1] == '\n') end--;
        if (end == whole.location) continue;
        NSUInteger glyph = [[self layoutManager] glyphRangeForCharacterRange:NSMakeRange(end - 1, 1) actualCharacterRange:NULL].location;
        NSRect used = [[self layoutManager] lineFragmentUsedRectForGlyphAtIndex:glyph effectiveRange:NULL];
        __block CGFloat x = 0;
        [self _rectsOf:NSMakeRange(end - 1, 1) do:^(NSRect r) { x = NSMaxX(r) + 24; }];
        CGFloat space = NSWidth([self bounds]) - x - 6;
        if (space < 90) continue;
        NSMutableParagraphStyle *cut = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
        [cut setLineBreakMode:NSLineBreakByTruncatingTail];
        NSDictionary *attributes = @{ NSFontAttributeName : [NSFont systemFontOfSize:10], NSForegroundColorAttributeName : colour,
                                      NSParagraphStyleAttributeName : cut };
        CGFloat height = [problem.message sizeWithAttributes:attributes].height;
        CGFloat y = floor(NSMidY(used) + [self textContainerOrigin].y - height / 2);
        [problem.message drawInRect:NSMakeRect(x, y, space, height) withAttributes:attributes];
    }
}

#pragma mark Events

- (void)keyDown:(NSEvent *)event {
    if (![_editor _view:self key:event]) [super keyDown:event];
}

- (void)insertText:(id)string {
    if (_typing || ![string isKindOfClass:[NSString class]] || [string length] != 1) {
        [super insertText:string];
        return;
    }
    _typing = YES;
    BOOL done = [_editor _view:self willType:string];
    if (!done) [super insertText:string];
    _typing = NO;
    if (!done) [_editor _view:self typed:string];
}

// Escape, as in OPENSTEP.
- (void)complete:(id)sender { [_editor completeCode]; }

- (BOOL)resignFirstResponder {
    BOOL resigns = [super resignFirstResponder];
    if (resigns) [_editor _viewIsLeft:self];
    return resigns;
}

// On paper, without the dark background.
- (void)print:(id)sender {
    [BDTheme setPrinting:YES];
    [_editor _changeTheme];
    [super print:sender];
    [BDTheme setPrinting:NO];
    [_editor _changeTheme];
}

// A click puts a breakpoint, or turns it off and on; dragging it out removes
// it. When they are not shown, it selects the line.
- (void)_mouseDownInMargin:(NSEvent *)event {
    BDBreakpoints *breakpoints = _editor.breakpoints;
    NSUInteger line = [self _lineAt:[self convertPoint:[event locationInWindow] fromView:nil]];
    if (!breakpoints.shown) {
        [[self window] makeFirstResponder:self];
        [self setSelectedRange:[_editor _rangeOfLine:line]];
        return;
    }
    BDBreakpoint *breakpoint = [breakpoints inFile:_editor.path line:line];
    BOOL out = NO;
    while ([event type] != NSLeftMouseUp) {
        event = [[self window] nextEventMatchingMask:NSLeftMouseDraggedMask | NSLeftMouseUpMask];
        CGFloat x = [self convertPoint:[event locationInWindow] fromView:nil].x;
        out = x < -8 || x > _margin + 8;
    }
    if (!breakpoint && !out) [breakpoints addInFile:_editor.path line:line];
    else if (breakpoint && out) [breakpoints remove:breakpoint];
    else if (breakpoint) [breakpoints setEnabled:!breakpoint.enabled of:breakpoint];
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    if (gFound) return YES;
    return event && [self _hasMargin] && [self convertPoint:[event locationInWindow] fromView:nil].x < _margin;
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
    if (gFound) {
        void (^found)(BDEditor *, NSString *) = gFound;
        [BDEditor askForWord:nil];
        [[self window] makeFirstResponder:self];
        [self setSelectedRange:NSMakeRange([self _characterAt:point], 0)];
        found(_editor, _editor.selectedWord);
    } else if ([self _hasMargin] && point.x < _margin) {
        [self _mouseDownInMargin:event];
    } else {
        [super mouseDown:event];
    }
}

- (void)resetCursorRects {
    NSImage *image = gFound ? [BDWidgets artworkNamed:@"cursorDocumentation"] : nil;
    if (image) {
        [self addCursorRect:[self visibleRect] cursor:[[NSCursor alloc] initWithImage:image hotSpot:NSMakePoint(1, 1)]];
        return;
    }
    [super resetCursorRects];
    if ([self _hasMargin]) {
        NSRect margin = NSIntersectionRect([self visibleRect], NSMakeRect(0, 0, _margin, NSHeight([self bounds])));
        [self addCursorRect:margin cursor:[NSCursor arrowCursor]];
    }
}

- (BOOL)becomeFirstResponder {
    [_editor _viewIsUsed:self];
    return [super becomeFirstResponder];
}

- (void)drawRect:(NSRect)dirty {
    _dirty = dirty;
    [super drawRect:dirty];
    [self _drawProblems:dirty];
    if ([self _hasMargin] && NSMinX(dirty) < _margin) [self _drawMargin:dirty];
    if (!gShowsInvisibles) return;
    NSString *text = [self string];
    NSLayoutManager *layout = [self layoutManager];
    NSPoint origin = [self textContainerOrigin];
    NSRange glyphs = [layout glyphRangeForBoundingRect:NSOffsetRect(dirty, -origin.x, -origin.y)
                                       inTextContainer:[self textContainer]];
    NSRange range = [layout characterRangeForGlyphRange:glyphs actualGlyphRange:NULL];
    [[NSColor colorWithCalibratedRed:0.4 green:0.5 blue:0.8 alpha:1] set];
    for (NSUInteger i = range.location; i < NSMaxRange(range); i++) {
        unichar c = [text characterAtIndex:i];
        if (c != ' ' && c != '\t' && c != '\n') continue;
        NSUInteger glyph = [layout glyphRangeForCharacterRange:NSMakeRange(i, 1) actualCharacterRange:NULL].location;
        NSRect line = [layout lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL];
        CGFloat x = floor(origin.x + NSMinX(line) + [layout locationForGlyphAtIndex:glyph].x);
        CGFloat y = floor(origin.y + NSMidY(line));
        if (c == ' ') {
            NSRectFill(NSMakeRect(x + 3, y, 1, 1));
        } else if (c == '\t') {
            NSRectFill(NSMakeRect(x + 1, y, 6, 1));
            NSRectFill(NSMakeRect(x + 5, y - 1, 1, 3));
            NSRectFill(NSMakeRect(x + 4, y - 2, 1, 5));
        } else {
            NSRectFill(NSMakeRect(x + 1, y + 2, 5, 1));
            NSRectFill(NSMakeRect(x + 6, y - 2, 1, 5));
            NSRectFill(NSMakeRect(x + 2, y + 1, 1, 3));
        }
    }
}

@end

// ── The editor ────────────────────────────────────────────────────────────────

@implementation BDEditor {
    NSTextStorage *_storage;
    NSMutableArray<NSScrollView *> *_views;
    NSScrollView *_secondView;
    __weak NSTextView *_used;
    NSDate *_date;
    BOOL _modified, _coloured;
    NSStringEncoding _encoding;    // that of the file, kept when it is saved
    NSArray *_symbols;
    NSRange _edited;
    BOOL _editedComment;
    NSTextField *_message;
    NSRange _marked;
    NSMutableData *_lineStarts;    // of NSUInteger; nil when the text changes
    NSString *_code;               // without comments and strings; the same
    NSArray<BDProblem *> *_problems;
    BOOL _checking, _checkAgain;
    BDCompletionList *_list;
    NSArray<BDCompletion *> *_completions;
    NSSet<NSString *> *_words;
    NSUInteger _completed;         // where the word being completed begins
    NSUInteger _request;
    __weak NSTextView *_completing;
}

+ (BOOL)canEditFile:(NSString *)path {
    if ([BDSource isSourceFile:path] || [[path pathExtension] isEqualToString:@"rtf"]) {
        return [[NSFileManager defaultManager] isReadableFileAtPath:path];
    }
    BOOL folder = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] || folder) return NO;
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
    NSData *data = [file readDataOfLength:2048];
    [file closeFile];
    return data && !(memchr([data bytes], 0, [data length]));
}

+ (NSArray *)symbolsOfFile:(NSString *)path {
    NSString *text = [BDSource textOfFile:path];
    return text ? [BDSource symbolsOfText:text] : @[];
}

+ (BOOL)asksForWord { return gFound != nil; }
+ (void)askForWord:(void (^)(BDEditor *, NSString *))found {
    gFound = [found copy];
    for (NSWindow *window in [NSApp windows]) [window resetCursorRects];
}

+ (BOOL)showsInvisibles { return gShowsInvisibles; }
+ (void)setShowsInvisibles:(BOOL)shows { gShowsInvisibles = shows; }

- (instancetype)_initWithPath:(NSString *)path {
    if ((self = [super init])) {
        _path = [path copy];
        _coloured = [BDSource isSourceFile:path] && [BDPreferences coloursSyntax];
        _undoManager = [[NSUndoManager alloc] init];
        _storage = [[NSTextStorage alloc] init];
        _views = [NSMutableArray array];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_preferencesChanged:)
                                                     name:BDPreferencesDidChangeNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_breakpointsChanged:)
                                                     name:BDBreakpointsDidChangeNotification object:nil];
    }
    return self;
}

- (instancetype)initWithPath:(NSString *)path {
    if ((self = [self _initWithPath:path])) {
        if (![self _read]) return nil;
        _view = [self newView];
    }
    return self;
}

- (instancetype)initUntitledWithPath:(NSString *)path {
    if ((self = [self _initWithPath:path])) {
        _untitled = YES;
        _view = [self newView];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [_list close];
    for (NSScrollView *view in _views) [[view documentView] setDelegate:nil];
}

- (BOOL)_read {
    NSAttributedString *content = nil;
    if ([[_path pathExtension] isEqualToString:@"rtf"]) {
        NSData *data = [NSData dataWithContentsOfFile:_path];
        content = data ? [[NSAttributedString alloc] initWithRTF:data documentAttributes:NULL] : nil;
        _rich = content != nil;
    }
    if (!content) {
        NSString *text = [BDSource textOfFile:_path encoding:&_encoding];
        if (!text) return NO;
        content = [[NSAttributedString alloc] initWithString:text attributes:[self _attributes]];
    }
    [self _textIsNew];
    _problems = nil;
    [_storage setAttributedString:content];
    [_undoManager removeAllActions];
    [self _colourRange:NSMakeRange(0, [_storage length])];
    _date = [self _dateOnDisk];
    _modified = NO;
    _symbols = nil;
    return YES;
}

- (void)setPath:(NSString *)path {
    if (![path isEqualToString:_path]) [_breakpoints file:_path renamedTo:path];
    _path = [path copy];
    _untitled = NO;
    _symbols = nil;
    [self _preferencesChanged:nil];
}

#pragma mark Views

- (NSDictionary *)_attributes {
    NSFont *font = [BDPreferences font];
    NSMutableParagraphStyle *style = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
    [style setTabStops:@[]];
    [style setDefaultTabInterval:[@" " sizeWithAttributes:@{ NSFontAttributeName : font }].width *
                                 ([BDPreferences indentsWithTabs] ? [BDPreferences indentWidth] : 8)];
    return @{ NSFontAttributeName : font, NSParagraphStyleAttributeName : style,
              NSForegroundColorAttributeName : [BDTheme current].text };
}

- (NSScrollView *)newView {
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 500, 300)];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSBezelBorder];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    NSSize size = [scroll contentSize];
    NSLayoutManager *layout = [[NSLayoutManager alloc] init];
    NSTextContainer *container = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(size.width, 1e7)];
    [layout addTextContainer:container];
    [_storage addLayoutManager:layout];
    BDTextView *view = [[BDTextView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)
                                           textContainer:container];
    view.editor = self;
    [view setMinSize:NSMakeSize(0, size.height)];
    [view setMaxSize:NSMakeSize(1e7, 1e7)];
    [view setVerticallyResizable:YES];
    [view setHorizontallyResizable:NO];
    [view setAutoresizingMask:NSViewWidthSizable];
    [container setWidthTracksTextView:YES];
    [view setRichText:_rich];
    [view setUsesFontPanel:_rich];
    if (!_rich) [view setTypingAttributes:[self _attributes]];
    [view setAllowsUndo:YES];
    [view setUsesFindPanel:YES];
    [view setDelegate:self];
    [scroll setDocumentView:view];
    [self _dress:scroll];
    [view setSelectedRange:NSMakeRange(0, 0)];
    [[scroll contentView] setPostsFrameChangedNotifications:YES];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_resized:)
        name:NSViewFrameDidChangeNotification object:[scroll contentView]];
    [_views addObject:scroll];
    [view updateMargin];
    return scroll;
}

- (void)_dress:(NSScrollView *)scroll {
    BDTheme *theme = _rich ? [BDTheme light] : [BDTheme current];
    NSTextView *view = [scroll documentView];
    [scroll setBackgroundColor:theme.background];
    [view setBackgroundColor:theme.background];
    [view setInsertionPointColor:theme.caret];
    [view setSelectedTextAttributes:@{ NSBackgroundColorAttributeName : theme.selection,
                                         NSForegroundColorAttributeName : theme.text }];
}

- (void)setBreakpoints:(BDBreakpoints *)breakpoints {
    _breakpoints = breakpoints;
    [self _breakpointsChanged:nil];
}

- (void)_breakpointsChanged:(NSNotification *)note {
    if (note && [note object] != _breakpoints) return;
    for (NSScrollView *view in _views) [(BDTextView *)[view documentView] updateMargin];
}

- (NSScrollView *)secondView {
    if (!_secondView) _secondView = [self newView];
    return _secondView;
}

- (void)closeView:(NSScrollView *)view {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:NSViewFrameDidChangeNotification
                                                  object:[view contentView]];
    NSTextView *text = [view documentView];
    if (_used == text) _used = nil;
    [text setDelegate:nil];
    [_storage removeLayoutManager:[text layoutManager]];
    [_views removeObject:view];
}

- (void)_viewIsUsed:(NSTextView *)view {
    _used = view;
    // It is the first responder when this ends.
    [view performSelector:@selector(placeChanged) withObject:nil afterDelay:0];
}

- (void)_viewIsLeft:(NSTextView *)view {
    [self _stopCompleting];
    [view performSelector:@selector(placeChanged) withObject:nil afterDelay:0];
}

- (NSTextView *)textView { return _used ?: [_view documentView]; }

- (NSUndoManager *)undoManagerForTextView:(NSTextView *)view { return _undoManager; }

- (NSString *)text { return [_storage string]; }

// The text fills the view though it is short, to take the clicks.
- (void)_resized:(NSNotification *)note {
    for (NSScrollView *scroll in _views) {
        if ([scroll contentView] != [note object]) continue;
        [(NSTextView *)[scroll documentView] setMinSize:NSMakeSize(0, [scroll contentSize].height)];
        [[scroll documentView] sizeToFit];
        [(BDTextView *)[scroll documentView] placeChanged];
    }
}

- (void)_changeTheme { [self _preferencesChanged:nil]; }

- (void)_preferencesChanged:(NSNotification *)note {
    [self _stopCompleting];
    _coloured = [BDSource isSourceFile:_path] && [BDPreferences coloursSyntax];
    if (_rich) return;
    NSRange all = NSMakeRange(0, [_storage length]);
    [_storage beginEditing];
    [_storage addAttributes:[self _attributes] range:all];
    [_storage endEditing];
    [self _colourRange:all];
    for (NSScrollView *view in _views) {
        [[view documentView] setTypingAttributes:[self _attributes]];
        [self _dress:view];
        [(BDTextView *)[view documentView] updateMargin];
    }
    if (![BDPreferences checksSyntax]) [self _setProblems:nil];
    else if (note && _modified) [self _checkSoon];
}

- (void)makeRich {
    if (_rich) return;
    _rich = YES;
    _coloured = NO;
    [self _setProblems:nil];
    [_storage addAttribute:NSForegroundColorAttributeName value:[NSColor blackColor]
                     range:NSMakeRange(0, [_storage length])];
    // The font of the code has no bold and no italic.
    [_storage addAttribute:NSFontAttributeName value:[NSFont userFontOfSize:12]
                     range:NSMakeRange(0, [_storage length])];
    for (NSScrollView *view in _views) {
        [[view documentView] setRichText:YES];
        [[view documentView] setUsesFontPanel:YES];
        [self _dress:view];
        [(BDTextView *)[view documentView] updateMargin];
    }
    _modified = YES;
    [self _stateChanged];
}

#pragma mark The file

- (NSDate *)_dateOnDisk {
    return [[[NSFileManager defaultManager] attributesOfItemAtPath:_path error:NULL] fileModificationDate];
}

- (BOOL)isModified { return _modified; }

- (BOOL)changedOnDisk {
    if (_untitled) return NO;
    NSDate *date = [self _dateOnDisk];
    return date && ![date isEqualToDate:_date];
}

- (NSArray *)symbols {
    if (!_symbols) _symbols = [BDSource isSourceFile:_path] ? [BDSource symbolsOfText:self.text] : @[];
    return _symbols;
}

- (void)_stateChanged {
    [[NSNotificationCenter defaultCenter] postNotificationName:BDEditorStateDidChangeNotification object:self];
}

- (BOOL)writeToPath:(NSString *)path {
    NSDictionary *old = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    NSData *data = _rich ? [_storage RTFFromRange:NSMakeRange(0, [_storage length]) documentAttributes:@{}]
                         : [self.text dataUsingEncoding:_encoding ?: NSUTF8StringEncoding];
    if (!data) {
        // What was written does not fit in the old encoding.
        data = [self.text dataUsingEncoding:NSUTF8StringEncoding];
        _encoding = NSUTF8StringEncoding;
    }
    if (![data writeToFile:path atomically:YES]) return NO;
    // A script stays executable.
    if (old[NSFilePosixPermissions]) {
        [[NSFileManager defaultManager] setAttributes:@{ NSFilePosixPermissions : old[NSFilePosixPermissions] }
                                         ofItemAtPath:path error:NULL];
    }
    return YES;
}

- (BOOL)save {
    if (![self writeToPath:_path]) return NO;
    _date = [self _dateOnDisk];
    _modified = NO;
    _symbols = nil;
    [self _stateChanged];
    // The problems of a header may be others, once it is saved.
    if ([_problems count]) [self _checkSoon];
    return YES;
}

- (BOOL)revert {
    NSUInteger place = [self.textView selectedRange].location;
    [self showMessage:nil atLine:0];
    if (![self _read]) return NO;
    [self.textView setSelectedRange:NSMakeRange(MIN(place, [_storage length]), 0)];
    [self _stateChanged];
    return YES;
}

#pragma mark Colours

- (void)_colourRange:(NSRange)range {
    if (!_coloured || !range.length) return;
    [_storage beginEditing];
    BDTheme *theme = [BDTheme current];
    [_storage addAttribute:NSForegroundColorAttributeName value:theme.text range:range];
    NSUInteger length = [_storage length];
    NSTextStorage *storage = _storage;
    [BDSource scanText:[_storage string] range:range found:^(BDToken token, NSRange r) {
        if (NSMaxRange(r) <= length) {
            [storage addAttribute:NSForegroundColorAttributeName value:[theme colourOf:token] range:r];
        }
    }];
    [_storage endEditing];
}

- (BOOL)textView:(NSTextView *)view shouldChangeTextInRange:(NSRange)range
    replacementString:(NSString *)string {
    if (!string) return YES;
    [self _moveProblems:range by:(NSInteger)[string length] - (NSInteger)range.length];
    [self showMessage:nil atLine:0];
    NSString *text = [view string];
    // A change in or near the marks of a comment may colour all that follows.
    NSRange near = NSMakeRange(range.location ? range.location - 1 : 0, 0);
    near.length = MIN(NSMaxRange(range) + 1, [text length]) - near.location;
    NSString *around = [[text substringWithRange:near] stringByAppendingString:string];
    _editedComment = [around rangeOfString:@"/"].length || [around rangeOfString:@"*"].length;
    if (!_editedComment && range.location < [text length]) {
        id colour = [_storage attribute:NSForegroundColorAttributeName atIndex:range.location effectiveRange:NULL];
        _editedComment = [colour isEqual:[[BDTheme current] colourOf:BDTokenComment]];
    }
    _edited = NSMakeRange(range.location, [string length]);
    // The breakpoints that follow go with their lines.
    NSInteger added = (NSInteger)[[string componentsSeparatedByString:@"\n"] count] -
                      (NSInteger)[[[text substringWithRange:range] componentsSeparatedByString:@"\n"] count];
    if (added && ([[_breakpoints inFile:_path] count] || [_breakpoints.stoppedFile isEqualToString:_path])) {
        NSUInteger line = [[[text substringToIndex:range.location] componentsSeparatedByString:@"\n"] count];
        // At the beginning of a line, that one moves too.
        if (!range.location || [text characterAtIndex:range.location - 1] == '\n') line--;
        [_breakpoints file:_path movedBy:added after:line];
    }
    return YES;
}

- (void)textDidChange:(NSNotification *)note {
    NSString *text = self.text;
    NSUInteger lines = _lineStarts ? [self _countOfLines] : 0;
    [self _textIsNew];
    for (NSScrollView *view in _views) {
        BDTextView *each = [view documentView];
        [each checkMargin];
        [each placeChanged];
        // The numbers that follow are others.
        if ([self _countOfLines] != lines) [each setNeedsDisplayInRect:[each visibleRect]];
    }
    [self _checkSoon];
    if (_editedComment || NSMaxRange(_edited) > [text length]) {
        [self _colourRange:NSMakeRange(0, [text length])];
    } else {
        [self _colourRange:[text lineRangeForRange:_edited]];
    }
    _symbols = nil;
    if (!_modified) {
        _modified = YES;
        [self _stateChanged];
    }
}

- (BOOL)textView:(NSTextView *)view doCommandBySelector:(SEL)command {
    if (_rich) return NO;
    NSString *text = [view string];
    NSRange selection = [view selectedRange];
    NSUInteger start = [text lineRangeForRange:NSMakeRange(selection.location, 0)].location;
    if (sel_isEqual(command, @selector(insertNewline:))) {    // a new line begins as the one before
        if ([self _newLineInBraces:view]) return YES;
        NSUInteger end = start;
        while (end < selection.location && ([text characterAtIndex:end] == ' ' || [text characterAtIndex:end] == '\t')) end++;
        NSString *indent = [text substringWithRange:NSMakeRange(start, end - start)];
        [view insertText:[@"\n" stringByAppendingString:indent]];
        return YES;
    }
    if (sel_isEqual(command, @selector(insertTab:)) && [self _selectNextArgument:view]) return YES;
    if (sel_isEqual(command, @selector(deleteBackward:)) && [self _deletePair:view]) return YES;
    if (sel_isEqual(command, @selector(insertTab:)) && [BDSource isSourceFile:_path] && ![BDPreferences indentsWithTabs]) {
        NSUInteger width = [BDPreferences indentWidth];
        NSUInteger count = width - (selection.location - start) % width;
        [view insertText:[@"" stringByPaddingToLength:count withString:@" " startingAtIndex:0]];
        return YES;
    }
    return NO;
}

#pragma mark Changes

- (void)replaceRange:(NSRange)range withString:(NSString *)string {
    NSTextView *view = self.textView;
    if (![view shouldChangeTextInRange:range replacementString:string]) return;
    [view replaceCharactersInRange:range withString:string];
    if (!_rich) [_storage addAttributes:[self _attributes] range:NSMakeRange(range.location, [string length])];
    [view didChangeText];
}

// The lines of the selection, without the end of the last one.
- (NSRange)_selectedLines {
    NSRange range = [self.text lineRangeForRange:[self.textView selectedRange]];
    if (range.length && [self.text characterAtIndex:NSMaxRange(range) - 1] == '\n') range.length--;
    return range;
}

- (void)shiftSelection:(BOOL)right {
    NSRange range = [self _selectedLines];
    NSString *unit = [BDPreferences indentUnit];
    NSUInteger width = [BDPreferences indentWidth];
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *line in [[self.text substringWithRange:range] componentsSeparatedByString:@"\n"]) {
        if (right) {
            [lines addObject:[line length] ? [unit stringByAppendingString:line] : line];
        } else {
            NSUInteger n = 0;
            while (n < width && n < [line length] && [line characterAtIndex:n] == ' ') n++;
            if (n == 0 && [line hasPrefix:@"\t"]) n = 1;
            [lines addObject:[line substringFromIndex:n]];
        }
    }
    NSString *shifted = [lines componentsJoinedByString:@"\n"];
    [self replaceRange:range withString:shifted];
    [self.textView setSelectedRange:NSMakeRange(range.location, [shifted length])];
}

- (void)indentSelection {
    NSRange selection = [self.textView selectedRange], range = [self _selectedLines];
    NSString *indented = [BDSource indentedLinesOfText:self.text range:range unit:[BDPreferences indentUnit]];
    if ([indented isEqualToString:[self.text substringWithRange:range]]) return;
    [self replaceRange:range withString:indented];
    if (selection.length) {
        [self.textView setSelectedRange:NSMakeRange(range.location, [indented length])];
    } else {
        NSUInteger text = 0;
        while (text < [indented length] && [indented characterAtIndex:text] == ' ') text++;
        [self.textView setSelectedRange:NSMakeRange(range.location + text, 0)];
    }
}

// Each run of blanks of the selection, or that at the insertion point, is a space.
- (void)compressWhitespace {
    NSString *text = self.text;
    NSRange range = [self.textView selectedRange];
    NSCharacterSet *blank = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    if (!range.length) {
        while (range.location > 0 && [blank characterIsMember:[text characterAtIndex:range.location - 1]]) {
            range.location--;
            range.length++;
        }
        while (NSMaxRange(range) < [text length] && [blank characterIsMember:[text characterAtIndex:NSMaxRange(range)]]) range.length++;
    }
    if (!range.length) return;
    NSRegularExpression *run = [NSRegularExpression regularExpressionWithPattern:@"\\s+" options:0 error:NULL];
    NSString *old = [text substringWithRange:range];
    NSString *compressed = [run stringByReplacingMatchesInString:old options:0 range:NSMakeRange(0, [old length])
                                                    withTemplate:@" "];
    if ([compressed isEqualToString:old]) return;
    [self replaceRange:range withString:compressed];
    [self.textView setSelectedRange:NSMakeRange(range.location, [compressed length])];
}

- (BOOL)expandMessage {
    // The brackets around the selection.
    NSString *code = [BDSource codeOfText:self.text withStrings:NO];
    NSRange selection = [self.textView selectedRange];
    NSInteger depth = 0;
    NSUInteger start = NSNotFound, end = NSNotFound;
    if (selection.location < [code length] && [code characterAtIndex:selection.location] == '[') start = selection.location;
    for (NSUInteger i = selection.location; i > 0 && start == NSNotFound; i--) {
        unichar c = [code characterAtIndex:i - 1];
        if (c == ']') depth++;
        if (c == '[' && depth-- == 0) start = i - 1;
    }
    if (start == NSNotFound) return NO;
    depth = 0;
    for (NSUInteger i = start; i < [code length] && end == NSNotFound; i++) {
        unichar c = [code characterAtIndex:i];
        if (c == '[') depth++;
        if (c == ']' && --depth == 0) end = i + 1;
    }
    if (end == NSNotFound) return NO;
    NSRange range = NSMakeRange(start, end - start);
    NSUInteger line = [self.text lineRangeForRange:NSMakeRange(start, 0)].location;
    NSString *expanded = [BDSource expandedMessage:[self.text substringWithRange:range] column:start - line];
    if (!expanded) return NO;
    [self replaceRange:range withString:expanded];
    [self.textView setSelectedRange:NSMakeRange(start, [expanded length])];
    return YES;
}

#pragma mark Places

- (NSString *)selectedWord {
    NSString *text = self.text;
    NSRange range = [self.textView selectedRange];
    if (!range.length) {
        NSMutableCharacterSet *word = [NSMutableCharacterSet alphanumericCharacterSet];
        [word addCharactersInString:@"_"];
        while (range.location > 0 && [word characterIsMember:[text characterAtIndex:range.location - 1]]) {
            range.location--;
            range.length++;
        }
        while (NSMaxRange(range) < [text length] && [word characterIsMember:[text characterAtIndex:NSMaxRange(range)]]) range.length++;
    }
    return [text substringWithRange:range];
}

- (void)_textIsNew {
    _lineStarts = nil;
    _code = nil;
}

- (NSUInteger)_countOfLines {
    if (!_lineStarts) {
        NSString *text = self.text;
        NSUInteger start = 0, length = [text length];
        _lineStarts = [NSMutableData dataWithBytes:&start length:sizeof start];
        unichar part[1024];
        for (NSUInteger from = 0; from < length; from += 1024) {
            NSUInteger count = MIN(1024, length - from);
            [text getCharacters:part range:NSMakeRange(from, count)];
            for (NSUInteger i = 0; i < count; i++) {
                if (part[i] != '\n') continue;
                start = from + i + 1;
                [_lineStarts appendBytes:&start length:sizeof start];
            }
        }
    }
    return [_lineStarts length] / sizeof(NSUInteger);
}

- (NSUInteger)_lineOf:(NSUInteger)place {
    NSUInteger low = 0, high = [self _countOfLines];
    const NSUInteger *starts = [_lineStarts bytes];
    while (high - low > 1) {
        NSUInteger middle = (low + high) / 2;
        if (starts[middle] <= place) low = middle;
        else high = middle;
    }
    return low + 1;
}

- (NSRange)_rangeOfLine:(NSUInteger)line {
    NSUInteger count = [self _countOfLines];
    const NSUInteger *starts = [_lineStarts bytes];
    line = MAX(1, MIN(line, count));
    NSUInteger end = line < count ? starts[line] : [self.text length];
    return NSMakeRange(starts[line - 1], end - starts[line - 1]);
}

- (NSString *)_code {
    if (!_code) _code = [BDSource codeOfText:self.text withStrings:NO];
    return _code;
}

- (void)goToLine:(NSUInteger)line {
    NSRange r = [self _rangeOfLine:line];
    [self selectRange:NSMakeRange(r.location, 0)];
}

- (void)selectRange:(NSRange)range {
    if (NSMaxRange(range) > [_storage length]) return;
    NSTextView *view = self.textView;
    [view setSelectedRange:range];
    [view scrollRangeToVisible:range];
    [[view window] makeFirstResponder:view];
}

#pragma mark Brackets

static unichar BDOther(unichar c) {
    switch (c) {
        case '(': return ')';
        case '[': return ']';
        case '{': return '}';
        case ')': return '(';
        case ']': return '[';
        case '}': return '{';
    }
    return 0;
}
static BOOL BDOpens(unichar c) { return c == '(' || c == '[' || c == '{'; }

// Where the bracket at a place is closed or opened, or NSNotFound.
- (NSUInteger)_otherBracketOf:(NSUInteger)place {
    NSString *code = [self _code];
    NSUInteger length = [code length];
    unichar c = place < length ? [code characterAtIndex:place] : 0, other = BDOther(c);
    if (!other) return NSNotFound;
    NSInteger depth = 0, step = BDOpens(c) ? 1 : -1;
    for (NSInteger i = place; i >= 0 && i < (NSInteger)length; i += step) {
        unichar d = [code characterAtIndex:i];
        if (d == c) depth++;
        else if (d == other && --depth == 0) return i;
    }
    return NSNotFound;
}

// From one bracket to the other, when the insertion point is beside one.
- (NSRange)_bracketsAt:(NSUInteger)place {
    NSString *text = self.text;
    BOOL beside = (place && BDOther([text characterAtIndex:place - 1])) ||
                  (place < [text length] && BDOther([text characterAtIndex:place]));
    if (!beside) return NSMakeRange(NSNotFound, 0);
    for (NSUInteger back = 0; back < 2 && back <= place; back++) {
        // The one before the insertion point is seen first.
        NSUInteger at = back ? place : place - 1, other = place || back ? [self _otherBracketOf:at] : NSNotFound;
        if (other != NSNotFound) return NSMakeRange(MIN(at, other), MAX(at, other) - MIN(at, other) + 1);
    }
    return NSMakeRange(NSNotFound, 0);
}

// Is it in a string or in a comment? One that begins there is not.
- (BOOL)_isText:(NSUInteger)place {
    __block BOOL inside = NO;
    NSString *text = self.text;
    [BDSource scanText:text range:NSMakeRange(0, MIN(place, [text length])) found:^(BDToken token, NSRange r) {
        if (token != BDTokenComment && token != BDTokenString) return;
        BOOL open = token == BDTokenComment && [text characterAtIndex:r.location + 1] == '/';
        if (r.location < place && (place < NSMaxRange(r) || (open && place == NSMaxRange(r)))) inside = YES;
    }];
    return inside;
}

- (NSString *)_blanksAt:(NSUInteger)place {
    NSString *text = self.text;
    NSUInteger start = [text lineRangeForRange:NSMakeRange(place, 0)].location, end = start;
    while (end < [text length] && ([text characterAtIndex:end] == ' ' || [text characterAtIndex:end] == '\t')) end++;
    return [text substringWithRange:NSMakeRange(start, end - start)];
}

- (BOOL)_view:(NSTextView *)view willType:(NSString *)string {
    if (_rich || ![BDSource isSourceFile:_path]) return NO;
    unichar c = [string characterAtIndex:0];
    NSString *text = self.text;
    NSRange selection = [view selectedRange];
    NSUInteger place = selection.location, length = [text length];
    unichar next = NSMaxRange(selection) < length ? [text characterAtIndex:NSMaxRange(selection)] : '\n';
    unichar before = place ? [text characterAtIndex:place - 1] : '\n';

    if (c == '}' && !selection.length && next != '}') {    // it goes under the line that opened it
        NSRange start = NSMakeRange([text lineRangeForRange:selection].location, 0);
        start.length = place - start.location;
        if ([[[text substringWithRange:start] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] length]) return NO;
        NSString *code = [self _code];
        NSInteger depth = 0;
        for (NSUInteger i = start.location; i > 0; i--) {
            unichar d = [code characterAtIndex:i - 1];
            if (d == '}') depth++;
            if (d == '{' && depth-- == 0) {
                [self replaceRange:start withString:[[self _blanksAt:i - 1] stringByAppendingString:@"}"]];
                [view setSelectedRange:NSMakeRange(start.location + [[self _blanksAt:i - 1] length] + 1, 0)];
                return YES;
            }
        }
        return NO;
    }
    if (![BDPreferences closesBrackets]) return NO;
    BOOL quote = c == '"';
    if ((c == ')' || c == ']' || c == '}' || quote) && !selection.length && next == c) {
        // It is there already, unless one is missing.
        if (quote ? before != '\\' && [self _isText:place] : [self _otherBracketOf:place] != NSNotFound) {
            [view setSelectedRange:NSMakeRange(place + 1, 0)];
            return YES;
        }
    }
    if (!BDOpens(c) && !quote) return NO;
    if ([self _isText:place]) return NO;
    NSString *close = quote ? @"\"" : [NSString stringWithFormat:@"%C", BDOther(c)];
    if (selection.length) {
        NSString *inside = [text substringWithRange:selection];
        if ([inside hasPrefix:@"<#"] || [inside rangeOfString:@"\n"].length) return NO;
        [self replaceRange:selection withString:[NSString stringWithFormat:@"%@%@%@", string, inside, close]];
        [view setSelectedRange:NSMakeRange(place + 1, [inside length])];
        return YES;
    }
    if (quote ? BDIsWord(before) || before == '"' : NO) return NO;
    if (next != ' ' && next != '\t' && next != '\n' && next != ')' && next != ']' && next != '}' && next != ',' && next != ';') return NO;
    if (!quote && next == BDOther(c)) {    // was it waiting for this one?
        if ([self _otherBracketOf:place] == NSNotFound) return NO;
    }
    [view insertText:[string stringByAppendingString:close]];
    [view setSelectedRange:NSMakeRange(place + 1, 0)];
    return YES;
}

- (BOOL)_deletePair:(NSTextView *)view {
    NSRange selection = [view selectedRange];
    NSString *text = self.text;
    if (![BDPreferences closesBrackets] || ![BDSource isSourceFile:_path] || selection.length || !selection.location ||
        selection.location >= [text length]) return NO;
    unichar before = [text characterAtIndex:selection.location - 1], next = [text characterAtIndex:selection.location];
    if (!(before == '"' && next == '"') && !(BDOpens(before) && next == BDOther(before))) return NO;
    [self replaceRange:NSMakeRange(selection.location - 1, 2) withString:@""];
    [view setSelectedRange:NSMakeRange(selection.location - 1, 0)];
    return YES;
}

// After a brace the new line has a level more, and the brace that closes goes
// to a line of its own.
- (BOOL)_newLineInBraces:(NSTextView *)view {
    NSRange selection = [view selectedRange];
    if (selection.length || ![BDSource isSourceFile:_path]) return NO;
    NSString *code = [self _code];
    NSUInteger i = selection.location;
    while (i > 0 && ([code characterAtIndex:i - 1] == ' ' || [code characterAtIndex:i - 1] == '\t')) i--;
    if (!i || [code characterAtIndex:i - 1] != '{') return NO;
    NSString *blanks = [self _blanksAt:selection.location];
    NSString *inside = [NSString stringWithFormat:@"\n%@%@", blanks, [BDPreferences indentUnit]];
    BOOL closed = selection.location < [code length] && [code characterAtIndex:selection.location] == '}';
    [view insertText:closed ? [NSString stringWithFormat:@"%@\n%@", inside, blanks] : inside];
    if (closed) [view setSelectedRange:NSMakeRange(selection.location + [inside length], 0)];
    return YES;
}

#pragma mark Lines

- (void)commentSelection {
    NSRange range = [self _selectedLines];
    BOOL had = [self.textView selectedRange].length > 0;
    NSArray<NSString *> *lines = [[self.text substringWithRange:range] componentsSeparatedByString:@"\n"];
    NSCharacterSet *blanks = [NSCharacterSet whitespaceCharacterSet];
    NSUInteger column = NSNotFound;
    BOOL all = YES;
    for (NSString *line in lines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:blanks];
        if (![trimmed length]) continue;
        column = MIN(column, [line rangeOfString:trimmed].location);
        if (![trimmed hasPrefix:@"//"]) all = NO;
    }
    if (column == NSNotFound) return;
    NSMutableArray *changed = [NSMutableArray array];
    for (NSString *line in lines) {
        if (![[line stringByTrimmingCharactersInSet:blanks] length]) {
            [changed addObject:line];
        } else if (all) {
            NSRange mark = [line rangeOfString:@"//"];
            if (NSMaxRange(mark) < [line length] && [line characterAtIndex:NSMaxRange(mark)] == ' ') mark.length++;
            [changed addObject:[line stringByReplacingCharactersInRange:mark withString:@""]];
        } else {
            [changed addObject:[line stringByReplacingCharactersInRange:NSMakeRange(column, 0) withString:@"// "]];
        }
    }
    NSString *text = [changed componentsJoinedByString:@"\n"];
    [self replaceRange:range withString:text];
    if (had) {
        [self.textView setSelectedRange:NSMakeRange(range.location, [text length])];
    } else {    // to the next one, to go on
        NSUInteger next = MIN(range.location + [text length] + 1, [self.text length]);
        [self.textView setSelectedRange:NSMakeRange(next, 0)];
    }
}

- (void)duplicateSelection {
    NSRange selection = [self.textView selectedRange], range = [self _selectedLines];
    NSString *copy = [@"\n" stringByAppendingString:[self.text substringWithRange:range]];
    [self replaceRange:NSMakeRange(NSMaxRange(range), 0) withString:copy];
    [self.textView setSelectedRange:NSMakeRange(selection.location + [copy length], MIN(selection.length, range.length))];
    [self.textView scrollRangeToVisible:[self.textView selectedRange]];
}

- (void)moveSelection:(NSInteger)step {
    NSRange selection = [self.textView selectedRange], range = [self _selectedLines];
    NSString *text = self.text, *lines = [text substringWithRange:range];
    NSRange both;
    NSString *changed;
    NSInteger moved;
    if (step < 0) {
        if (!range.location) return;
        NSUInteger start = [text lineRangeForRange:NSMakeRange(range.location - 1, 0)].location;
        NSString *other = [text substringWithRange:NSMakeRange(start, range.location - 1 - start)];
        both = NSMakeRange(start, NSMaxRange(range) - start);
        changed = [NSString stringWithFormat:@"%@\n%@", lines, other];
        moved = -(NSInteger)[other length] - 1;
    } else {
        if (NSMaxRange(range) >= [text length]) return;
        NSRange next = [text lineRangeForRange:NSMakeRange(NSMaxRange(range) + 1, 0)];
        if (next.length && [text characterAtIndex:NSMaxRange(next) - 1] == '\n') next.length--;
        both = NSMakeRange(range.location, NSMaxRange(next) - range.location);
        changed = [NSString stringWithFormat:@"%@\n%@", [text substringWithRange:next], lines];
        moved = next.length + 1;
    }
    [self replaceRange:both withString:changed];
    [self.textView setSelectedRange:NSMakeRange(selection.location + moved, MIN(selection.length, range.length))];
    [self.textView scrollRangeToVisible:[self.textView selectedRange]];
}

#pragma mark Problems

- (NSArray *)_problems { return _problems ?: @[]; }
- (BOOL)hasProblems { return [_problems count] > 0; }

- (void)_setProblems:(NSArray *)problems {
    if (![problems count] && ![_problems count]) return;
    _problems = problems;
    for (NSScrollView *view in _views) [[view documentView] setNeedsDisplay:YES];
    [self _placeChanged];
}

- (void)_placeChanged {
    [[NSNotificationCenter defaultCenter] postNotificationName:BDEditorPlaceDidChangeNotification object:self];
}

// Until they are looked for again they follow the text; those of what is
// changed are forgotten.
- (void)_moveProblems:(NSRange)range by:(NSInteger)added {
    if (![_problems count]) return;
    NSMutableArray *left = [NSMutableArray array];
    for (BDProblem *problem in _problems) {
        NSRange r = problem.range;
        if (r.location >= NSMaxRange(range)) problem.range = NSMakeRange(r.location + added, r.length);
        else if (NSMaxRange(r) > range.location) continue;
        problem.fixes = @[];
        [left addObject:problem];
    }
    _problems = left;
}

- (void)_checkSoon {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_check) object:nil];
    if (_rich || !_compiler || ![BDPreferences checksSyntax] || ![BDSource isSourceFile:_path]) return;
    [self performSelector:@selector(_check) withObject:nil afterDelay:0.6];
}

- (void)_check {
    if (_list.visible) {    // what is being written is not wrong yet
        [self _checkSoon];
        return;
    }
    if (_checking) {
        _checkAgain = YES;
        return;
    }
    _checking = YES;
    NSString *text = [self.text copy];
    __weak BDEditor *weak = self;
    [_compiler checkText:text ofFile:_path done:^(NSArray<BDProblem *> *problems) { [weak _checked:text problems:problems]; }];
}

- (void)_checked:(NSString *)text problems:(NSArray<BDProblem *> *)problems {
    _checking = NO;
    BOOL again = _checkAgain;
    _checkAgain = NO;
    if (![text isEqualToString:self.text]) {    // it was changed meanwhile
        if (again) [self _check];
        return;
    }
    if (![BDPreferences checksSyntax] || _rich) return;
    for (BDProblem *problem in problems) {    // the word that begins there
        NSRange r = problem.range;
        r.location = MIN(r.location, [text length]);
        while (NSMaxRange(r) < [text length] && BDIsWord([text characterAtIndex:NSMaxRange(r)])) r.length++;
        problem.range = r;
    }
    [self _setProblems:problems];
}

- (BDProblem *)_problemHere {
    NSUInteger line = [self _lineOf:[self.textView selectedRange].location], place = [self.textView selectedRange].location;
    BDProblem *found = nil;
    for (BDProblem *problem in _problems) {
        if ([self _lineOf:problem.range.location] != line) continue;
        if (place >= problem.range.location && place <= NSMaxRange(problem.range)) return problem;
        if (!found || (problem.error && !found.error)) found = problem;
    }
    return found;
}

- (NSString *)problemHere { return [self _problemHere].message; }

- (BOOL)goToProblem:(NSInteger)step {
    NSArray<BDProblem *> *sorted = [_problems sortedArrayUsingComparator:^NSComparisonResult(BDProblem *a, BDProblem *b) {
        return a.range.location < b.range.location ? NSOrderedAscending : a.range.location > b.range.location ? NSOrderedDescending : NSOrderedSame;
    }];
    if (![sorted count]) return NO;
    NSUInteger place = [self.textView selectedRange].location;
    BDProblem *next = step > 0 ? sorted.firstObject : sorted.lastObject;
    for (BDProblem *problem in step > 0 ? sorted : [[sorted reverseObjectEnumerator] allObjects]) {
        if (step > 0 ? problem.range.location <= place : problem.range.location >= place) continue;
        next = problem;
        break;
    }
    [self selectRange:NSMakeRange(next.range.location, 0)];
    return YES;
}

- (BOOL)canFixProblem { return [[self _problemHere].fixes count] > 0; }

- (BOOL)fixProblem {
    NSArray<BDFix *> *fixes = [self _problemHere].fixes;
    if (![fixes count]) return NO;
    // The last ones first, for the others to keep their places.
    fixes = [fixes sortedArrayUsingComparator:^NSComparisonResult(BDFix *a, BDFix *b) {
        return a.range.location > b.range.location ? NSOrderedAscending : a.range.location < b.range.location ? NSOrderedDescending : NSOrderedSame;
    }];
    [_undoManager beginUndoGrouping];
    for (BDFix *fix in fixes) {
        if (NSMaxRange(fix.range) > [self.text length]) continue;
        [self replaceRange:fix.range withString:fix.text];
        [self.textView setSelectedRange:NSMakeRange(fix.range.location + [fix.text length], 0)];
    }
    [_undoManager endUndoGrouping];
    return YES;
}

#pragma mark Completion

- (NSRange)_wordBefore:(NSUInteger)place {
    NSString *text = self.text;
    NSUInteger start = place;
    while (start > 0 && BDIsWord([text characterAtIndex:start - 1])) start--;
    return NSMakeRange(start, place - start);
}

- (void)_stopCompleting {
    _request++;
    _completions = nil;
    [_list close];
}

- (NSSet *)_wordsOfText {
    NSMutableCharacterSet *others = [[NSCharacterSet alphanumericCharacterSet] mutableCopy];
    [others addCharactersInString:@"_"];
    [others invert];
    return [NSSet setWithArray:[self.text componentsSeparatedByCharactersInSet:others]];
}

- (void)completeCode {
    NSTextView *view = self.textView;
    if (_rich || ![view isEditable]) return;
    if (_list.visible) {
        [self _stopCompleting];
        return;
    }
    if (![self _complete:view asked:YES]) NSBeep();
}

- (BOOL)_complete:(NSTextView *)view asked:(BOOL)asked {
    NSRange word = [self _wordBefore:[view selectedRange].location];
    if ([view selectedRange].length || (word.length && isdigit([self.text characterAtIndex:word.location]))) return NO;
    _completed = word.location;
    _completing = view;
    _completions = nil;
    _words = [self _wordsOfText];
    NSUInteger request = ++_request;
    __weak BDEditor *weak = self;
    void (^done)(NSArray *) = ^(NSArray *completions) {
        BDEditor *editor = weak;
        if (!editor || editor->_request != request) return;
        if (!completions && word.length) completions = [editor _plainCompletions:word];
        editor->_completions = completions ?: @[];
        [editor _filter];
        if (asked && ![editor->_list visible]) NSBeep();
        // With only one there is nothing to choose.
        else if (asked && [editor->_list count] == 1) [editor _write:[editor->_list selected]];
    };
    if (_compiler && [BDSource isSourceFile:_path]) [_compiler completeText:self.text ofFile:_path at:_completed done:done];
    else done(nil);
    return YES;
}

// When the compiler does not know the file: the words of the text.
- (NSArray *)_plainCompletions:(NSRange)word {
    NSString *typed = [self.text substringWithRange:word];
    NSMutableArray *completions = [NSMutableArray array];
    for (NSString *each in _words) {
        if ([each length] <= 2 || isdigit([each characterAtIndex:0]) || [each isEqualToString:typed]) continue;
        BDCompletion *completion = [[BDCompletion alloc] init];
        completion.name = completion.text = each;
        completion.type = @"";
        [completions addObject:completion];
    }
    return completions;
}

// Those of what is typed now; none when the insertion point has gone away.
- (void)_filter {
    NSTextView *view = _completing;
    NSRange selection = [view selectedRange];
    if (!view || selection.length || selection.location < _completed ||
        [self _wordBefore:selection.location].location != _completed) {
        [self _stopCompleting];
        return;
    }
    if (!_completions) return;    // they are on their way
    NSString *typed = [self.text substringWithRange:NSMakeRange(_completed, selection.location - _completed)];
    NSArray<BDCompletion *> *found = [BDCompletionList completions:_completions matching:typed wordsUsed:_words];
    if (![found count] || ([found count] == 1 && [found[0].text isEqualToString:typed])) {
        [_list close];
        return;
    }
    if (!_list) {
        _list = [[BDCompletionList alloc] init];
        __weak BDEditor *weak = self;
        _list.picked = ^(BDCompletion *completion) { [weak _write:completion]; };
    }
    // Where the word begins, in the screen.
    NSLayoutManager *layout = [view layoutManager];
    NSPoint origin = [view textContainerOrigin];
    NSRect r;
    if (_completed < [self.text length]) {
        NSUInteger glyph = [layout glyphRangeForCharacterRange:NSMakeRange(_completed, 1) actualCharacterRange:NULL].location;
        r = [layout lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL];
        r.origin.x += [layout locationForGlyphAtIndex:glyph].x;
    } else if (_completed && [self.text characterAtIndex:_completed - 1] != '\n') {
        NSUInteger glyph = [layout glyphRangeForCharacterRange:NSMakeRange(_completed - 1, 1) actualCharacterRange:NULL].location;
        r = [layout boundingRectForGlyphRange:NSMakeRange(glyph, 1) inTextContainer:[view textContainer]];
        r.origin.x = NSMaxX(r);
    } else {
        r = [layout extraLineFragmentRect];
    }
    r = [view convertRect:NSMakeRect(NSMinX(r) + origin.x, NSMinY(r) + origin.y, 1, NSHeight(r)) toView:nil];
    r.origin = [[view window] convertBaseToScreen:r.origin];
    [_list show:found under:r];
}

- (void)_write:(BDCompletion *)completion {
    NSTextView *view = _completing;
    NSRange range = NSMakeRange(_completed, [view selectedRange].location - _completed);
    [self _stopCompleting];
    if (!completion || !view) return;
    [self _viewIsUsed:view];
    NSString *text = self.text, *new = completion.text;
    // The at sign of a directive may be written already; so may the arguments.
    if (range.location && [new hasPrefix:@"@"] && [text characterAtIndex:range.location - 1] == '@') new = [new substringFromIndex:1];
    NSRange parenthesis = [new rangeOfString:@"("];
    if (NSMaxRange(range) < [text length] && [text characterAtIndex:NSMaxRange(range)] == '(' && [new hasSuffix:@")"]) {
        new = [new substringToIndex:parenthesis.location];
    }
    // The arguments of a method have their types in parentheses.
    NSRegularExpression *typed = [NSRegularExpression regularExpressionWithPattern:@"<#\\((.*?)\\)(\\w*)#>" options:0 error:NULL];
    new = [typed stringByReplacingMatchesInString:new options:0 range:NSMakeRange(0, [new length]) withTemplate:@"<#$1$2#>"];
    // What is inside of the braces has a level more.
    NSString *blanks = [self _blanksAt:range.location];
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *line in [new componentsSeparatedByString:@"\n"]) {
        [lines addObject:![lines count] ? line : [line hasPrefix:@"}"] ? [blanks stringByAppendingString:line]
            : [NSString stringWithFormat:@"%@%@%@", blanks, [BDPreferences indentUnit], line]];
    }
    new = [lines componentsJoinedByString:@"\n"];
    [self replaceRange:range withString:new];
    [view setSelectedRange:NSMakeRange(range.location, 0)];
    NSRange argument = [self _argumentIn:NSMakeRange(range.location, [new length])];
    if (!argument.length) argument = NSMakeRange(range.location + [new length], 0);
    [view setSelectedRange:argument];
    [view scrollRangeToVisible:argument];
}

- (NSRange)_argumentIn:(NSRange)range {
    NSRange start = [self.text rangeOfString:@"<#" options:NSLiteralSearch range:range];
    if (!start.length) return NSMakeRange(0, 0);
    NSRange end = [self.text rangeOfString:@"#>" options:NSLiteralSearch
                                     range:NSMakeRange(NSMaxRange(start), NSMaxRange(range) - NSMaxRange(start))];
    return end.length ? NSMakeRange(start.location, NSMaxRange(end) - start.location) : NSMakeRange(0, 0);
}

// The tab goes to the next argument that is not written, if it is near.
- (BOOL)_selectNextArgument:(NSTextView *)view {
    NSRange selection = [view selectedRange];
    NSUInteger from = NSMaxRange(selection), start = [self.text lineRangeForRange:selection].location;
    if (![[[self.text substringWithRange:NSMakeRange(start, from - start)]
            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] length]) return NO;
    NSRange argument = [self _argumentIn:NSMakeRange(from, MIN(1000, [self.text length] - from))];
    if (!argument.length) return NO;
    [view setSelectedRange:argument];
    [view scrollRangeToVisible:argument];
    return YES;
}

// An argument that is not written is selected whole.
- (NSRange)textView:(NSTextView *)view willChangeSelectionFromCharacterRange:(NSRange)old toCharacterRange:(NSRange)new {
    NSString *text = [view string];
    if (new.length || _rich || !new.location || new.location >= [text length]) return new;
    NSRange line = [text lineRangeForRange:new];
    for (NSRange left = line;;) {
        NSRange argument = [self _argumentIn:left];
        if (!argument.length || argument.location >= new.location) return new;
        if (new.location < NSMaxRange(argument)) return argument;
        left = NSMakeRange(NSMaxRange(argument), NSMaxRange(line) - NSMaxRange(argument));
    }
}

- (void)textViewDidChangeSelection:(NSNotification *)note {
    BDTextView *view = [note object];
    if (view == _completing && (_list.visible || _completions)) [self _filter];
    if (![BDSource isSourceFile:_path] || _rich) return;
    [view placeChanged];
    [self _placeChanged];
}

// The keys of the list, while it is shown.
- (BOOL)_view:(NSTextView *)view key:(NSEvent *)event {
    if (!_list.visible || view != _completing || ![[event characters] length]) return NO;
    if ([event modifierFlags] & (NSCommandKeyMask | NSControlKeyMask | NSAlternateKeyMask)) {
        [self _stopCompleting];
        return NO;
    }
    switch ([[event characters] characterAtIndex:0]) {
        case NSUpArrowFunctionKey: [_list move:-1]; return YES;
        case NSDownArrowFunctionKey: [_list move:1]; return YES;
        case NSPageUpFunctionKey: [_list move:-8]; return YES;
        case NSPageDownFunctionKey: [_list move:8]; return YES;
        case 0x1b: [self _stopCompleting]; return YES;
        case '\t': case '\r': case '\n': case 3: [self _write:_list.selected]; return YES;
    }
    return NO;
}

- (void)_view:(NSTextView *)view typed:(NSString *)string {
    if (_rich || ![BDPreferences completesCode] || ![BDSource isSourceFile:_path] || !_compiler) return;
    unichar c = [string characterAtIndex:0];
    NSUInteger place = [view selectedRange].location;
    NSRange word = [self _wordBefore:place];
    if (_completing == view && _completions && word.length && word.location == _completed) return;    // it is filtered
    NSString *text = self.text;
    unichar before = place > 1 ? [text characterAtIndex:place - 2] : 0;
    BOOL begins = NO;
    if (BDIsWord(c)) begins = word.length == 3;
    else if (c == '.') begins = BDIsWord(before) || before == ')' || before == ']';
    else if (c == '>') begins = before == '-';
    else if (c == ' ') begins = (BDIsWord(before) || before == ']') && [self _isReceiver:place - 1];
    if (begins && word.location && c == '.') begins = !isdigit([text characterAtIndex:[self _wordBefore:place - 1].location]);
    if (!begins || [self _isText:place]) {
        if (!BDIsWord(c)) [self _stopCompleting];
        return;
    }
    [self _complete:view asked:NO];
}

// Is what ends there the first thing after a bracket, as in [table ?
- (BOOL)_isReceiver:(NSUInteger)end {
    NSString *code = [self _code];
    NSUInteger start = end;
    if ([code characterAtIndex:end - 1] == ']') {
        start = [self _otherBracketOf:end - 1];
        if (start == NSNotFound) return NO;
    } else {
        while (start > 0 && (BDIsWord([code characterAtIndex:start - 1]) || [code characterAtIndex:start - 1] == '.')) start--;
    }
    return start > 0 && start < end && [code characterAtIndex:start - 1] == '[';
}

- (void)showMessage:(NSString *)message atLine:(NSUInteger)line {
    if (_marked.length && NSMaxRange(_marked) <= [_storage length]) {
        [_storage removeAttribute:NSBackgroundColorAttributeName range:_marked];
    }
    _marked = NSMakeRange(0, 0);
    [_message removeFromSuperview];
    _message = nil;
    if (!message) return;

    [self goToLine:line];
    _marked = [self _rangeOfLine:line];
    if (_marked.length) {
        [_storage addAttribute:NSBackgroundColorAttributeName value:[BDTheme current].marked range:_marked];
    }
    // The label at the top right, over the text.
    NSScrollView *over = [self.textView enclosingScrollView];
    _message = [BDWidgets labelWithText:message frame:NSZeroRect alignment:NSCenterTextAlignment];
    [_message setFont:[NSFont boldSystemFontOfSize:12]];
    [_message setDrawsBackground:YES];
    [_message setBordered:YES];
    [_message setBackgroundColor:[NSColor colorWithCalibratedRed:1 green:1 blue:0.78 alpha:1]];
    NSRect clip = [[over contentView] frame];
    CGFloat width = MIN([message sizeWithAttributes:@{ NSFontAttributeName : [_message font] }].width + 10,
                        NSWidth(clip) - 10);
    CGFloat y = [over isFlipped] ? NSMinY(clip) + 1 : NSMaxY(clip) - 18;
    [_message setFrame:NSMakeRect(NSMaxX(clip) - width - 1, y, width, 17)];
    [_message setAutoresizingMask:NSViewMinXMargin | ([over isFlipped] ? NSViewMaxYMargin : NSViewMinYMargin)];
    [over addSubview:_message];
}

@end
