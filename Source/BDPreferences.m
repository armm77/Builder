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
#import "BDTheme.h"
#import "BDWidgets.h"

NSString *const BDPreferencesDidChangeNotification = @"BDPreferencesDidChangeNotification";

static NSString *const kOtherFont = @"Other...";

@implementation BDPreferences {
    NSPanel *_panel;
    NSPopUpButton *_pages, *_fonts, *_theme;
    NSMutableArray<NSView *> *_pageViews;
    NSTextField *_size, *_width, *_minutes;
    NSMatrix *_indent, *_order;
    NSButton *_colours, *_save, *_autosave, *_opening, *_headers;
    NSArray<NSButton *> *_code;    // in the order of BDCodeKeys
}

+ (void)initialize {
    if (self != [BDPreferences class]) return;
    NSFont *font = [NSFont userFixedPitchFontOfSize:0];
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{
        @"BDFontName" : [font fontName] ?: @"Courier", @"BDFontSize" : @([font pointSize] ?: 12),
        @"BDIndentWidth" : @4, @"BDIndentWithTabs" : @NO, @"BDColourSyntax" : @YES,
        @"BDTheme" : @"Light", @"BDLineNumbers" : @YES, @"BDCurrentLine" : @YES, @"BDUsesOfWord" : @YES,
        @"BDCompletesCode" : @YES, @"BDChecksSyntax" : @YES, @"BDClosesBrackets" : @YES,
        @"BDSaveBeforeBuilding" : @NO, @"BDAutosave" : @NO, @"BDAutosaveMinutes" : @5, @"BDSymbolOrder" : @0,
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
+ (NSString *)themeName { return [BDDefaults() stringForKey:@"BDTheme"]; }
+ (BOOL)showsLineNumbers { return [BDDefaults() boolForKey:@"BDLineNumbers"]; }
+ (BOOL)showsCurrentLine { return [BDDefaults() boolForKey:@"BDCurrentLine"]; }
+ (BOOL)showsUsesOfWord { return [BDDefaults() boolForKey:@"BDUsesOfWord"]; }
+ (BOOL)completesCode { return [BDDefaults() boolForKey:@"BDCompletesCode"]; }
+ (BOOL)checksSyntax { return [BDDefaults() boolForKey:@"BDChecksSyntax"]; }
+ (BOOL)closesBrackets { return [BDDefaults() boolForKey:@"BDClosesBrackets"]; }
+ (BOOL)savesBeforeBuilding { return [BDDefaults() boolForKey:@"BDSaveBeforeBuilding"]; }
static NSInteger BDMinutes(void) { return MAX(1, MIN(60, [BDDefaults() integerForKey:@"BDAutosaveMinutes"])); }
+ (NSInteger)autosaveMinutes { return [BDDefaults() boolForKey:@"BDAutosave"] ? BDMinutes() : 0; }
+ (BOOL)indexesOnOpening { return [BDDefaults() boolForKey:@"BDIndexOnOpening"]; }
+ (BOOL)indexesHeaders { return [BDDefaults() boolForKey:@"BDIndexHeaders"]; }
+ (BDSymbolOrder)symbolOrder { return [BDDefaults() integerForKey:@"BDSymbolOrder"]; }

static NSArray *BDCodeKeys(void) {
    return @[ @"BDCompletesCode", @"BDChecksSyntax", @"BDClosesBrackets",
              @"BDLineNumbers", @"BDCurrentLine", @"BDUsesOfWord" ];
}

static BDPreferences *shared;

+ (void)takeFontFrom:(NSFontManager *)manager { [shared _takeFontFrom:manager]; }

+ (void)showPanel {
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
    [_pages addItemsWithTitles:@[ @"Editing", @"Code", @"Building", @"Browser", @"Indexing", @"Saving" ]];
    [_pages setTarget:self];
    [_pages setAction:@selector(_showPage:)];
    [content addSubview:_pages];
    [content addSubview:[BDWidgets lineAt:35 width:308]];

    _pageViews = [NSMutableArray array];
    for (int i = 0; i < 6; i++) {
        BDFlippedView *page = [[BDFlippedView alloc] initWithFrame:NSMakeRect(0, 40, 308, 238)];
        [content addSubview:page];
        [_pageViews addObject:page];
    }

    NSView *in = [[self _boxWithTitle:@"Text" frame:NSMakeRect(34, 8, 240, 122) in:_pageViews[0]] contentView];
    [in addSubview:[BDWidgets labelWithText:@"Font:" frame:NSMakeRect(2, 75, 44, 17) alignment:NSRightTextAlignment]];
    _fonts = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(50, 74, 178, 20) pullsDown:NO];
    NSArray *names = [[[NSFontManager sharedFontManager] availableFontNamesWithTraits:NSFixedPitchFontMask]
        sortedArrayUsingSelector:@selector(compare:)];
    // Without those of the X server for the pointer, that have no letters.
    names = [names filteredArrayUsingPredicate:
        [NSPredicate predicateWithFormat:@"NOT (SELF ENDSWITH '.pcf') AND SELF != 'Cursor'"]];
    NSString *current = [[BDPreferences font] fontName];
    if (![names containsObject:current]) names = [@[ current ] arrayByAddingObjectsFromArray:names ?: @[]];
    // Those of a fixed width are at hand; the others, in the Font panel.
    [_fonts addItemsWithTitles:[names arrayByAddingObject:kOtherFont]];
    [_fonts setTarget:self];
    [_fonts setAction:@selector(_fontPicked:)];
    [in addSubview:_fonts];
    [in addSubview:[BDWidgets labelWithText:@"Size:" frame:NSMakeRect(2, 44, 44, 17) alignment:NSRightTextAlignment]];
    _size = [self _fieldWithFrame:NSMakeRect(50, 43, 36, 21)];
    [in addSubview:_size];
    _colours = [self _switchWithTitle:@"Color the syntax" frame:NSMakeRect(98, 44, 130, 18)];
    [in addSubview:_colours];
    [in addSubview:[BDWidgets labelWithText:@"Theme:" frame:NSMakeRect(2, 12, 44, 17) alignment:NSRightTextAlignment]];
    _theme = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(50, 11, 178, 20) pullsDown:NO];
    [_theme addItemsWithTitles:[BDTheme names]];
    [_theme setTarget:self];
    [_theme setAction:@selector(_changed:)];
    [in addSubview:_theme];

    in = [[self _boxWithTitle:@"Indentation" frame:NSMakeRect(34, 142, 240, 84) in:_pageViews[0]] contentView];
    [in addSubview:[BDWidgets labelWithText:@"Width:" frame:NSMakeRect(2, 24, 44, 17) alignment:NSRightTextAlignment]];
    _width = [self _fieldWithFrame:NSMakeRect(50, 23, 36, 21)];
    [in addSubview:_width];
    _indent = [self _radiosWithTitles:@[ @"With spaces", @"With tabs" ] frame:NSMakeRect(110, 14, 118, 36)];
    [in addSubview:_indent];

    NSMutableArray *code = [NSMutableArray array];
    in = [[self _boxWithTitle:@"While Typing" frame:NSMakeRect(34, 8, 240, 92) in:_pageViews[1]] contentView];
    for (NSString *title in @[ @"Complete the code", @"Check the syntax", @"Close brackets and quotes" ]) {
        [code addObject:[self _switchWithTitle:title frame:NSMakeRect(14, 48 - 19 * (CGFloat)[code count], 210, 18)]];
        [in addSubview:[code lastObject]];
    }
    in = [[self _boxWithTitle:@"Show" frame:NSMakeRect(34, 112, 240, 92) in:_pageViews[1]] contentView];
    for (NSString *title in @[ @"Line numbers", @"The current line", @"Matching brackets and words" ]) {
        [code addObject:[self _switchWithTitle:title frame:NSMakeRect(14, 48 - 19 * (CGFloat)([code count] - 3), 210, 18)]];
        [in addSubview:[code lastObject]];
    }
    _code = code;

    in = [[self _boxWithTitle:@"Before Building" frame:NSMakeRect(34, 8, 240, 52) in:_pageViews[2]] contentView];
    _save = [self _switchWithTitle:@"Save the files without asking" frame:NSMakeRect(14, 9, 210, 18)];
    [in addSubview:_save];

    in = [[self _boxWithTitle:@"Sort Symbols In Browser By" frame:NSMakeRect(34, 8, 240, 86) in:_pageViews[3]] contentView];
    _order = [self _radiosWithTitles:@[ @"File position", @"Symbol name", @"Symbol type and name" ]
                               frame:NSMakeRect(14, 8, 210, 54)];
    [in addSubview:_order];
    in = [[self _boxWithTitle:@"Indexing" frame:NSMakeRect(34, 8, 240, 72) in:_pageViews[4]] contentView];
    _opening = [self _switchWithTitle:@"Index a project when it opens" frame:NSMakeRect(14, 28, 210, 18)];
    [in addSubview:_opening];
    _headers = [self _switchWithTitle:@"Index the system headers too" frame:NSMakeRect(14, 9, 210, 18)];
    [in addSubview:_headers];
    in = [[self _boxWithTitle:@"While Editing" frame:NSMakeRect(34, 8, 240, 56) in:_pageViews[5]] contentView];
    _autosave = [self _switchWithTitle:@"Save the files every" frame:NSMakeRect(8, 11, 130, 18)];
    [in addSubview:_autosave];
    _minutes = [self _fieldWithFrame:NSMakeRect(140, 10, 32, 21)];
    [in addSubview:_minutes];
    [in addSubview:[BDWidgets labelWithText:@"minutes" frame:NSMakeRect(176, 11, 56, 17) alignment:NSLeftTextAlignment]];
    [_panel center];
    [self _showPage:nil];
}

