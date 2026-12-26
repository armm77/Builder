/*
   Project: Builder
   Module:  BDFindPanel

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDFindPanel.h"
#import "BDEditor.h"
#import "BDProject.h"
#import "BDProjectWindow.h"
#import "BDResultsView.h"
#import "BDWidgets.h"
#import <DesktopKit/NXTAlert.h>

static const NSUInteger kMost = 2000;    // matches shown

@implementation BDFindPanel {
    NSTextField *_find, *_replace, *_count;
    NSPopUpButton *_modes, *_previous;
    NSButton *_ignoreCase, *_wholeWords, *_currentFile;
    BDResultsView *_list;
    NSArray<BDResult *> *_matches;
    NSMutableArray<NSString *> *_finds;
}

+ (NSString *)title { return @"Project Find"; }
+ (NSSize)size { return NSMakeSize(471, 266); }
+ (NSPoint)offset { return NSMakePoint(-14, 62); }
+ (BOOL)isResizable { return YES; }

- (NSButton *)_switch:(NSString *)title frame:(NSRect)frame in:(NSView *)content {
    NSButton *button = [[NSButton alloc] initWithFrame:frame];
    [button setButtonType:NSSwitchButton];
    [button setTitle:title];
    [button setAutoresizingMask:NSViewMinXMargin];
    [content addSubview:button];
    return button;
}

- (void)makeContents:(NSView *)content {
    _matches = @[];
    _finds = [NSMutableArray array];
    [self.panel setMinSize:NSMakeSize(440, 200)];
    [content addSubview:[BDWidgets labelWithText:@"Find:" frame:NSMakeRect(4, 10, 54, 17) alignment:NSRightTextAlignment]];
    [content addSubview:[BDWidgets labelWithText:@"Replace:" frame:NSMakeRect(4, 31, 54, 17) alignment:NSRightTextAlignment]];
    _find = [[NSTextField alloc] initWithFrame:NSMakeRect(61, 9, 187, 21)];
    _replace = [[NSTextField alloc] initWithFrame:NSMakeRect(61, 30, 187, 21)];
    [_find setNextKeyView:_replace];
    [_replace setNextKeyView:_find];
    // Return finds; leaving the field does not.
    [[_find cell] setSendsActionOnEndEditing:NO];
    [_find setTarget:self];
    [_find setAction:@selector(find:)];
    for (NSTextField *field in @[ _find, _replace ]) {
        [field setAutoresizingMask:NSViewWidthSizable];
        [content addSubview:field];
    }
    _modes = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(256, 9, 118, 20) pullsDown:NO];
    [_modes addItemsWithTitles:@[ @"Definitions", @"References", @"Text", @"Regular Expr" ]];
    _previous = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(256, 29, 118, 20) pullsDown:YES];
    [_previous addItemWithTitle:@"Previous Finds"];
    [_previous setTarget:self];
    [_previous setAction:@selector(_findAgain:)];
    NSButton *find = [BDWidgets toolButtonWithImage:@"find" title:@"Find" target:self action:@selector(find:)];
    NSButton *replace = [BDWidgets toolButtonWithImage:@"Replace" title:@"Replace" target:self action:@selector(replace:)];
    [find setFrameOrigin:NSMakePoint(382, 9)];
    [replace setFrameOrigin:NSMakePoint(423, 9)];
    for (NSView *view in @[ _modes, _previous, find, replace ]) {
        [view setAutoresizingMask:NSViewMinXMargin];
        [content addSubview:view];
    }
    _count = [BDWidgets labelWithText:@"" frame:NSMakeRect(6, 68, 174, 15) alignment:NSLeftTextAlignment];
    [_count setFont:[NSFont systemFontOfSize:10]];
    [content addSubview:_count];
    _ignoreCase = [self _switch:@"Ignore Case" frame:NSMakeRect(180, 64, 98, 18) in:content];
    _wholeWords = [self _switch:@"Whole Words" frame:NSMakeRect(281, 64, 100, 18) in:content];
    _currentFile = [self _switch:@"Current File" frame:NSMakeRect(382, 64, 88, 18) in:content];
    [_ignoreCase setState:NSOnState];

    NSScrollView *scroll;
    _list = [BDResultsView viewInScrollView:&scroll frame:NSMakeRect(8, 87, 455, 171)
        color:[NSColor colorWithCalibratedRed:0.86 green:0.74 blue:0.55 alpha:1]];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    __weak BDFindPanel *weak = self;
    _list.picked = ^(NSInteger index) { [weak _pick:index]; };
    [content addSubview:scroll];
    [_list reload];
}

- (void)windowDidResize:(NSNotification *)note { [_list reload]; }

- (void)show {
    [super show];
    [self.panel makeFirstResponder:_find];
}

- (BOOL)hasMatches { return [_matches count] > 0; }

#pragma mark Finding

- (NSRegularExpression *)_expressionForText:(NSString *)text mode:(BDFindMode)mode error:(NSError **)error {
    NSString *pattern = text;
    BOOL whole = [_wholeWords state] == NSOnState || mode == BDFindReferences;
    if (mode == BDFindReferences) {
        // Of a method, its first word: - doIt:with:
        NSRange colon = [text rangeOfString:@":"];
        if (colon.length) text = [text substringToIndex:NSMaxRange(colon)];
    }
    if (mode != BDFindRegularExpression) pattern = [NSRegularExpression escapedPatternForString:text];
    if (whole && [text length]) {
        NSCharacterSet *word = [NSCharacterSet alphanumericCharacterSet];
        if (mode == BDFindRegularExpression) pattern = [NSString stringWithFormat:@"\\b(?:%@)\\b", pattern];
        else {
            if ([word characterIsMember:[text characterAtIndex:0]]) pattern = [@"\\b" stringByAppendingString:pattern];
            if ([word characterIsMember:[text characterAtIndex:[text length] - 1]]) pattern = [pattern stringByAppendingString:@"\\b"];
        }
    }
    NSRegularExpressionOptions options = NSRegularExpressionAnchorsMatchLines;
    if ([_ignoreCase state] == NSOnState) options |= NSRegularExpressionCaseInsensitive;
    return [NSRegularExpression regularExpressionWithPattern:pattern options:options error:error];
}

// Where it is in the text: values with ranges.
- (NSArray<NSValue *> *)_placesOf:(NSRegularExpression *)expression in:(NSString *)text file:(NSString *)path
                             mode:(BDFindMode)mode {
    NSMutableArray *places = [NSMutableArray array];
    if (mode == BDFindReferences && [BDSource isSourceFile:path]) text = [BDSource codeOfText:text withStrings:NO];
    for (NSTextCheckingResult *match in [expression matchesInString:text options:0 range:NSMakeRange(0, [text length])]) {
        if ([match range].length) [places addObject:[NSValue valueWithRange:[match range]]];
    }
    return places;
}

static BOOL BDFits(NSRegularExpression *expression, NSString *name, BOOL whole) {
    NSRange r = [expression rangeOfFirstMatchInString:name options:0 range:NSMakeRange(0, [name length])];
    return r.length && (!whole || r.length == [name length]);
}

// The lines with a definition of it.
- (NSArray<NSValue *> *)_definitionsOf:(NSRegularExpression *)expression in:(NSString *)text {
    NSMutableIndexSet *lines = [NSMutableIndexSet indexSet];
    BOOL whole = [_wholeWords state] == NSOnState;
    for (BDSymbol *symbol in [BDSource symbolsOfText:text]) {
        NSString *name = symbol.name;
        if ([name hasPrefix:@"- "] || [name hasPrefix:@"+ "]) name = [name substringFromIndex:2];
        if ([name hasSuffix:@"()"]) name = [name substringToIndex:[name length] - 2];
        if (BDFits(expression, name, whole)) [lines addIndex:symbol.line];
    }
    NSString *code = [BDSource codeOfText:text withStrings:NO];
    NSMutableArray *places = [NSMutableArray array];
    for (NSValue *place in [BDSource declaredNamesInCode:code]) {
        if (BDFits(expression, [code substringWithRange:[place rangeValue]], whole)) [places addObject:place];
    }
    __block NSUInteger line = 1, start = 0;
    [lines enumerateIndexesUsingBlock:^(NSUInteger wanted, BOOL *stop) {
        for (; line < wanted; line++) {
            NSRange end = [text rangeOfString:@"\n" options:NSLiteralSearch range:NSMakeRange(start, [text length] - start)];
            if (!end.length) return;
            start = NSMaxRange(end);
        }
        NSUInteger end = 0;
        [text getLineStart:NULL end:NULL contentsEnd:&end forRange:NSMakeRange(start, 0)];
        [places addObject:[NSValue valueWithRange:NSMakeRange(start, end - start)]];
    }];
    [places sortUsingComparator:^NSComparisonResult(NSValue *a, NSValue *b) {
        NSUInteger x = [a rangeValue].location, y = [b rangeValue].location;
        return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame;
    }];
    return places;
}

- (NSArray<NSString *> *)_paths {
    if ([_currentFile state] == NSOnState) return self.owner.editor ? @[ self.owner.editor.path ] : @[];
    NSMutableArray *paths = [NSMutableArray array];
    for (BDProject *project in self.owner.project.family) {
        for (NSString *category in @[ @"CLASSES", @"H_FILES", @"OTHER_LINKED", @"OTHER_RESOURCES", @"OTHER_SOURCES" ]) {
            for (NSString *file in [project filesInCategory:category]) {
                NSString *path = [project pathOfFile:file];
                if (![paths containsObject:path] && [BDEditor canEditFile:path]) [paths addObject:path];
            }
        }
    }
    return paths;
}

- (void)find:(NSString *)text mode:(BDFindMode)mode {
    [_modes selectItemAtIndex:mode];
    if ([text length]) [_find setStringValue:text];
    [self show];
    if ([text length]) [self find:nil];
}

- (void)find:(id)sender {
    NSString *wanted = [_find stringValue];
    if (![wanted length]) return;
    BDFindMode mode = [_modes indexOfSelectedItem];
    NSError *error = nil;
    NSRegularExpression *expression = [self _expressionForText:wanted mode:mode error:&error];
    if (!expression) {
        NXTRunAlertPanel(@"Find", @"\"%@\" is not a regular expression.", @"OK", nil, nil, wanted);
        return;
    }
    [self _remember:wanted];
    NSMutableArray *matches = [NSMutableArray array];
    NSUInteger files = 0;
    BOOL more = NO;
    for (NSString *path in [self _paths]) {
        NSString *text = [self.owner textOfFileAtPath:path];
        if (!text) continue;
        if (mode == BDFindDefinitions && ![BDSource isSourceFile:path]) continue;
        NSArray *places = mode == BDFindDefinitions ? [self _definitionsOf:expression in:text]
                                                    : [self _placesOf:expression in:text file:path mode:mode];
        if ([places count]) files++;
        NSUInteger line = 1, start = 0;
        for (NSValue *place in places) {
            NSRange r = [place rangeValue];
            NSRange end;
            while ((end = [text rangeOfString:@"\n" options:NSLiteralSearch
                                        range:NSMakeRange(start, r.location - start)]).length) {
                start = NSMaxRange(end);
                line++;
            }
            if ([matches count] == kMost) {
                more = YES;
                break;
            }
            BDResult *match = [[BDResult alloc] init];
            match.kind = BDResultMatch;
            match.file = path;
            match.line = line;
            match.range = r;
            match.text = [text substringWithRange:r];
            NSString *shown = [text substringWithRange:[text lineRangeForRange:NSMakeRange(r.location, 0)]];
            shown = [shown stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            match.message = [shown stringByReplacingOccurrencesOfString:@"\t" withString:@"    "];
            [matches addObject:match];
        }
    }
    _matches = matches;
    _list.results = matches;
    [_list reload];
    _list.selected = -1;
    NSUInteger n = [matches count];
    [_count setStringValue:n == 0 ? @"Not found"
        : [NSString stringWithFormat:@"%@%lu match%@ in %lu file%@", more ? @"First " : @"", (unsigned long)n,
           n == 1 ? @"" : @"es", (unsigned long)files, files == 1 ? @"" : @"s"]];
    if (!n) NSBeep();
}

- (void)_remember:(NSString *)text {
    [_finds removeObject:text];
    [_finds insertObject:text atIndex:0];
    if ([_finds count] > 12) [_finds removeLastObject];
    [_previous removeAllItems];
    [_previous addItemWithTitle:@"Previous Finds"];
    for (NSString *find in _finds) {
        [_previous addItemWithTitle:find];
    }
}

- (void)_findAgain:(id)sender {
    NSInteger index = [_previous indexOfSelectedItem] - 1;
    if (index < 0 || index >= (NSInteger)[_finds count]) return;
    [_find setStringValue:_finds[index]];
    [self find:nil];
}

- (void)_pick:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_matches count]) return;
    _list.selected = index;
    BDResult *match = _matches[index];
    BDEditor *editor = [self.owner showFileAtPath:match.file line:match.line message:nil];
    // It may have moved since it was found.
    NSString *text = editor.text;
    if (NSMaxRange(match.range) <= [text length] &&
        [[text substringWithRange:match.range] isEqualToString:match.text]) {
        [editor selectRange:match.range];
    }
}

- (void)goToMatch:(NSInteger)step {
    NSInteger selected = _list.selected;
    NSInteger next = selected < 0 ? (step > 0 ? 0 : (NSInteger)[_matches count] - 1) : selected + step;
    if (next < 0 || next >= (NSInteger)[_matches count]) NSBeep();
    else [self _pick:next];
}

#pragma mark Replacing

- (void)replace:(id)sender {
    NSString *wanted = [_find stringValue], *with = [_replace stringValue];
    BDFindMode mode = [_modes indexOfSelectedItem];
    if (![wanted length]) return;
    if (mode == BDFindDefinitions) {
        NXTRunAlertPanel(@"Replace", @"To replace, find references, text or a regular expression.", @"OK", nil, nil);
        return;
    }
    [self find:nil];
    NSRegularExpression *expression = [self _expressionForText:wanted mode:mode error:NULL];
    if (![_matches count] || !expression) return;
    NSMutableOrderedSet *paths = [NSMutableOrderedSet orderedSet];
    for (BDResult *match in _matches) [paths addObject:match.file];
    if (NXTRunAlertPanel(@"Replace", @"Replace \"%@\" with \"%@\" in %lu file%@? They are changed here, "
                                      "and not saved.", @"Replace", @"Cancel", nil, wanted, with,
                         (unsigned long)[paths count], [paths count] == 1 ? @"" : @"s") != NSAlertDefaultReturn) return;
    NSString *template = with;
    if (mode != BDFindRegularExpression) {    // there, $1 is the first group
        template = [with stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"];
        template = [template stringByReplacingOccurrencesOfString:@"$" withString:@"\\$"];
    }
    NSUInteger done = 0;
    for (NSString *path in paths) {
        BDEditor *editor = [self.owner loadFileAtPath:path];
        if (!editor) continue;
        NSString *text = [editor.text copy];
        // From the end, so that the places before do not move.
        for (NSValue *place in [[self _placesOf:expression in:text file:path mode:mode] reverseObjectEnumerator]) {
            NSRange r = [place rangeValue];
            NSTextCheckingResult *match = [expression firstMatchInString:text options:NSMatchingWithTransparentBounds range:r];
            NSString *new = match ? [expression replacementStringForResult:match inString:text offset:0 template:template] : with;
            [editor replaceRange:r withString:new];
            done++;
        }
    }
    _matches = _list.results = @[];
    [_list reload];
    [_count setStringValue:[NSString stringWithFormat:@"%lu replaced", (unsigned long)done]];
}

@end
