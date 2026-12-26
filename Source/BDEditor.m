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
#import "BDPreferences.h"
#import "BDWidgets.h"

NSString *const BDEditorStateDidChangeNotification = @"BDEditorStateDidChangeNotification";

static BOOL gShowsInvisibles;
static void (^gFound)(BDEditor *, NSString *);

static const CGFloat kMargin = 22;

@interface BDEditor ()
- (void)_viewIsUsed:(NSTextView *)view;
- (NSRange)_rangeOfLine:(NSUInteger)line;
@end

// ── The view ──────────────────────────────────────────────────────────────────

@interface BDTextView : NSTextView
@property (nonatomic, weak) BDEditor *editor;
@end

@implementation BDTextView

- (BOOL)_hasMargin { return _editor.breakpoints.shown && [BDSource isSourceFile:_editor.path]; }

// The inset is at both sides: half of the margin, all of it at the left.
- (void)invalidateTextContainerOrigin {
    [super invalidateTextContainerOrigin];
    _textContainerOrigin.x += [self textContainerInset].width;
}

- (void)updateMargin {
    CGFloat inset = [self _hasMargin] ? kMargin / 2 : 0;
    if ([self textContainerInset].width != inset) {
        [self setTextContainerInset:NSMakeSize(inset, 0)];
        [self invalidateTextContainerOrigin];
        [[self textContainer] setContainerSize:NSMakeSize(NSWidth([self bounds]) - 2 * inset, 1e7)];
    }
    [[self window] invalidateCursorRectsForView:self];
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
    return NSMakeRect(0, NSMinY(r) + [self textContainerOrigin].y, kMargin, NSHeight(r));
}

- (NSUInteger)_lineAt:(NSPoint)point {
    NSUInteger index = [self _characterAt:NSMakePoint(kMargin + 1, point.y)];
    return [[[[self string] substringToIndex:index] componentsSeparatedByString:@"\n"] count];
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

- (void)_drawMargin:(NSRect)dirty {
    [[NSColor lightGrayColor] set];
    NSRectFill(NSMakeRect(0, NSMinY(dirty), kMargin - 2, NSHeight(dirty)));
    [[NSColor darkGrayColor] set];
    NSRectFill(NSMakeRect(kMargin - 2, NSMinY(dirty), 1, NSHeight(dirty)));
    BDBreakpoints *breakpoints = _editor.breakpoints;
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

// A click puts a breakpoint, or turns it off and on; dragging it out removes it.
- (void)_mouseDownInMargin:(NSEvent *)event {
    BDBreakpoints *breakpoints = _editor.breakpoints;
    NSUInteger line = [self _lineAt:[self convertPoint:[event locationInWindow] fromView:nil]];
    BDBreakpoint *breakpoint = [breakpoints inFile:_editor.path line:line];
    BOOL out = NO;
    while ([event type] != NSLeftMouseUp) {
        event = [[self window] nextEventMatchingMask:NSLeftMouseDraggedMask | NSLeftMouseUpMask];
        CGFloat x = [self convertPoint:[event locationInWindow] fromView:nil].x;
        out = x < -8 || x > kMargin + 8;
    }
    if (!breakpoint && !out) [breakpoints addInFile:_editor.path line:line];
    else if (breakpoint && out) [breakpoints remove:breakpoint];
    else if (breakpoint) [breakpoints setEnabled:!breakpoint.enabled of:breakpoint];
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    if (gFound) return YES;
    return event && [self _hasMargin] && [self convertPoint:[event locationInWindow] fromView:nil].x < kMargin;
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
    if (gFound) {
        void (^found)(BDEditor *, NSString *) = gFound;
        [BDEditor askForWord:nil];
        [[self window] makeFirstResponder:self];
        [self setSelectedRange:NSMakeRange([self _characterAt:point], 0)];
        found(_editor, _editor.selectedWord);
    } else if ([self _hasMargin] && point.x < kMargin) {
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
        NSRect margin = NSIntersectionRect([self visibleRect], NSMakeRect(0, 0, kMargin, NSHeight([self bounds])));
        [self addCursorRect:margin cursor:[NSCursor arrowCursor]];
    }
}

- (BOOL)becomeFirstResponder {
    [_editor _viewIsUsed:self];
    return [super becomeFirstResponder];
}

- (void)drawRect:(NSRect)dirty {
    [super drawRect:dirty];
    if ([self _hasMargin] && NSMinX(dirty) < kMargin) [self _drawMargin:dirty];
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
              NSForegroundColorAttributeName : [NSColor blackColor] };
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
    [view setBackgroundColor:[NSColor whiteColor]];
    [view setDelegate:self];
    [scroll setDocumentView:view];
    [view setSelectedRange:NSMakeRange(0, 0)];
    [[scroll contentView] setPostsFrameChangedNotifications:YES];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_resized:)
        name:NSViewFrameDidChangeNotification object:[scroll contentView]];
    [_views addObject:scroll];
    [view updateMargin];
    return scroll;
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