#pragma mark The font

- (void)_selectFont {
    NSString *name = [[BDPreferences font] fontName];
    if ([_fonts indexOfItemWithTitle:name] < 0) [_fonts insertItemWithTitle:name atIndex:0];
    [_fonts selectItemWithTitle:name];
}

- (void)_fontPicked:(id)sender {
    if (![[_fonts titleOfSelectedItem] isEqualToString:kOtherFont]) {
        [self _changed:sender];
        return;
    }
    [self _selectFont];
    // What is chosen there comes here, until another window is used: the panel
    // is also that of the files of rich text.
    NSFontManager *manager = [NSFontManager sharedFontManager];
    [manager setSelectedFont:[BDPreferences font] isMultiple:NO];
    [manager setAction:@selector(takeCodeFont:)];
    [manager orderFrontFontPanel:self];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc removeObserver:self];
    [nc addObserver:self selector:@selector(_windowUsed:) name:NSWindowDidBecomeKeyNotification object:nil];
    [nc addObserver:self selector:@selector(_leaveFonts) name:NSWindowWillCloseNotification
             object:[manager fontPanel:YES]];
}

- (void)_windowUsed:(NSNotification *)note {
    if ([note object] != _panel && [note object] != [[NSFontManager sharedFontManager] fontPanel:YES]) [self _leaveFonts];
}

