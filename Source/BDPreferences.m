/*
   Project: Builder
   Module:  BDPreferences

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDPreferences.h"
#import "BDWidgets.h"

NSString *const BDPreferencesDidChangeNotification = @"BDPreferencesDidChangeNotification";

@implementation BDPreferences {
    NSPanel *_panel;
    NSPopUpButton *_pages, *_fonts;
    NSMutableArray<NSView *> *_pageViews;
    NSTextField *_size, *_width;
    NSMatrix *_indent, *_order;
    NSButton *_colours, *_save, *_opening, *_headers;
}

+ (void)initialize {
    if (self != [BDPreferences class]) return;
    NSFont *font = [NSFont userFixedPitchFontOfSize:0];
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{
        @"BDFontName" : [font fontName] ?: @"Courier", @"BDFontSize" : @([font pointSize] ?: 12),
        @"BDIndentWidth" : @4, @"BDIndentWithTabs" : @NO, @"BDColourSyntax" : @YES,
        @"BDSaveBeforeBuilding" : @NO, @"BDSymbolOrder" : @0,
        @"BDIndexOnOpening" : @YES, @"BDIndexHeaders" : @YES }];
}

static NSUserDefaults *BDDefaults(void) { return [NSUserDefaults standardUserDefaults]; }

+ (NSFont *)font {
    CGFloat size = MAX(6, MIN(48, [BDDefaults() floatForKey:@"BDFontSize"]));
    return [NSFont fontWithName:[BDDefaults() stringForKey:@"BDFontName"] size:size]
        ?: [NSFont userFixedPitchFontOfSize:size];
}
+ (NSInteger)indentWidth { return MAX(1, MIN(16, [BDDefaults() integerForKey:@"BDIndentWidth"])); }
+ (BOOL)indentsWithTabs { return [BDDefaults() boolForKey:@"BDIndentWithTabs"]; }
+ (NSString *)indentUnit {
    return [self indentsWithTabs] ? @"\t" : [@"" stringByPaddingToLength:[self indentWidth] withString:@" "
                                                         startingAtIndex:0];
}
+ (BOOL)coloursSyntax { return [BDDefaults() boolForKey:@"BDColourSyntax"]; }
+ (BOOL)savesBeforeBuilding { return [BDDefaults() boolForKey:@"BDSaveBeforeBuilding"]; }
+ (BOOL)indexesOnOpening { return [BDDefaults() boolForKey:@"BDIndexOnOpening"]; }
+ (BOOL)indexesHeaders { return [BDDefaults() boolForKey:@"BDIndexHeaders"]; }
+ (BDSymbolOrder)symbolOrder { return [BDDefaults() integerForKey:@"BDSymbolOrder"]; }

+ (void)showPanel {
    static BDPreferences *shared;
    if (!shared) shared = [[self alloc] init];
    [shared _show];
}

#pragma mark The panel

- (NSBox *)_boxWithTitle:(NSString *)title frame:(NSRect)frame in:(NSView *)view {
    NSBox *box = [[NSBox alloc] initWithFrame:frame];
    [box setTitle:title];
    [box setContentViewMargins:NSMakeSize(0, 0)];
    [view addSubview:box];
    return box;
}

- (NSMatrix *)_radiosWithTitles:(NSArray *)titles frame:(NSRect)frame {
    NSButtonCell *cell = [[NSButtonCell alloc] init];
    [cell setButtonType:NSRadioButton];
    NSMatrix *matrix = [[NSMatrix alloc] initWithFrame:frame mode:NSRadioModeMatrix prototype:cell
                                          numberOfRows:[titles count] numberOfColumns:1];
    [matrix setCellSize:NSMakeSize(NSWidth(frame), 17)];
    [matrix setIntercellSpacing:NSMakeSize(0, 1)];
    for (NSUInteger i = 0; i < [titles count]; i++) [[matrix cellAtRow:i column:0] setTitle:titles[i]];
    [matrix setTarget:self];
    [matrix setAction:@selector(_changed:)];
    return matrix;
}

- (NSButton *)_switchWithTitle:(NSString *)title frame:(NSRect)frame {
    NSButton *button = [[NSButton alloc] initWithFrame:frame];
    [button setButtonType:NSSwitchButton];
    [button setTitle:title];
    [button setTarget:self];
    [button setAction:@selector(_changed:)];
    return button;
}

- (NSTextField *)_fieldWithFrame:(NSRect)frame {
    NSTextField *field = [[NSTextField alloc] initWithFrame:frame];
    [field setDelegate:self];
    [field setTarget:self];
    [field setAction:@selector(_changed:)];
    return field;
}

- (void)_makePanel {
    NSRect r = NSMakeRect(0, 0, 308, 278);
    _panel = [[NSPanel alloc] initWithContentRect:r styleMask:NSTitledWindowMask | NSClosableWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setTitle:@"Preferences"];
    [_panel setReleasedWhenClosed:NO];
    [_panel setHidesOnDeactivate:YES];
    [_panel setFloatingPanel:YES];
    BDFlippedView *content = [[BDFlippedView alloc] initWithFrame:r];
    [_panel setContentView:content];
    _pages = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(74, 8, 160, 20) pullsDown:NO];
    [_pages addItemsWithTitles:@[ @"Editing", @"Building", @"Browser", @"Indexing" ]];
    [_pages setTarget:self];
    [_pages setAction:@selector(_showPage:)];
    [content addSubview:_pages];
    [content addSubview:[BDWidgets lineAt:35 width:308]];

    _pageViews = [NSMutableArray array];
    for (int i = 0; i < 4; i++) {
        BDFlippedView *page = [[BDFlippedView alloc] initWithFrame:NSMakeRect(0, 40, 308, 238)];
        [content addSubview:page];
        [_pageViews addObject:page];
    }

    NSView *in = [[self _boxWithTitle:@"Text" frame:NSMakeRect(34, 8, 240, 92) in:_pageViews[0]] contentView];
    [in addSubview:[BDWidgets labelWithText:@"Font:" frame:NSMakeRect(2, 45, 40, 17) alignment:NSRightTextAlignment]];
    _fonts = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(46, 44, 182, 20) pullsDown:NO];
    NSArray *names = [[[NSFontManager sharedFontManager] availableFontNamesWithTraits:NSFixedPitchFontMask]
        sortedArrayUsingSelector:@selector(compare:)];
    NSString *current = [[BDPreferences font] fontName];
    if (![names containsObject:current]) names = [@[ current ] arrayByAddingObjectsFromArray:names ?: @[]];
    [_fonts addItemsWithTitles:names];
    [_fonts setTarget:self];
    [_fonts setAction:@selector(_changed:)];
    [in addSubview:_fonts];
    [in addSubview:[BDWidgets labelWithText:@"Size:" frame:NSMakeRect(2, 12, 40, 17) alignment:NSRightTextAlignment]];
    _size = [self _fieldWithFrame:NSMakeRect(46, 11, 40, 21)];
    [in addSubview:_size];
    _colours = [self _switchWithTitle:@"Color the syntax" frame:NSMakeRect(98, 12, 130, 18)];
    [in addSubview:_colours];

    in = [[self _boxWithTitle:@"Indentation" frame:NSMakeRect(34, 112, 240, 84) in:_pageViews[0]] contentView];
    [in addSubview:[BDWidgets labelWithText:@"Width:" frame:NSMakeRect(2, 24, 44, 17) alignment:NSRightTextAlignment]];
    _width = [self _fieldWithFrame:NSMakeRect(50, 23, 36, 21)];
    [in addSubview:_width];
    _indent = [self _radiosWithTitles:@[ @"With spaces", @"With tabs" ] frame:NSMakeRect(110, 14, 118, 36)];
    [in addSubview:_indent];

    in = [[self _boxWithTitle:@"Before Building" frame:NSMakeRect(34, 8, 240, 52) in:_pageViews[1]] contentView];
    _save = [self _switchWithTitle:@"Save the files without asking" frame:NSMakeRect(14, 9, 210, 18)];
    [in addSubview:_save];

    in = [[self _boxWithTitle:@"Sort Symbols In Browser By" frame:NSMakeRect(34, 8, 240, 86) in:_pageViews[2]] contentView];
    _order = [self _radiosWithTitles:@[ @"File position", @"Symbol name", @"Symbol type and name" ]
                               frame:NSMakeRect(14, 8, 210, 54)];
    [in addSubview:_order];
    in = [[self _boxWithTitle:@"Indexing" frame:NSMakeRect(34, 8, 240, 72) in:_pageViews[3]] contentView];
    _opening = [self _switchWithTitle:@"Index a project when it opens" frame:NSMakeRect(14, 28, 210, 18)];
    [in addSubview:_opening];
    _headers = [self _switchWithTitle:@"Index the system headers too" frame:NSMakeRect(14, 9, 210, 18)];
    [in addSubview:_headers];
    [_panel center];
    [self _showPage:nil];
}

- (void)_showPage:(id)sender {
    for (NSUInteger i = 0; i < [_pageViews count]; i++) {
        [_pageViews[i] setHidden:(NSInteger)i != [_pages indexOfSelectedItem]];
    }
}

- (void)_show {
    if (!_panel) [self _makePanel];
    NSFont *font = [BDPreferences font];
    [_fonts selectItemWithTitle:[font fontName]];
    [_size setIntegerValue:(NSInteger)[font pointSize]];
    [_width setIntegerValue:[BDPreferences indentWidth]];
    [_indent selectCellAtRow:[BDPreferences indentsWithTabs] ? 1 : 0 column:0];
    [_order selectCellAtRow:[BDPreferences symbolOrder] column:0];
    [_colours setState:[BDPreferences coloursSyntax] ? NSOnState : NSOffState];
    [_save setState:[BDPreferences savesBeforeBuilding] ? NSOnState : NSOffState];
    [_opening setState:[BDPreferences indexesOnOpening] ? NSOnState : NSOffState];
    [_headers setState:[BDPreferences indexesHeaders] ? NSOnState : NSOffState];
    [_panel makeKeyAndOrderFront:nil];
}

- (void)controlTextDidEndEditing:(NSNotification *)note { [self _changed:nil]; }

- (void)_changed:(id)sender {
    NSUserDefaults *defaults = BDDefaults();
    if ([_fonts titleOfSelectedItem]) [defaults setObject:[_fonts titleOfSelectedItem] forKey:@"BDFontName"];
    if ([_size integerValue] > 0) [defaults setInteger:[_size integerValue] forKey:@"BDFontSize"];
    if ([_width integerValue] > 0) [defaults setInteger:[_width integerValue] forKey:@"BDIndentWidth"];
    [defaults setBool:[_indent selectedRow] == 1 forKey:@"BDIndentWithTabs"];
    [defaults setInteger:MAX(0, [_order selectedRow]) forKey:@"BDSymbolOrder"];
    [defaults setBool:[_colours state] == NSOnState forKey:@"BDColourSyntax"];
    [defaults setBool:[_save state] == NSOnState forKey:@"BDSaveBeforeBuilding"];
    [defaults setBool:[_opening state] == NSOnState forKey:@"BDIndexOnOpening"];
    [defaults setBool:[_headers state] == NSOnState forKey:@"BDIndexHeaders"];
    [_size setIntegerValue:(NSInteger)[[BDPreferences font] pointSize]];
    [_width setIntegerValue:[BDPreferences indentWidth]];
    [[NSNotificationCenter defaultCenter] postNotificationName:BDPreferencesDidChangeNotification object:nil];
}

@end
