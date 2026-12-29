/*
   Project: Builder
   Module:  BDProjectWindow

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDProjectWindow.h"
#import <objc/runtime.h>
#import "BDProject.h"
#import "BDResultsView.h"
#import "BDBreakpoints.h"
#import "BDBuildPanel.h"
#import "BDCompiler.h"
#import "BDEditor.h"
#import "BDFindPanel.h"
#import "BDIndex.h"
#import "BDIndexerPanel.h"
#import "BDInspector.h"
#import "BDLaunchPanel.h"
#import "BDLoadedFilesPanel.h"
#import "BDPanels.h"
#import "BDPreferences.h"
#import "BDTheme.h"
#import "BDWidgets.h"
#import <DesktopKit/NXTAlert.h>
#import <DesktopKit/NXTOpenPanel.h>

NSString *const BDProjectWindowsDidChangeNotification = @"BDProjectWindowsDidChangeNotification";

// A file in a window of its own.
@interface BDTornWindow : NSObject
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) BDEditor *editor;
@property (nonatomic, strong) NSScrollView *view;
@end
@implementation BDTornWindow
@end

// What a column of the browser has: the categories of a project, the files of
// one of them, or the symbols of a file.
@interface BDLevel : NSObject
@property (nonatomic, strong) BDProject *project;
@property (nonatomic, copy) NSString *category, *file;
@end
@implementation BDLevel
@end

static NSMutableArray<BDProjectWindow *> *gWindows;    // the last used first

static NSString *const kOutsiders = @"";    // the category of files not in the project
static NSString *const kSubprojects = @"SUBPROJECTS";

@implementation BDProjectWindow {
    NSBrowser *_browser;
    NSSplitView *_split;
    NSView *_editorArea;
    NSImageView *_icon;
    NSTextField *_name, *_note;
    BDBuildPanel *_buildPanel;
    BDFindPanel *_findPanel;
    BDLoadedFilesPanel *_loadedPanel;
    BDInspector *_inspector;
    BDLaunchPanel *_launchPanel;
    BDIndexerPanel *_indexerPanel;
    BDEditor *_shown;                        // the one in this window
    NSMutableArray<BDTornWindow *> *_torn;
    NSMutableArray<BDEditor *> *_viewed;     // the last one viewed first
    BOOL _sortByName, _cycling, _isSplit;
    NSMutableArray<NSView *> *_tools;
    NSMutableDictionary<NSString *, BDEditor *> *_editors;    // by path
    NSMutableDictionary<NSString *, NSArray *> *_symbols;     // of files not open
    NSMutableArray<NSString *> *_outsiders;
    BOOL _checking;
    BDCompiler *_compiler;
    BOOL _saysProblem;
    NSTimer *_autosave;
    BOOL _placed;    // the window is where it was, and what changes is kept
}

#pragma mark Windows

+ (NSArray *)all { return [gWindows copy] ?: @[]; }

+ (BDProjectWindow *)current { return [gWindows firstObject]; }

+ (void)openProject:(BDProject *)project {
    for (BDProjectWindow *window in gWindows) {
        if ([window.project.folder isEqualToString:project.folder]) {
            [window.window makeKeyAndOrderFront:nil];
            return;
        }
    }
    if (!gWindows) gWindows = [NSMutableArray array];
    BDProjectWindow *window = [[self alloc] initWithProject:project];
    [gWindows insertObject:window atIndex:0];
    [window.window makeKeyAndOrderFront:nil];
    [[NSNotificationCenter defaultCenter] postNotificationName:BDProjectWindowsDidChangeNotification object:nil];
}

- (instancetype)initWithProject:(BDProject *)project {
    if ((self = [super init])) {
        _project = project;
        _breakpoints = [[BDBreakpoints alloc] initWithFolder:project.folder];
        _index = [[BDIndex alloc] init];
        _compiler = [[BDCompiler alloc] initWithProject:project];
        __weak BDProjectWindow *weak = self;
        _compiler.texts = ^NSDictionary * { return [weak _modifiedTexts]; };
        _editors = [NSMutableDictionary dictionary];
        _symbols = [NSMutableDictionary dictionary];
        _outsiders = [NSMutableArray array];
        _torn = [NSMutableArray array];
        _viewed = [NSMutableArray array];
        _tools = [NSMutableArray array];
        [self _makeWindow];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(_editorChanged:) name:BDEditorStateDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(_placeChanged:) name:BDEditorPlaceDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(_projectChanged:) name:BDProjectDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(_projectChanged:) name:BDPreferencesDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(_setAutosave) name:BDPreferencesDidChangeNotification object:nil];
        [self _setAutosave];
        [nc addObserver:self selector:@selector(_activated:) name:NSApplicationDidBecomeActiveNotification object:nil];
        if ([BDPreferences indexesOnOpening]) [self performSelector:@selector(indexProject:) withObject:nil afterDelay:0.5];
    }
    return self;
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)_makeWindow {
    NSRect r = NSMakeRect(0, 0, 520, 525);
    NSRect screen = [[NSScreen mainScreen] visibleFrame];
    _window = [[NSWindow alloc] initWithContentRect:r
        styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask | NSResizableWindowMask
          backing:NSBackingStoreBuffered defer:NO];
    [_window setReleasedWhenClosed:NO];
    [_window setDelegate:self];
    [_window setMinSize:NSMakeSize(420, 340)];
    NSString *folder = [[[_project folder] stringByDeletingLastPathComponent] stringByAbbreviatingWithTildeInPath];
    [_window setTitle:[NSString stringWithFormat:@"%@ — %@", [_project name], folder]];
    [_window setMiniwindowTitle:[_project name]];
    CGFloat step = 20 * ([gWindows count] % 6);
    [_window setFrameTopLeftPoint:NSMakePoint(NSMinX(screen) + 225 + step, NSMaxY(screen) - 66 - step)];

    BDFlippedView *content = [[BDFlippedView alloc] initWithFrame:r];
    [_window setContentView:content];

    CGFloat x = 8;
    for (NSArray *tool in @[ @[ @"build", @"Project Build", @"showBuildPanel:" ],
                             @[ @"find", @"Project Find", @"showFindPanel:" ],
                             @[ @"loadedFiles", @"Loaded Files", @"showLoadedFiles:" ],
                             @[ @"inspector", @"Inspector", @"showInspector:" ], 
                             @[ @"launcher", @"Launcher", @"showLauncher:" ],
                             @[ @"helpQMark", @"What Is", @"askWhatIs:" ] ]) {
        NSButton *button = [BDWidgets toolButtonWithImage:tool[0] title:tool[1] target:self
                                                   action:NSSelectorFromString(tool[2])];
        if ([tool[0] isEqualToString:@"helpQMark"]) x += 11;
        [button setFrameOrigin:NSMakePoint(x, 8)];
        [content addSubview:button];
        [_tools addObject:button];
        x += 41;
    }
    _icon = [[NSImageView alloc] initWithFrame:NSMakeRect(464, 6, 48, 48)];
    [_icon setImageFrameStyle:NSImageFrameNone];
    [_icon setAutoresizingMask:NSViewMinXMargin];
    [content addSubview:_icon];
    _name = [BDWidgets labelWithText:@"" frame:NSMakeRect(270, 35, 190, 17) alignment:NSRightTextAlignment];
    [_name setAutoresizingMask:NSViewWidthSizable];
    [content addSubview:_name];
    _note = [BDWidgets labelWithText:@"" frame:NSMakeRect(5, 49, 455, 14) alignment:NSLeftTextAlignment];
    [_note setFont:[NSFont systemFontOfSize:10]];
    [_note setAutoresizingMask:NSViewWidthSizable];
    [_note setTextColor:[NSColor darkGrayColor]];
    [content addSubview:_note];
    [_tools addObjectsFromArray:@[ _icon, _name, _note ]];

    _split = [[NSSplitView alloc] initWithFrame:NSMakeRect(8, 65, 504, 452)];
    [_split setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [_split setVertical:NO];
    [_split setDelegate:self];
    _browser = [[NSBrowser alloc] initWithFrame:NSMakeRect(0, 0, 504, 156)];
    [_browser setCellClass:[BDBrowserCell class]];
    [_browser setTitled:NO];
    [_browser setHasHorizontalScroller:YES];
    [_browser setAllowsMultipleSelection:YES];
    [_browser setAllowsEmptySelection:YES];
    [_browser setMinColumnWidth:100];
    [_browser setMaxVisibleColumns:4];
    [_browser setDelegate:self];
    [_browser setTarget:self];
    [_browser setAction:@selector(_browserClicked:)];
    [_browser setDoubleAction:@selector(_browserDoubleClicked:)];
    _editorArea = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 504, 288)];
    [_split addSubview:_browser];
    [_split addSubview:_editorArea];
    [_split adjustSubviews];
    [content addSubview:_split];
    [self _showView:[self _emptyView]];
    [self _loadCategories];
    [self _showSelection];
    [self _restorePlace];
}

// The frame of the window and the height of the browser, of each project; one
// that was not opened before has those of the last one.
- (void)_restorePlace {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSDictionary *own = [defaults dictionaryForKey:@"BDWindowPlaces"][_project.folder];
    NSDictionary *place = own ?: [defaults dictionaryForKey:@"BDLastWindowPlace"];
    NSRect r = NSRectFromString(place[@"frame"] ?: @"");
    NSRect screen = [[NSScreen mainScreen] visibleFrame];
    if (NSWidth(r) >= 100 && NSHeight(r) >= 100) {
        NSSize min = [_window minSize];
        r.size.width = MAX(min.width, MIN(NSWidth(r), NSWidth(screen)));
        CGFloat top = NSMaxY(r), height = MAX(min.height, MIN(NSHeight(r), NSHeight(screen)));
        r = NSMakeRect(NSMinX(r), top - height, NSWidth(r), height);
        if (!own) {    // not over the others
            CGFloat step = 20 * ([gWindows count] % 6);
            r = NSOffsetRect(r, step, -step);
        }
        // The screen may be a smaller one now.
        r.origin.x = MAX(NSMinX(screen), MIN(NSMinX(r), NSMaxX(screen) - NSWidth(r)));
        r.origin.y = MAX(NSMinY(screen), MIN(NSMinY(r), NSMaxY(screen) - height));
        [_window setFrame:r display:NO];
    }
    CGFloat browser = [place[@"browser"] doubleValue];
    if (browser >= 70) {
        [_browser setFrameSize:NSMakeSize(NSWidth([_browser frame]), browser)];
        [self splitView:_split resizeSubviewsWithOldSize:[_split bounds].size];
    }
    _placed = YES;
}

- (void)_placeSoon {
    if (!_placed) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_savePlace) object:nil];
    [self performSelector:@selector(_savePlace) withObject:nil afterDelay:0.3];
}

- (void)_savePlace {
    if (!_placed || [_window isMiniaturized]) return;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *places = [([defaults dictionaryForKey:@"BDWindowPlaces"] ?: @{}) mutableCopy];
    NSString *browser = [_browser superview] ? [NSString stringWithFormat:@"%g", NSHeight([_browser frame])]
                                             : places[_project.folder][@"browser"] ?: @"";
    NSDictionary *place = @{ @"frame" : NSStringFromRect([_window frame]), @"browser" : browser };
    if ([place isEqual:places[_project.folder]]) return;
    places[_project.folder] = place;
    [defaults setObject:places forKey:@"BDWindowPlaces"];
    [defaults setObject:place forKey:@"BDLastWindowPlace"];
    [defaults synchronize];
}

- (void)windowDidMove:(NSNotification *)note { if ([note object] == _window) [self _placeSoon]; }
- (void)windowDidResize:(NSNotification *)note { if ([note object] == _window) [self _placeSoon]; }
- (void)splitViewDidResizeSubviews:(NSNotification *)note { if ([note object] == _split) [self _placeSoon]; }

// One category at a time, and any number of its files.
- (void)_loadCategories {
    [_browser loadColumnZero];
    [self _setModes];
}

- (NSView *)_emptyView {
    NSScrollView *empty = [[NSScrollView alloc] initWithFrame:[_editorArea bounds]];
    [empty setHasVerticalScroller:YES];
    [empty setBorderType:NSBezelBorder];
    [empty setBackgroundColor:[BDTheme current].background];
    [empty setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    return empty;
}

- (void)_showView:(NSView *)view {
    if ([view superview] == _editorArea) return;
    for (NSView *old in [[_editorArea subviews] copy]) [old removeFromSuperview];
    [view setFrame:[_editorArea bounds]];
    [_editorArea addSubview:view];
    [_editorArea setNeedsDisplay:YES];
}

- (CGFloat)splitView:(NSSplitView *)view constrainMinCoordinate:(CGFloat)min ofSubviewAt:(NSInteger)index { return 70; }
- (CGFloat)splitView:(NSSplitView *)view constrainMaxCoordinate:(CGFloat)max ofSubviewAt:(NSInteger)index { return max - 60; }

// The browser keeps its height when the window is resized.
- (void)splitView:(NSSplitView *)view resizeSubviewsWithOldSize:(NSSize)old {
    NSSize size = [view bounds].size;
    if (![_browser superview]) {    // maximized
        [_editorArea setFrame:[view bounds]];
        return;
    }
    CGFloat divider = [view dividerThickness];
    CGFloat top = MIN(NSHeight([_browser frame]), MAX(size.height - divider - 60, 60));
    [_browser setFrame:NSMakeRect(0, 0, size.width, top)];
    [_editorArea setFrame:NSMakeRect(0, top + divider, size.width, MAX(size.height - top - divider, 0))];
}

// The editor in the window: one view of it, or two.
- (void)_showEditor:(BDEditor *)editor {
    if (!_isSplit) {
        [self _showView:editor.view];
        return;
    }
    NSSplitView *split = [[NSSplitView alloc] initWithFrame:[_editorArea bounds]];
    [split setVertical:NO];
    [split setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [editor.view removeFromSuperview];
    NSSize half = NSMakeSize(NSWidth([split bounds]), floor((NSHeight([split bounds]) - [split dividerThickness]) / 2));
    for (NSView *view in @[ editor.view, editor.secondView ]) {
        [view setFrameSize:half];
        [split addSubview:view];
    }
    [split adjustSubviews];
    [self _showView:split];
}

- (BDEditor *)editor {
    for (BDTornWindow *torn in _torn) {
        if ([torn.window isKeyWindow]) return torn.editor;
    }
    return _shown;
}

- (BDTornWindow *)_tornOf:(id)window {
    for (BDTornWindow *torn in _torn) {
        if (torn.window == window) return torn;
    }
    return nil;
}

- (void)_closeTorn:(BDTornWindow *)torn {
    [torn.window setDelegate:nil];
    [torn.view removeFromSuperview];
    [torn.editor closeView:torn.view];
    [_torn removeObject:torn];
}

- (void)windowDidBecomeKey:(NSNotification *)note {
    [gWindows removeObjectIdenticalTo:self];
    [gWindows insertObject:self atIndex:0];
}

- (BOOL)windowShouldClose:(id)sender {
    // A file in its own window is still open in the project.
    return [self _tornOf:sender] ? YES : [self saveModifiedFilesFor:@"close"];
}

- (void)windowWillClose:(NSNotification *)note {
    BDTornWindow *torn = [self _tornOf:[note object]];
    if (torn) {
        [self _closeTorn:torn];
        return;
    }
    [_autosave invalidate];    // it retains the window
    _autosave = nil;
    [self _savePlace];
    for (BDTornWindow *each in [_torn copy]) {
        [self _closeTorn:each];
        [each.window orderOut:nil];
    }
    [_buildPanel close];
    [_findPanel close];
    [_loadedPanel close];
    [_inspector close];
    [_launchPanel close];
    [_indexerPanel close];
    [BDEditor askForWord:nil];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_browser setDelegate:nil];
    [self performSelector:@selector(_forget) withObject:nil afterDelay:0];
}

- (void)_forget {
    [gWindows removeObjectIdenticalTo:self];
    [[NSNotificationCenter defaultCenter] postNotificationName:BDProjectWindowsDidChangeNotification object:nil];
}

#pragma mark The browser

- (NSArray *)_categoriesOf:(BDProject *)project {
    NSArray *all = project.categories;
    return project == _project && [_outsiders count] ? [all arrayByAddingObject:kOutsiders] : all;
}

- (NSArray *)_filesOf:(NSString *)category in:(BDProject *)project {
    return [category isEqualToString:kOutsiders] ? _outsiders : [project filesInCategory:category];
}

- (NSInteger)_onlyRowIn:(NSInteger)column {
    NSMatrix *matrix = [_browser matrixInColumn:column];
    return [[matrix selectedCells] count] == 1 ? [matrix selectedRow] : -1;
}

// Follows the selection of the columns before it; nil when there is none.
- (BDLevel *)_levelOf:(NSInteger)column {
    BDLevel *level = [[BDLevel alloc] init];
    level.project = _project;
    for (NSInteger i = 0; i < column; i++) {
        NSInteger row = i <= [_browser lastColumn] ? [self _onlyRowIn:i] : -1;
        if (row < 0 || level.file) return nil;
        if (!level.category) {
            NSArray *categories = [self _categoriesOf:level.project];
            if (row >= (NSInteger)[categories count]) return nil;
            level.category = categories[row];
            continue;
        }
        NSArray *files = [self _filesOf:level.category in:level.project];
        if (row >= (NSInteger)[files count]) return nil;
        if ([level.category isEqualToString:kSubprojects]) {
            level.project = [level.project subprojectNamed:files[row]];
            level.category = nil;
            if (!level.project) return nil;
        } else {
            level.file = files[row];
        }
    }
    return level;
}

// The deepest one that the selection reaches.
- (BDLevel *)_selectedLevel {
    for (NSInteger column = [_browser lastColumn] + 1; column > 0; column--) {
        BDLevel *level = [self _levelOf:column];
        if (level) return level;
    }
    return [self _levelOf:0];
}

// The one with files, or -1.
- (NSInteger)_columnOfFiles {
    for (NSInteger column = [_browser lastColumn]; column > 0; column--) {
        BDLevel *level = [self _levelOf:column];
        if (level.category && !level.file) return column;
        if (level && !level.category) return -1;    // the categories of a subproject
    }
    return -1;
}

- (BDProject *)selectedProject { return [self _selectedLevel].project ?: _project; }
- (NSString *)_selectedCategory { return [self _selectedLevel].category; }

- (NSArray<NSString *> *)selectedFiles { return [self _selectedFiles]; }

- (NSArray<NSString *> *)_selectedFiles {
    NSInteger column = [self _columnOfFiles];
    if (column < 0) return @[];
    BDLevel *level = [self _levelOf:column];
    if ([level.category isEqualToString:kSubprojects]) return @[];
    NSArray *files = [self _filesOf:level.category in:level.project];
    NSMutableArray *selected = [NSMutableArray array];
    NSMatrix *matrix = [_browser matrixInColumn:column];
    for (NSCell *cell in [matrix selectedCells]) {
        NSInteger row, at;
        if ([matrix getRow:&row column:&at ofCell:cell] && row < (NSInteger)[files count]) [selected addObject:files[row]];
    }
    return selected;
}

// One category at a time, and one subproject; and any number of files.
- (void)_setModes {
    for (NSInteger column = 0; column <= [_browser lastColumn]; column++) {
        BDLevel *level = [self _levelOf:column];
        if (!level) return;
        BOOL one = !level.category || [level.category isEqualToString:kSubprojects];
        NSMatrixMode mode = one ? NSRadioModeMatrix : NSListModeMatrix;
        if ([[_browser matrixInColumn:column] mode] != mode) [[_browser matrixInColumn:column] setMode:mode];
    }
}

- (NSArray<BDSymbol *> *)_symbolsOf:(NSString *)file {
    NSString *path = [self.selectedProject pathOfFile:file];
    if (!_editors[path] && !_symbols[path]) _symbols[path] = [BDEditor symbolsOfFile:path];
    NSArray *symbols = _editors[path] ? _editors[path].symbols : _symbols[path];
    BDSymbolOrder order = [BDPreferences symbolOrder];
    if (order == BDSymbolsByPosition) return symbols;
    // Classes, methods of the class and of the instances, and functions.
    NSInteger (^kind)(NSString *) = ^NSInteger(NSString *name) {
        return [name hasPrefix:@"+ "] ? 1 : [name hasPrefix:@"- "] ? 2 : [name hasSuffix:@"()"] ? 3 : 0;
    };
    return [symbols sortedArrayUsingComparator:^NSComparisonResult(BDSymbol *a, BDSymbol *b) {
        NSInteger x = kind(a.name), y = kind(b.name);
        if (order == BDSymbolsByTypeAndName && x != y) return x < y ? NSOrderedAscending : NSOrderedDescending;
        NSString *first = x == 1 || x == 2 ? [a.name substringFromIndex:2] : a.name;
        NSString *second = y == 1 || y == 2 ? [b.name substringFromIndex:2] : b.name;
        return [first caseInsensitiveCompare:second];
    }];
}

- (NSInteger)browser:(NSBrowser *)browser numberOfRowsInColumn:(NSInteger)column {
    BDLevel *level = [self _levelOf:column];
    if (!level) return 0;
    if (level.file) return [[self _symbolsOf:level.file] count];
    return [(level.category ? [self _filesOf:level.category in:level.project] : [self _categoriesOf:level.project]) count];
}

- (void)browser:(NSBrowser *)browser willDisplayCell:(id)cell atRow:(NSInteger)row column:(NSInteger)column {
    BDBrowserCell *entry = cell;
    BDLevel *level = [self _levelOf:column];
    [entry setFont:[NSFont systemFontOfSize:12]];
    if (level && !level.category) {
        NSArray *categories = [self _categoriesOf:level.project];
        if (row >= (NSInteger)[categories count]) return;
        [entry setStringValue:[categories[row] isEqualToString:kOutsiders] ? @"Non Project Files"
                                                                          : [BDProject titleOfCategory:categories[row]]];
        [entry setLeaf:NO];
        entry.mark = BDMarkBranch;
    } else if (level && !level.file) {
        NSArray *files = [self _filesOf:level.category in:level.project];
        if (row >= (NSInteger)[files count]) return;
        NSString *file = files[row];
        BOOL subproject = [level.category isEqualToString:kSubprojects];
        BDEditor *editor = subproject ? nil : _editors[[level.project pathOfFile:file]];
        BOOL more = subproject || [BDSource isSourceFile:file];
        [entry setStringValue:[file lastPathComponent]];
        [entry setLeaf:!more];
        entry.mark = editor.modified ? BDMarkModified : editor ? BDMarkLoaded : more ? BDMarkBranch : BDMarkNone;
    } else {
        NSArray *symbols = level.file ? [self _symbolsOf:level.file] : @[];
        [entry setStringValue:row < (NSInteger)[symbols count] ? [symbols[row] name] : @""];
        [entry setLeaf:YES];
        entry.mark = BDMarkNone;
    }
    [entry setLoaded:YES];
}

- (void)_browserClicked:(id)sender {
    [self _setModes];
    [self _checkDisk];
    NSArray *files = [self _selectedFiles];
    NSInteger column = [_browser selectedColumn], ofFiles = [self _columnOfFiles];
    if (ofFiles > 0 && column == ofFiles && [files count] == 1) {
        [self _openFile:files[0]];
    } else if (ofFiles > 0 && column == ofFiles + 1 && [files count] == 1) {
        NSInteger row = [_browser selectedRowInColumn:column];
        NSArray *symbols = [self _symbolsOf:files[0]];
        BDEditor *editor = [self _openFile:files[0]];
        if (editor && row >= 0 && row < (NSInteger)[symbols count]) {
            [editor showMessage:nil atLine:0];
            [editor goToLine:[symbols[row] line]];
        }
    }
    [self _showSelection];
}

// What is not text is opened by its application: an interface, by Designer.
- (void)_browserDoubleClicked:(id)sender {
    NSArray *files = [self _selectedFiles];
    if ([files count] != 1 || [_browser selectedColumn] != [self _columnOfFiles]) return;
    NSString *path = [self.selectedProject pathOfFile:files[0]];
    if ([BDEditor canEditFile:path]) return;
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    path = [self.selectedProject convertedInterfaceOfFile:files[0]] ?: path;
    BOOL designer = [@[ @"gorm", @"nib" ] containsObject:[path pathExtension]] && [workspace fullPathForApplication:@"Designer"];
    if (!(designer ? [workspace openFile:path withApplication:@"Designer"] : [workspace openFile:path])) NSBeep();
}

- (void)_markFiles {
    NSInteger column = [self _columnOfFiles];
    if (column < 0) return;
    NSMatrix *matrix = [_browser matrixInColumn:column];
    for (NSInteger row = 0; row < [matrix numberOfRows]; row++) {
        [self browser:_browser willDisplayCell:[matrix cellAtRow:row column:0] atRow:row column:column];
    }
    [matrix setNeedsDisplay:YES];
}

- (void)_showSelection {
    BDProject *project = self.selectedProject;
    NSString *category = [self _selectedCategory];
    NSArray *files = [self _selectedFiles];
    if ([files count] == 1) {
        NSString *path = [project pathOfFile:files[0]];
        [_name setStringValue:[files[0] lastPathComponent]];
        [_icon setImage:[BDWidgets iconOfFile:path]];
    } else if ([files count] > 1) {
        [_name setStringValue:[NSString stringWithFormat:@"%lu Files", (unsigned long)[files count]]];
        [_icon setImage:[BDWidgets artworkNamed:@"files"]];
    } else if (category && ![category isEqualToString:kOutsiders]) {
        [_name setStringValue:[BDProject titleOfCategory:category]];
        [_icon setImage:[BDWidgets artworkNamed:[BDProject suitcaseOfCategory:category]]];
    } else {
        [_name setStringValue:[project name]];
        [_icon setImage:[BDWidgets artworkNamed:project == _project ? @"projectSuitcase" : @"subprojectSuitcase"]];
    }
    [_window setDocumentEdited:[[self _modifiedEditors] count] > 0];
    for (BDTornWindow *torn in _torn) [torn.window setDocumentEdited:torn.editor.modified];
    [_loadedPanel reload];
    [_inspector reload];
}

- (void)_selectRow:(NSUInteger)row inColumn:(NSInteger)column {
    if ([self _onlyRowIn:column] == (NSInteger)row && [_browser lastColumn] > column) return;
    [[_browser matrixInColumn:column] deselectAllCells];
    [_browser selectRow:row inColumn:column];
    [self _setModes];
}

// Its categories; returns their column, or -1.
- (NSInteger)_selectProject:(BDProject *)project {
    if (project == _project) return 0;
    BDProject *parent = project.parent;
    NSString *name = [parent nameOfSubproject:project];
    NSInteger column = name ? [self _selectProject:parent] : -1;
    if (column < 0) return -1;
    [self _selectRow:[[self _categoriesOf:parent] indexOfObject:kSubprojects] inColumn:column];
    [self _selectRow:[[parent filesInCategory:kSubprojects] indexOfObject:name] inColumn:column + 1];
    return column + 2;
}

- (void)_selectFile:(NSString *)file category:(NSString *)category in:(BDProject *)project {
    NSUInteger first = category ? [[self _categoriesOf:project] indexOfObject:category] : NSNotFound;
    NSUInteger second = file && category ? [[self _filesOf:category in:project] indexOfObject:file] : NSNotFound;
    if (file && (first == NSNotFound || second == NSNotFound)) return;
    NSInteger column = [self _selectProject:project];
    if (column >= 0 && first != NSNotFound) {
        [self _selectRow:first inColumn:column];
        if (second != NSNotFound) {
            [[_browser matrixInColumn:column + 1] deselectAllCells];
            [_browser selectRow:second inColumn:column + 1];
        }
    }
    [self _showSelection];
}

// Its project, or nil when it is of none; and the name it has there.
- (BDProject *)_projectOfPath:(NSString *)path file:(NSString **)file {
    for (BDProject *project in _project.family) {
        for (NSString *category in [BDProject categories]) {
            if ([category isEqualToString:kSubprojects]) continue;
            for (NSString *name in [project filesInCategory:category]) {
                if (![[project pathOfFile:name] isEqualToString:path]) continue;
                *file = name;
                return project;
            }
        }
    }
    return nil;
}

#pragma mark Files

- (void)_say:(NSString *)text {
    _saysProblem = NO;
    [_note setStringValue:text];
}
- (void)say:(NSString *)text { [self _say:text]; }

// The problem of the line of the insertion point is said under the tool bar.
- (void)_placeChanged:(NSNotification *)note {
    if ([note object] != self.editor) return;
    NSString *problem = [self.editor problemHere];
    if (problem) {
        [self _say:problem];
        _saysProblem = YES;
    } else if (_saysProblem) {
        [self _say:@""];
    }
}

- (NSDictionary *)_modifiedTexts {
    NSMutableDictionary *texts = [NSMutableDictionary dictionary];
    for (BDEditor *editor in [self _modifiedEditors]) if (!editor.rich) texts[editor.path] = [editor.text copy];
    return texts;
}

- (BDEditor *)loadFileAtPath:(NSString *)path {
    BDEditor *editor = _editors[path];
    if (!editor && [BDEditor canEditFile:path]) {
        editor = [[BDEditor alloc] initWithPath:path];
        if (editor) {
            editor.breakpoints = _breakpoints;
    editor.compiler = _compiler;
            editor.compiler = _compiler;
            _editors[path] = editor;
            [_viewed addObject:editor];
            [_symbols removeObjectForKey:path];
        }
    }
    return editor;
}

- (NSString *)textOfFileAtPath:(NSString *)path { return _editors[path].text ?: [BDSource textOfFile:path]; }

- (NSArray *)loadedEditors {
    if (!_sortByName) return [_viewed copy];
    return [_viewed sortedArrayUsingComparator:^NSComparisonResult(BDEditor *a, BDEditor *b) {
        return [[a.path lastPathComponent] caseInsensitiveCompare:[b.path lastPathComponent]];
    }];
}

- (void)_viewed:(BDEditor *)editor {
    if (_cycling || !editor) return;
    [_viewed removeObject:editor];
    [_viewed insertObject:editor atIndex:0];
}

- (BDEditor *)_openFile:(NSString *)file {
    BDProject *project = self.selectedProject;
    NSString *path = [project pathOfFile:file];
    BDEditor *editor = [self loadFileAtPath:path];
    if (editor != _shown || !editor) {
        _shown = editor;
        if (editor) [self _showEditor:editor];
    }
    [self _viewed:editor];
    if (editor) {
        NSTextView *text = editor.textView;
        [_window makeFirstResponder:[text window] == _window ? text : [editor.view documentView]];
        [self _say:@""];
    } else {
        NSImage *image = [[NSImage imageFileTypes] containsObject:[path pathExtension]]
            ? [[NSImage alloc] initWithContentsOfFile:path] : nil;
        NSView *view = [self _emptyView];
        if (image) {
            NSImageView *picture = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
            [picture setImage:image];
            [picture setImageFrameStyle:NSImageFrameGrayBezel];
            [picture setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
            view = picture;
        }
        [self _showView:view];
        BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:path];
        [self _say:exists || ![path hasPrefix:project.folder] || [project categoryOfFile:file] == nil ? @""
            : [@[ @"FRAMEWORKS", @"OTHER_LIBS" ] containsObject:[project categoryOfFile:file]] ? @""
            : [NSString stringWithFormat:@"%@ is missing.", file]];
    }
    [self _markFiles];
    return editor;
}

- (BDEditor *)showFileAtPath:(NSString *)path line:(NSUInteger)line message:(NSString *)message {
    NSString *file = nil;
    BDProject *project = [self _projectOfPath:path file:&file];
    NSString *category = file ? [project categoryOfFile:file] : nil;
    if (!file) {
        project = _project;
        if (!_editors[path] && ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
            [self _say:[NSString stringWithFormat:@"%@ is missing.", path]];
            NSBeep();
            return nil;
        }
        file = path;
        category = kOutsiders;
        if (![_outsiders containsObject:path]) {
            [_outsiders addObject:path];
            [self _reloadBrowser];
        }
    }
    [self _selectFile:file category:category in:project];
    BDEditor *editor = [self _openFile:file];
    [_window makeKeyAndOrderFront:nil];
    if (message) [editor showMessage:message atLine:line];
    else if (line) {
        [editor showMessage:nil atLine:0];
        [editor goToLine:line];
    }
    return editor;
}

- (void)_reloadBrowser {
    NSArray *files = [self _selectedFiles];
    BDLevel *level = [self _selectedLevel];
    [self _loadCategories];
    if (![_project.family containsObject:level.project]) return;
    NSString *file = [files count] && [[self _filesOf:level.category in:level.project] containsObject:files[0]] ? files[0] : nil;
    [self _selectFile:file category:level.category in:level.project];
}

- (void)_projectChanged:(NSNotification *)note {
    if ([[note object] isKindOfClass:[BDProject class]] && [[note object] root] != _project) return;
    NSScrollView *empty = [[_editorArea subviews] lastObject];
    if (!_shown && [empty isKindOfClass:[NSScrollView class]]) [empty setBackgroundColor:[BDTheme current].background];
    [_symbols removeAllObjects];
    [self _reloadBrowser];
    [self _showSelection];
}

- (void)_editorChanged:(NSNotification *)note {
    if (![[_editors allValues] containsObject:[note object]]) return;
    BDEditor *editor = [note object];
    if (editor == _shown && !editor.modified && [self _columnOfFiles] > 0 &&
        [_browser lastColumn] > [self _columnOfFiles]) [_browser reloadColumn:[self _columnOfFiles] + 1];
    [self _markFiles];
    [self _showSelection];
}

- (NSArray<BDEditor *> *)_modifiedEditors {
    NSMutableArray *modified = [NSMutableArray array];
    for (NSString *path in [[_editors allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        if (_editors[path].modified) [modified addObject:_editors[path]];
    }
    return modified;
}

- (void)_activated:(NSNotification *)note {
    [self performSelector:@selector(_checkDisk) withObject:nil afterDelay:0];
}

// Files that something else has written are read again.
- (void)_checkDisk {
    if (_checking) return;
    _checking = YES;
    [_symbols removeAllObjects];
    for (BDEditor *editor in [_editors allValues]) {
        if (!editor.changedOnDisk) continue;
        NSString *name = [editor.path lastPathComponent];
        if (editor.modified &&
            NXTRunAlertPanel(@"Changed File", @"%@ was changed by another application, and here too. "
                                               "Do you want to read it again and lose the changes made here?",
                             @"Keep", @"Read Again", nil, name) == NSAlertDefaultReturn) {
            [editor save];
            continue;
        }
        [editor revert];
        [self _say:[NSString stringWithFormat:@"%@ was read again.", name]];
    }
    _checking = NO;
}

// The name of the file changed: the project, the editor and the browser follow it.
- (void)_moveEditor:(BDEditor *)editor to:(NSString *)path {
    NSString *old = editor.path;
    if (_editors[path] && _editors[path] != editor) [self _dropEditor:_editors[path]];
    [_editors removeObjectForKey:old];
    [_outsiders removeObject:old];
    editor.path = path;
    _editors[path] = editor;
    for (BDTornWindow *torn in _torn) {
        if (torn.editor == editor) [torn.window setTitleWithRepresentedFilename:path];
    }
}

- (void)fileAtPath:(NSString *)path movedTo:(NSString *)newPath {
    if (_editors[path]) [self _moveEditor:_editors[path] to:newPath];
    else [_breakpoints file:path renamedTo:newPath];
    [self _projectChanged:nil];
}

- (BOOL)_saveAs:(BDEditor *)editor title:(NSString *)title rich:(BOOL)rich {
    NSString *proposed = editor.path;
    if (rich) proposed = [[proposed stringByDeletingPathExtension] stringByAppendingPathExtension:@"rtf"];
    NSString *path = [BDPanels askForPathToSave:proposed title:title];
    if (!path) return NO;
    if (rich && ![[path pathExtension] isEqualToString:@"rtf"]) path = [path stringByAppendingPathExtension:@"rtf"];
    if (rich) [editor makeRich];
    if (![editor writeToPath:path]) {
        NXTRunAlertPanel(title, @"%@ could not be written.", @"OK", nil, nil, path);
        return NO;
    }
    [self _moveEditor:editor to:path];
    [editor save];
    NSString *file = nil;
    BDProject *project = [self _projectOfPath:path file:&file];
    if (!file) {
        // It would be of the one with the nearest folder.
        for (BDProject *each in _project.family) {
            if ([path hasPrefix:[each.folder stringByAppendingString:@"/"]] &&
                [each.folder length] >= [project.folder length]) project = each;
        }
        if (project && NXTRunAlertPanel(title, @"Do you want to add %@ to the project?", @"Add", @"Don't Add", nil,
                                        [path lastPathComponent]) == NSAlertDefaultReturn) {
            NSString *problem = nil;
            file = [project addFileAtPath:path error:&problem];
        }
    }
    if (!file && ![_outsiders containsObject:path]) [_outsiders addObject:path];
    [self _projectChanged:nil];
    if (editor == _shown) {
        if (file) [self _selectFile:file category:[project categoryOfFile:file] in:project];
        else [self _selectFile:path category:kOutsiders in:_project];
    }
    return YES;
}

- (BOOL)_save:(BDEditor *)editor {
    if (editor.untitled) return [self _saveAs:editor title:@"Save As" rich:NO];
    if (editor.changedOnDisk &&
        NXTRunAlertPanel(@"Save", @"%@ was changed by another application after it was read here. "
                                   "Save it and lose those changes?", @"Cancel", @"Save", nil,
                         [editor.path lastPathComponent]) == NSAlertDefaultReturn) return NO;
    if ([editor save]) {
        [self _say:[NSString stringWithFormat:@"%@ saved.", [editor.path lastPathComponent]]];
        return YES;
    }
    NXTRunAlertPanel(@"Save", @"%@ could not be written.", @"OK", nil, nil, editor.path);
    return NO;
}

- (void)_setAutosave {
    NSTimeInterval seconds = 60 * [BDPreferences autosaveMinutes];
    if (_autosave ? [_autosave timeInterval] == seconds : !seconds) return;
    [_autosave invalidate];
    _autosave = seconds ? [NSTimer scheduledTimerWithTimeInterval:seconds target:self selector:@selector(_autosave:)
                                                         userInfo:nil repeats:YES] : nil;
}

// It never asks: what needs an answer is left for the Save command.
- (void)_autosave:(NSTimer *)timer {
    if (_buildPanel.building) return;    // the compiler may be reading them
    NSMutableArray *saved = [NSMutableArray array], *left = [NSMutableArray array];
    for (BDEditor *editor in [self _modifiedEditors]) {
        if (editor.untitled) continue;
        BOOL safe = !editor.changedOnDisk && [[NSFileManager defaultManager] fileExistsAtPath:editor.path];
        [safe && [editor save] ? saved : left addObject:[editor.path lastPathComponent]];
    }
    if ([left count]) {
        [self _say:[NSString stringWithFormat:@"Not saved automatically: %@", [left componentsJoinedByString:@", "]]];
    } else if ([saved count]) {
        [self _say:[NSString stringWithFormat:@"%@ saved automatically.", [saved componentsJoinedByString:@", "]]];
    }
}

- (BOOL)saveModifiedFilesFor:(NSString *)purpose {
    NSArray *modified = [self _modifiedEditors];
    if (![modified count]) return YES;
    if ([purpose isEqualToString:@"build"] && [BDPreferences savesBeforeBuilding]) {
        for (BDEditor *editor in modified) {
            if (![self _save:editor]) return NO;
        }
        return YES;
    }
    NSInteger answer = [BDPanels askToSaveFiles:[modified valueForKey:@"path"] purpose:purpose];
    if (answer == 0) return NO;
    if (answer == 2) {
        for (BDEditor *editor in modified) {
            if (![self _save:editor]) return NO;
        }
    }
    return YES;
}

#pragma mark Actions

- (BDBuildPanel *)buildPanel {
    if (!_buildPanel) _buildPanel = [[BDBuildPanel alloc] initWithProjectWindow:self];
    return _buildPanel;
}

- (BDFindPanel *)_findPanel {
    if (!_findPanel) _findPanel = [[BDFindPanel alloc] initWithProjectWindow:self];
    return _findPanel;
}

- (void)showFindPanel:(id)sender { [[self _findPanel] show]; }
- (void)findReferences:(id)sender { [[self _findPanel] find:self.editor.selectedWord ?: @"" mode:BDFindReferences]; }
- (void)findDefinitions:(id)sender { [[self _findPanel] find:self.editor.selectedWord ?: @"" mode:BDFindDefinitions]; }
- (void)findText:(id)sender { [[self _findPanel] find:self.editor.selectedWord ?: @"" mode:BDFindText]; }
- (void)findRegularExpression:(id)sender { [[self _findPanel] find:self.editor.selectedWord ?: @"" mode:BDFindRegularExpression]; }
- (void)nextMatch:(id)sender { [_findPanel goToMatch:1]; }
- (void)previousMatch:(id)sender { [_findPanel goToMatch:-1]; }

- (void)showInspector:(id)sender {
    if (!_inspector) _inspector = [[BDInspector alloc] initWithProjectWindow:self];
    [_inspector show];
}

- (void)showLoadedFiles:(id)sender {
    if (!_loadedPanel) _loadedPanel = [[BDLoadedFilesPanel alloc] initWithProjectWindow:self];
    [_loadedPanel show];
}

- (void)sortFilesByTime:(id)sender {
    _sortByName = NO;
    [_loadedPanel reload];
}

- (void)sortFilesByName:(id)sender {
    _sortByName = YES;
    [_loadedPanel reload];
}

- (void)_showFile:(NSInteger)step {
    NSArray<BDEditor *> *editors = [self loadedEditors];
    if (![editors count]) return;
    NSUInteger place = _shown ? [editors indexOfObject:_shown] : NSNotFound;
    NSInteger count = [editors count];
    NSInteger next = place == NSNotFound ? 0 : ((NSInteger)place + step + count) % count;
    _cycling = YES;    // the order stays while going through it
    [self showFileAtPath:editors[next].path line:0 message:nil];
    _cycling = NO;
}
- (void)nextFile:(id)sender { [self _showFile:1]; }
- (void)previousFile:(id)sender { [self _showFile:-1]; }

- (void)toggleToolBar:(id)sender {
    BOOL hide = ![_tools[0] isHidden];
    for (NSView *view in _tools) [view setHidden:hide];
    NSRect r = [[_window contentView] bounds];
    CGFloat top = hide ? 8 : 65;
    [_split setFrame:NSMakeRect(8, top, NSWidth(r) - 16, NSHeight(r) - top - 8)];
    [[_window contentView] setNeedsDisplay:YES];
}

#pragma mark Views

- (void)splitView:(id)sender {
    if (!_shown) return;
    _isSplit = !_isSplit;
    for (NSView *old in [[_editorArea subviews] copy]) [old removeFromSuperview];
    [_shown.view removeFromSuperview];
    [self _showEditor:_shown];
    [_window makeFirstResponder:[_shown.view documentView]];
}

- (void)maximizeView:(id)sender {
    if ([_browser superview]) [_browser removeFromSuperview];
    else [_split addSubview:_browser positioned:NSWindowBelow relativeTo:_editorArea];
    [self splitView:_split resizeSubviewsWithOldSize:[_split bounds].size];
    [_split setNeedsDisplay:YES];
}

- (void)tearOff:(id)sender {
    BDEditor *editor = self.editor;
    if (!editor) return;
    BDTornWindow *torn = [[BDTornWindow alloc] init];
    NSRect r = NSMakeRect(0, 0, 520, 400);
    torn.editor = editor;
    torn.window = [[NSWindow alloc] initWithContentRect:r
        styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask | NSResizableWindowMask
          backing:NSBackingStoreBuffered defer:NO];
    [torn.window setReleasedWhenClosed:NO];
    [torn.window setMinSize:NSMakeSize(200, 120)];
    [torn.window setTitleWithRepresentedFilename:editor.path];
    [torn.window setDocumentEdited:editor.modified];
    NSRect main = [_window frame];
    CGFloat step = 24 * ([_torn count] + 1);
    [torn.window setFrameTopLeftPoint:NSMakePoint(NSMinX(main) + step, NSMaxY(main) - step)];
    torn.view = [editor newView];
    [torn.view setFrame:NSInsetRect([[torn.window contentView] bounds], 8, 8)];
    [[torn.window contentView] addSubview:torn.view];
    [torn.window setDelegate:self];
    [_torn addObject:torn];
    [torn.window makeKeyAndOrderFront:nil];
    [torn.window makeFirstResponder:[torn.view documentView]];
}

#pragma mark More of the files

- (void)saveFileAs:(id)sender {
    BDEditor *editor = self.editor;
    if (editor) [self _saveAs:editor title:@"Save As" rich:NO];
}

- (void)saveFileTo:(id)sender {
    BDEditor *editor = self.editor;
    NSString *path = editor ? [BDPanels askForPathToSave:editor.path title:@"Save To"] : nil;
    if (!path) return;
    if ([path isEqualToString:editor.path]) [self _save:editor];
    else if (![editor writeToPath:path]) NXTRunAlertPanel(@"Save To", @"%@ could not be written.", @"OK", nil, nil, path);
    else [self _say:[NSString stringWithFormat:@"%@ written.", [path lastPathComponent]]];
}

- (void)makeRichText:(id)sender {
    if (self.editor) [self _saveAs:self.editor title:@"Make Rich Text" rich:YES];
}

- (void)newUntitled:(id)sender {
    NSString *path;
    NSUInteger n = 1;
    do {
        path = [self.selectedProject.folder stringByAppendingPathComponent:[NSString stringWithFormat:@"Untitled-%lu", (unsigned long)n++]];
    } while (_editors[path] || [[NSFileManager defaultManager] fileExistsAtPath:path]);
    BDEditor *editor = [[BDEditor alloc] initUntitledWithPath:path];
    editor.breakpoints = _breakpoints;
    _editors[path] = editor;
    [_viewed insertObject:editor atIndex:0];
    [self showFileAtPath:path line:0 message:nil];
}

- (void)renameFile:(id)sender {
    NSArray *files = [self _selectedFiles];
    BDProject *project = self.selectedProject;
    if ([files count] != 1 || ![project categoryOfFile:files[0]]) return;
    NSString *file = files[0], *old = [project pathOfFile:file], *problem = nil;
    NSString *name = [BDPanels ask:@"New name:" title:@"Rename" value:[file lastPathComponent] button:@"Rename"];
    if (!name || [name isEqualToString:[file lastPathComponent]]) return;
    NSString *renamed = [project renameFile:file to:name error:&problem];
    if (!renamed) {
        NXTRunAlertPanel(@"Rename", @"%@", @"OK", nil, nil, problem);
        return;
    }
    [self fileAtPath:old movedTo:[project pathOfFile:renamed]];
    [self _selectFile:renamed category:[project categoryOfFile:renamed] in:project];
    [self _openFile:renamed];
}

// By its name: one of the project, or a header of the system.
- (void)openQuickly:(id)sender {
    NSString *word = self.editor.selectedWord ?: @"";
    if ([word rangeOfString:@"\n"].length) word = @"";
    NSString *name = [BDPanels ask:@"Name:" title:@"Open Quickly" value:word button:@"Open"];
    name = [name stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"<>\" "]];
    if (![name length]) return;
    NSMutableArray *found = [NSMutableArray array];
    for (BDProject *project in _project.family) {
        for (NSString *category in [BDProject categories]) {
            if ([category isEqualToString:kSubprojects]) continue;
            for (NSString *file in [project filesInCategory:category]) {
                NSString *last = [file lastPathComponent], *path = [project pathOfFile:file];
                if ([last isEqualToString:name] || [file isEqualToString:name]) [found insertObject:path atIndex:0];
                else if ([[last lowercaseString] hasPrefix:[name lowercaseString]]) [found addObject:path];
            }
        }
    }
    if ([found count]) {
        [self showFileAtPath:found[0] line:0 message:nil];
        return;
    }
    NSMutableArray *folders = [NSMutableArray arrayWithObject:_project.folder];
    [folders addObjectsFromArray:_project.attributes[@"HEADERSEARCH"] ?: @[]];
    for (NSString *library in NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSAllDomainsMask, YES)) {
        [folders addObject:[library stringByAppendingPathComponent:@"Headers"]];
    }
    [folders addObjectsFromArray:@[ @"/Developer/Headers", @"/usr/local/include", @"/usr/include" ]];
    NSMutableArray *names = [NSMutableArray arrayWithObject:name];
    if (![[name pathExtension] length]) [names addObject:[name stringByAppendingPathExtension:@"h"]];
    for (NSString *each in names) {
        for (NSString *folder in folders) {
            for (NSString *inside in @[ @"", @"AppKit", @"Foundation" ]) {
                NSString *path = [[folder stringByAppendingPathComponent:inside] stringByAppendingPathComponent:each];
                if ([path isAbsolutePath] && [BDEditor canEditFile:path]) {
                    [self showFileAtPath:path line:0 message:nil];
                    return;
                }
            }
        }
    }
    [self _say:[NSString stringWithFormat:@"%@ was not found.", name]];
    NSBeep();
}

- (void)goToLineNumber:(id)sender {
    BDEditor *editor = self.editor;
    if (!editor) return;
    NSString *before = [editor.text substringToIndex:[editor.textView selectedRange].location];
    NSUInteger line = [[before componentsSeparatedByString:@"\n"] count];
    NSString *answer = [BDPanels ask:@"Line number:" title:@"Line Number"
                               value:[NSString stringWithFormat:@"%lu", (unsigned long)line] button:@"Go"];
    if ([answer integerValue] > 0) [editor goToLine:[answer integerValue]];
}

- (void)jumpToSelection:(id)sender {
    NSTextView *text = self.editor.textView;
    [text scrollRangeToVisible:[text selectedRange]];
}

- (void)indentLines:(id)sender { [self.editor indentSelection]; }
- (void)compressWhitespace:(id)sender { [self.editor compressWhitespace]; }
- (void)expandMessage:(id)sender { if (![self.editor expandMessage]) NSBeep(); }

- (void)completeCode:(id)sender { [self.editor completeCode]; }
- (void)commentLines:(id)sender { [self.editor commentSelection]; }
- (void)duplicateLines:(id)sender { [self.editor duplicateSelection]; }
- (void)moveLinesUp:(id)sender { [self.editor moveSelection:-1]; }
- (void)moveLinesDown:(id)sender { [self.editor moveSelection:1]; }
- (void)nextProblem:(id)sender { if (![self.editor goToProblem:1]) NSBeep(); }
- (void)previousProblem:(id)sender { if (![self.editor goToProblem:-1]) NSBeep(); }
- (void)fixProblem:(id)sender { if (![self.editor fixProblem]) NSBeep(); }
- (void)openDefinition:(id)sender { [self _showWhatIs:self.editor.selectedWord]; }

- (void)showManPage:(id)sender {
    NSString *word = self.editor.selectedWord ?: @"";
    word = [BDPanels ask:@"Page:" title:@"Man Page" value:word button:@"Show"];
    if (word && ![BDPanels showManPage:word]) {
        NXTRunAlertPanel(@"Man Page", @"There is no page for %@.", @"OK", nil, nil, word);
    }
}

#pragma mark Subprojects

- (void)_showSubproject:(BDProject *)project problem:(NSString *)problem title:(NSString *)title {
    if (project) [self _selectFile:nil category:nil in:project];
    else NXTRunAlertPanel(title, @"%@", @"OK", nil, nil, problem);
}

- (void)newSubproject:(id)sender {
    NSString *type = nil, *problem = nil;
    BDProject *parent = self.selectedProject;
    NSString *name = [BDPanels askForNewSubprojectIn:parent.name type:&type];
    if (!name) return;
    [self _showSubproject:[parent createSubprojectNamed:name type:type error:&problem] problem:problem title:@"New Subproject"];
}

- (void)addSubprojects:(id)sender {
    BDProject *parent = self.selectedProject;
    NXTOpenPanel *panel = [NXTOpenPanel openPanel];
    [panel setTitle:@"Add Subprojects"];
    [panel setAllowsMultipleSelection:YES];
    [panel setCanChooseDirectories:NO];
    [panel setCanChooseFiles:YES];
    if ([panel runModalForDirectory:parent.folder file:nil types:@[ @"project" ]] != NSOKButton) return;
    for (NSString *path in [panel filenames]) {
        NSString *problem = nil;
        [self _showSubproject:[parent addSubprojectAtPath:path error:&problem] problem:problem title:@"Add Subprojects"];
    }
}

#pragma mark Launcher and indexer

- (BDLaunchPanel *)_launchPanel {
    if (!_launchPanel) _launchPanel = [[BDLaunchPanel alloc] initWithProjectWindow:self];
    return _launchPanel;
}

- (void)showLauncher:(id)sender { [[self _launchPanel] show]; }
- (void)runProgram:(id)sender { [[self _launchPanel] run:sender]; }
- (void)debugProgram:(id)sender { [[self _launchPanel] debug:sender]; }

- (BDIndexerPanel *)_indexerPanel {
    if (!_indexerPanel) _indexerPanel = [[BDIndexerPanel alloc] initWithProjectWindow:self];
    return _indexerPanel;
}

- (void)showIndexer:(id)sender { [[self _indexerPanel] show]; }
- (void)purgeIndices:(id)sender { [[self _indexerPanel] purge:sender]; }
- (void)indexProject:(id)sender { [[self _indexerPanel] indexProject:sender]; }
- (void)indexFile:(id)sender { [[self _indexerPanel] indexFile:sender]; }

- (void)askWhatIs:(id)sender {
    if ([BDEditor asksForWord]) {
        [BDEditor askForWord:nil];
        [self _say:@""];
        return;
    }
    __weak BDProjectWindow *weak = self;
    [self _say:@"Click a word to see what it is."];
    [BDEditor askForWord:^(BDEditor *editor, NSString *word) { [weak _showWhatIs:word]; }];
}

// Its definition, in the project or in the headers of the system; or its page.
- (void)_showWhatIs:(NSString *)word {
    [self _say:@""];
    if (![word length]) return;
    NSArray<BDResult *> *found = [_index definitionsOf:word];
    if ([found count]) {
        [self showFileAtPath:found[0].file line:found[0].line message:nil];
        if ([found count] > 1) {
            [self _say:[NSString stringWithFormat:@"%@: the first of %lu definitions.", word, (unsigned long)[found count]]];
        }
    } else if (![BDPanels showManPage:word]) {
        [self _say:[NSString stringWithFormat:@"%@ was not found.", word]];
        NSBeep();
    }
}

#pragma mark Actions of the menus

- (void)showBuildPanel:(id)sender { [[self buildPanel] show]; }
- (void)buildProject:(id)sender { if (![self buildPanel].building) [[self buildPanel] build:sender]; }
- (void)stopBuild:(id)sender { [_buildPanel stop:sender]; }
- (void)cleanProject:(id)sender { [[self buildPanel] clean:sender]; }
- (void)nextError:(id)sender { [_buildPanel goToIssue:1]; }
- (void)previousError:(id)sender { [_buildPanel goToIssue:-1]; }

- (void)saveProject:(id)sender {
    BOOL saved = YES;
    for (BDProject *project in _project.family) saved = [project save] && saved;
    if (saved) [self _say:@"Project saved."];
    else NXTRunAlertPanel(@"Save", @"The project could not be written in %@.", @"OK", nil, nil, _project.folder);
}

- (void)addFiles:(id)sender {
    BDProject *project = self.selectedProject;
    NXTOpenPanel *panel = [NXTOpenPanel openPanel];
    [panel setTitle:@"Add Files"];
    [panel setAllowsMultipleSelection:YES];
    [panel setCanChooseDirectories:NO];
    [panel setCanChooseFiles:YES];
    if ([panel runModalForDirectory:project.folder file:nil types:nil] != NSOKButton) return;
    NSString *last = nil;
    for (NSString *path in [panel filenames]) {
        NSString *problem = nil;
        NSString *name = [project addFileAtPath:path category:[self _selectedCategory] error:&problem];
        if (!name) NXTRunAlertPanel(@"Add Files", @"%@", @"OK", nil, nil, problem);
        else last = name;
    }
    if (last) {
        [self _selectFile:last category:[project categoryOfFile:last] in:project];
        [self _openFile:last];
    }
}

- (void)newInProject:(id)sender {
    BDProject *project = self.selectedProject;
    BOOL header = NO;
    NSString *name = [BDPanels askForNewFile:&header];
    if (![name length]) return;
    NSString *problem = nil;
    if (![project createFileNamed:name withHeader:header error:&problem]) {
        NXTRunAlertPanel(@"New in Project", @"%@", @"OK", nil, nil, problem);
        return;
    }
    [self _selectFile:name category:[project categoryOfFile:name] in:project];
    [self _openFile:name];
}

- (void)removeFiles:(id)sender {
    BDProject *project = self.selectedProject;
    NSArray *files = [self _selectedFiles];
    if (![files count] && project != _project && ![self _selectedCategory]) {
        // A subproject.
        if (NXTRunAlertPanel(@"Remove Files", @"Remove the subproject %@ from %@? Its folder stays on the disk.",
                             @"Remove", @"Cancel", nil, project.name, project.parent.name) != NSAlertDefaultReturn) return;
        BDProject *parent = project.parent;
        NSString *inside = [project.folder stringByAppendingString:@"/"];
        for (NSString *path in [_editors allKeys]) if ([path hasPrefix:inside]) [self _closeEditorOf:path];
        [parent removeFile:[parent nameOfSubproject:project]];
        return;
    }
    if (![files count]) return;
    NSString *what = [files count] == 1 ? [files[0] lastPathComponent]
                                        : [NSString stringWithFormat:@"%lu files", (unsigned long)[files count]];
    if (NXTRunAlertPanel(@"Remove Files", @"Remove %@ from the project? The files stay on the disk.",
                         @"Remove", @"Cancel", nil, what) != NSAlertDefaultReturn) return;
    for (NSString *file in files) {
        [self _closeEditorOf:[project pathOfFile:file]];
        if ([_outsiders containsObject:file]) [_outsiders removeObject:file];
        else [project removeFile:file];
    }
    [self _projectChanged:nil];
}

// Forgets it, without asking.
- (void)_dropEditor:(BDEditor *)editor {
    for (BDTornWindow *torn in [_torn copy]) {
        if (torn.editor != editor) continue;
        [self _closeTorn:torn];
        [torn.window orderOut:nil];
    }
    [_editors removeObjectForKey:editor.path];
    [_viewed removeObject:editor];
    if (_shown == editor) {
        _shown = nil;
        [self _showView:[self _emptyView]];
    }
}

- (void)_closeEditorOf:(NSString *)path {
    BDEditor *editor = _editors[path];
    if (!editor) return;
    if (editor.modified &&
        NXTRunAlertPanel(@"Close", @"%@ has changes that were not saved.", @"Save", @"Don't Save", nil,
                         [path lastPathComponent]) == NSAlertDefaultReturn) {
        if (![self _save:editor]) return;
        path = editor.path;
    }
    [self _dropEditor:editor];
    if ([_outsiders containsObject:path]) {
        [_outsiders removeObject:path];
        [self _reloadBrowser];
    }
    [self _markFiles];
    [self _showSelection];
}

- (void)saveFile:(id)sender { if (self.editor) [self _save:self.editor]; }
- (void)saveFiles:(id)sender { for (BDEditor *editor in [self _modifiedEditors]) [self _save:editor]; }
- (void)closeFile:(id)sender { if (self.editor) [self _closeEditorOf:self.editor.path]; }
- (void)revertFile:(id)sender {
    BDEditor *editor = self.editor;
    if (NXTRunAlertPanel(@"Revert", @"Revert %@ to the version on the disk and lose the changes?",
                         @"Revert", @"Cancel", nil, [editor.path lastPathComponent]) == NSAlertDefaultReturn) {
        [editor revert];
    }
}

- (void)undoEdit:(id)sender { [self.editor.undoManager undo]; }
- (void)redoEdit:(id)sender { [self.editor.undoManager redo]; }
- (void)shiftLeft:(id)sender { [self.editor shiftSelection:NO]; }
- (void)shiftRight:(id)sender { [self.editor shiftSelection:YES]; }

// The menu asks this one when the window is the key window, and the delegate
// of the application when a panel is.
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    SEL action = [item action];
    if (sel_isEqual(action, @selector(toggleToolBar:))) {
        [item setTitle:[_tools[0] isHidden] ? @"Show Tool Bar" : @"Hide Tool Bar"];
    }
    if ([NSApp modalWindow]) return NO;
    BDEditor *editor = self.editor;
    NSUndoManager *undo = editor.undoManager;
    if (sel_isEqual(action, @selector(undoEdit:))) return [undo canUndo];
    if (sel_isEqual(action, @selector(redoEdit:))) return [undo canRedo];
    if (sel_isEqual(action, @selector(saveFile:))) return editor.modified || editor.untitled;
    if (sel_isEqual(action, @selector(revertFile:))) return editor.modified && !editor.untitled;
    if (sel_isEqual(action, @selector(makeRichText:))) return editor && !editor.rich && ![BDSource isSourceFile:editor.path];
    static NSSet *editing;
    if (!editing) {
        editing = [NSSet setWithArray:[@"closeFile: shiftLeft: shiftRight: indentLines: compressWhitespace: expandMessage: "
            "completeCode: openDefinition: commentLines: duplicateLines: moveLinesUp: moveLinesDown: "
            "saveFileAs: saveFileTo: tearOff: goToLineNumber: jumpToSelection:" componentsSeparatedByString:@" "]];
    }
    if ([editing containsObject:NSStringFromSelector(action)]) return editor != nil;
    if (sel_isEqual(action, @selector(nextProblem:)) || sel_isEqual(action, @selector(previousProblem:))) return editor.hasProblems;
    if (sel_isEqual(action, @selector(fixProblem:))) return editor.canFixProblem;
    if (sel_isEqual(action, @selector(splitView:))) return _shown != nil;
    if (sel_isEqual(action, @selector(renameFile:))) {
        NSArray *files = [self _selectedFiles];
        return [files count] == 1 && [self.selectedProject categoryOfFile:files[0]];
    }
    if (sel_isEqual(action, @selector(nextFile:)) || sel_isEqual(action, @selector(previousFile:))) return [_viewed count] > 1;
    if (sel_isEqual(action, @selector(nextMatch:)) || sel_isEqual(action, @selector(previousMatch:))) return _findPanel.hasMatches;
    if (sel_isEqual(action, @selector(saveFiles:))) return [[self _modifiedEditors] count] > 0;
    if (sel_isEqual(action, @selector(removeFiles:))) {
        return [[self _selectedFiles] count] > 0 || (self.selectedProject != _project && ![self _selectedCategory]);
    }
    if (sel_isEqual(action, @selector(addFiles:))) return ![self.selectedProject.type isEqualToString:@"Aggregate"];
    if (sel_isEqual(action, @selector(runProgram:))) return !_launchPanel.running;
    if (sel_isEqual(action, @selector(debugProgram:))) return !_launchPanel.running;
    if (sel_isEqual(action, @selector(indexProject:))) {
        [item setTitle:self.selectedProject == _project ? @"Index Project" : @"Index Subproject"];
    }
    if (sel_isEqual(action, @selector(indexFile:))) return editor && [BDSource isSourceFile:editor.path];
    if (sel_isEqual(action, @selector(buildProject:)) || sel_isEqual(action, @selector(cleanProject:))) return !_buildPanel.building;
    if (sel_isEqual(action, @selector(stopBuild:))) return _buildPanel.building;
    if (sel_isEqual(action, @selector(nextError:)) || sel_isEqual(action, @selector(previousError:))) return _buildPanel.hasIssues;
    return YES;
}

@end