- (void)_leaveFonts {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [[NSFontManager sharedFontManager] setAction:@selector(changeFont:)];
}

- (void)_takeFontFrom:(NSFontManager *)manager {
    NSFont *font = [manager convertFont:[BDPreferences font]];
    if (!font) return;
    [BDDefaults() setObject:[font fontName] forKey:@"BDFontName"];
    [BDDefaults() setInteger:(NSInteger)[font pointSize] forKey:@"BDFontSize"];
    [self _selectFont];
    [_size setIntegerValue:(NSInteger)[font pointSize]];
    [self _changed:nil];
}

- (void)_showPage:(id)sender {
    for (NSUInteger i = 0; i < [_pageViews count]; i++) {
        [_pageViews[i] setHidden:(NSInteger)i != [_pages indexOfSelectedItem]];
    }
}

- (void)_show {
    if (!_panel) [self _makePanel];
    NSFont *font = [BDPreferences font];
    [self _selectFont];
    [_size setIntegerValue:(NSInteger)[font pointSize]];
    [_width setIntegerValue:[BDPreferences indentWidth]];
    [_indent selectCellAtRow:[BDPreferences indentsWithTabs] ? 1 : 0 column:0];
    [_order selectCellAtRow:[BDPreferences symbolOrder] column:0];
    [_colours setState:[BDPreferences coloursSyntax] ? NSOnState : NSOffState];
    [_save setState:[BDPreferences savesBeforeBuilding] ? NSOnState : NSOffState];
    [_autosave setState:[BDPreferences autosaveMinutes] ? NSOnState : NSOffState];
    [_minutes setIntegerValue:BDMinutes()];
    [_opening setState:[BDPreferences indexesOnOpening] ? NSOnState : NSOffState];
    [_headers setState:[BDPreferences indexesHeaders] ? NSOnState : NSOffState];
    [_theme selectItemWithTitle:[BDTheme current].name];
    for (NSUInteger i = 0; i < [_code count]; i++) {
        [_code[i] setState:[BDDefaults() boolForKey:BDCodeKeys()[i]] ? NSOnState : NSOffState];
    }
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
    if ([_theme titleOfSelectedItem]) [defaults setObject:[_theme titleOfSelectedItem] forKey:@"BDTheme"];
    for (NSUInteger i = 0; i < [_code count]; i++) [defaults setBool:[_code[i] state] == NSOnState forKey:BDCodeKeys()[i]];
    [defaults setBool:[_save state] == NSOnState forKey:@"BDSaveBeforeBuilding"];
    [defaults setBool:[_autosave state] == NSOnState forKey:@"BDAutosave"];
    if ([_minutes integerValue] > 0) [defaults setInteger:[_minutes integerValue] forKey:@"BDAutosaveMinutes"];
    [defaults setBool:[_opening state] == NSOnState forKey:@"BDIndexOnOpening"];
    [defaults setBool:[_headers state] == NSOnState forKey:@"BDIndexHeaders"];
    [_size setIntegerValue:(NSInteger)[[BDPreferences font] pointSize]];
    [_width setIntegerValue:[BDPreferences indentWidth]];
    [_minutes setIntegerValue:BDMinutes()];
    [defaults synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:BDPreferencesDidChangeNotification object:nil];
}

@end