- (void)_viewIsUsed:(NSTextView *)view { _used = view; }

- (NSTextView *)textView { return _used ?: [_view documentView]; }

- (NSUndoManager *)undoManagerForTextView:(NSTextView *)view { return _undoManager; }

- (NSString *)text { return [_storage string]; }

// The text fills the view though it is short, to take the clicks.
- (void)_resized:(NSNotification *)note {
    for (NSScrollView *scroll in _views) {
        if ([scroll contentView] != [note object]) continue;
        [(NSTextView *)[scroll documentView] setMinSize:NSMakeSize(0, [scroll contentSize].height)];
        [[scroll documentView] sizeToFit];
    }
}

- (void)_preferencesChanged:(NSNotification *)note {
    _coloured = [BDSource isSourceFile:_path] && [BDPreferences coloursSyntax];
    if (_rich) return;
    NSRange all = NSMakeRange(0, [_storage length]);
    [_storage beginEditing];
    [_storage addAttributes:[self _attributes] range:all];
    [_storage endEditing];
    [self _colourRange:all];
    for (NSScrollView *view in _views) [[view documentView] setTypingAttributes:[self _attributes]];
}

- (void)makeRich {
    if (_rich) return;
    _rich = YES;
    _coloured = NO;
    [_storage addAttribute:NSForegroundColorAttributeName value:[NSColor blackColor]
                     range:NSMakeRange(0, [_storage length])];
    // The font of the code has no bold and no italic.
    [_storage addAttribute:NSFontAttributeName value:[NSFont userFontOfSize:12]
                     range:NSMakeRange(0, [_storage length])];
    for (NSScrollView *view in _views) {
        [[view documentView] setRichText:YES];
        [[view documentView] setUsesFontPanel:YES];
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

static NSColor *BDColour(BDToken token) {
    static NSArray *colours;
    if (!colours) {
        colours = @[ [NSColor colorWithCalibratedRed:0.33 green:0 blue:0.50 alpha:1],
                     [NSColor colorWithCalibratedRed:0 green:0 blue:0.60 alpha:1],
                     [NSColor colorWithCalibratedRed:0.55 green:0.10 blue:0.05 alpha:1],
                     [NSColor colorWithCalibratedRed:0.05 green:0.35 blue:0.15 alpha:1],
                     [NSColor colorWithCalibratedRed:0.33 green:0 blue:0.50 alpha:1] ];
    }
    return colours[token];
}

- (void)_colourRange:(NSRange)range {
    if (!_coloured || !range.length) return;
    [_storage beginEditing];
    [_storage addAttribute:NSForegroundColorAttributeName value:[NSColor blackColor] range:range];
    NSUInteger length = [_storage length];
    NSTextStorage *storage = _storage;
    [BDSource scanText:[_storage string] range:range found:^(BDToken token, NSRange r) {
        if (NSMaxRange(r) <= length) {
            [storage addAttribute:NSForegroundColorAttributeName value:BDColour(token) range:r];
        }
    }];
    [_storage endEditing];
}

- (BOOL)textView:(NSTextView *)view shouldChangeTextInRange:(NSRange)range
    replacementString:(NSString *)string {
    if (!string) return YES;
    [self showMessage:nil atLine:0];
    NSString *text = [view string];
    // A change in or near the marks of a comment may colour all that follows.
    NSRange near = NSMakeRange(range.location ? range.location - 1 : 0, 0);
    near.length = MIN(NSMaxRange(range) + 1, [text length]) - near.location;
    NSString *around = [[text substringWithRange:near] stringByAppendingString:string];
    _editedComment = [around rangeOfString:@"/"].length || [around rangeOfString:@"*"].length;
    if (!_editedComment && range.location < [text length]) {
        id colour = [_storage attribute:NSForegroundColorAttributeName atIndex:range.location effectiveRange:NULL];
        _editedComment = [colour isEqual:BDColour(BDTokenComment)];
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
        NSUInteger end = start;
        while (end < selection.location && ([text characterAtIndex:end] == ' ' || [text characterAtIndex:end] == '\t')) end++;
        NSString *indent = [text substringWithRange:NSMakeRange(start, end - start)];
        [view insertText:[@"\n" stringByAppendingString:indent]];
        return YES;
    }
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

- (NSRange)_rangeOfLine:(NSUInteger)line {
    NSString *text = self.text;
    NSUInteger start = 0;
    for (NSUInteger i = 1; i < line; i++) {
        NSRange r = [text rangeOfString:@"\n" options:NSLiteralSearch
                                  range:NSMakeRange(start, [text length] - start)];
        if (!r.length) break;
        start = NSMaxRange(r);
    }
    return [text lineRangeForRange:NSMakeRange(start, 0)];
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
        [_storage addAttribute:NSBackgroundColorAttributeName value:[NSColor lightGrayColor] range:_marked];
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
