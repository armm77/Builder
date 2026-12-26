/*
   Project: Builder
   Module:  BDLaunchOptions

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDLaunchOptions.h"
#import "BDProject.h"
#import "BDProjectWindow.h"
#import "BDWidgets.h"
#import <DesktopKit/NXTOpenPanel.h>

static NSString *const kDefault = @"BDLaunchOptions";

@interface BDLaunchOptions () <NSTableViewDataSource, NSTableViewDelegate>
@end

@implementation BDLaunchOptions {
    NSPopUpButton *_pages, *_kinds;
    NSMutableArray<NSView *> *_views;
    NSTextField *_path;
    NSTableView *_programList, *_argumentList, *_variableList, *_folderList;
    NSScrollView *_argumentScroll, *_variableScroll;
    NSMutableArray<NSString *> *_added, *_programs, *_arguments, *_folders;
    NSMutableArray<NSMutableArray<NSString *> *> *_variables;    // name and value
    NSString *_chosen;
}

+ (NSString *)title { return @"Launch Options"; }
+ (NSSize)size { return NSMakeSize(422, 424); }
+ (NSPoint)offset { return NSMakePoint(173, 183); }
+ (BOOL)isResizable { return YES; }

- (void)_read {
    NSDictionary *saved = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kDefault][self.owner.project.folder];
    _added = [saved[@"executables"] ?: @[] mutableCopy];
    _arguments = [saved[@"arguments"] ?: @[] mutableCopy];
    _folders = [saved[@"folders"] ?: @[] mutableCopy];
    _variables = [NSMutableArray array];
    for (NSArray *pair in saved[@"environment"]) [_variables addObject:[pair mutableCopy]];
    _chosen = saved[@"executable"];
}

- (void)_changed {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *all = [([defaults dictionaryForKey:kDefault] ?: @{}) mutableCopy];
    NSMutableDictionary *saved = [NSMutableDictionary dictionary];
    saved[@"executables"] = [_added copy];
    saved[@"arguments"] = [_arguments copy];
    saved[@"folders"] = [_folders copy];
    saved[@"environment"] = [_variables copy];
    if (_chosen) saved[@"executable"] = _chosen;
    all[self.owner.project.folder] = saved;
    [defaults setObject:all forKey:kDefault];
    if (_changed) _changed();
}

- (NSButton *)_button:(NSString *)title at:(CGFloat)x width:(CGFloat)width action:(SEL)action in:(NSView *)view {
    NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(x, NSHeight([view bounds]) - 34, width, 24)];
    [button setTitle:title];
    [button setTarget:self];
    [button setAction:action];
    [button setAutoresizingMask:NSViewMinXMargin | NSViewMinYMargin];
    [view addSubview:button];
    return button;
}

- (NSTableView *)_listWithTitles:(NSArray *)titles top:(CGFloat)top editable:(BOOL)editable in:(NSView *)view {
    NSRect r = NSMakeRect(8, top, 406, NSHeight([view bounds]) - top - 42);
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:r];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSBezelBorder];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, [scroll contentSize].width, 100)];
    for (NSString *title in titles) {
        NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:title];
        [[column headerCell] setStringValue:title];
        [[column headerCell] setAlignment:NSLeftTextAlignment];
        [column setWidth:[scroll contentSize].width / [titles count] - 4];
        [column setEditable:editable];
        [table addTableColumn:column];
    }
    [table setDataSource:self];
    [table setDelegate:self];
    [table setDrawsGrid:NO];
    [table setBackgroundColor:[NSColor lightGrayColor]];
    [scroll setDocumentView:table];
    [view addSubview:scroll];
    return table;
}

- (void)makeContents:(NSView *)content {
    [self _read];
    [self.panel setMinSize:NSMakeSize(360, 300)];
    _pages = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(150, 9, 122, 20) pullsDown:NO];
    [_pages addItemsWithTitles:@[ @"Executables", @"Environment", @"Directories" ]];
    [_pages setTarget:self];
    [_pages setAction:@selector(_showPage:)];
    [_pages setAutoresizingMask:NSViewMinXMargin | NSViewMaxXMargin];
    [content addSubview:_pages];
    NSBox *line = [BDWidgets lineAt:37 width:422];
    [line setAutoresizingMask:NSViewWidthSizable];
    [content addSubview:line];
    _views = [NSMutableArray array];
    for (NSUInteger i = 0; i < 3; i++) {
        BDFlippedView *view = [[BDFlippedView alloc] initWithFrame:NSMakeRect(0, 40, 422, 384)];
        [view setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [content addSubview:view];
        [_views addObject:view];
    }

    [_views[0] addSubview:[BDWidgets labelWithText:@"Path:" frame:NSMakeRect(8, 9, 36, 17) alignment:NSLeftTextAlignment]];
    _path = [BDWidgets labelWithText:@"" frame:NSMakeRect(46, 9, 368, 17) alignment:NSLeftTextAlignment];
    [[_path cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
    [_path setAutoresizingMask:NSViewWidthSizable];
    [_views[0] addSubview:_path];
    _programList = [self _listWithTitles:@[ @"Executables Names" ] top:34 editable:NO in:_views[0]];
    [self _button:@"Update List" at:206 width:80 action:@selector(_update:) in:_views[0]];
    [self _button:@"Remove" at:289 width:61 action:@selector(_remove:) in:_views[0]];
    [self _button:@"Add..." at:353 width:61 action:@selector(_add:) in:_views[0]];

    _kinds = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(115, 9, 192, 20) pullsDown:NO];
    [_kinds addItemsWithTitles:@[ @"Command Line Arguments", @"Environment Variables" ]];
    [_kinds setTarget:self];
    [_kinds setAction:@selector(_showKind:)];
    [_kinds setAutoresizingMask:NSViewMinXMargin | NSViewMaxXMargin];
    [_views[1] addSubview:_kinds];
    _argumentList = [self _listWithTitles:@[ @"Command Line Arguments" ] top:38 editable:YES in:_views[1]];
    _variableList = [self _listWithTitles:@[ @"Name", @"Value" ] top:38 editable:YES in:_views[1]];
    _argumentScroll = [_argumentList enclosingScrollView];
    _variableScroll = [_variableList enclosingScrollView];
    [self _button:@"Remove" at:289 width:61 action:@selector(_remove:) in:_views[1]];
    [self _button:@"Add" at:353 width:61 action:@selector(_add:) in:_views[1]];

    [_views[2] addSubview:[BDWidgets labelWithText:@"Main Source Directory:" frame:NSMakeRect(8, 9, 140, 17)
                                         alignment:NSLeftTextAlignment]];
    NSTextField *main = [BDWidgets labelWithText:[self.owner.project.folder stringByAbbreviatingWithTildeInPath]
                                           frame:NSMakeRect(150, 9, 264, 17) alignment:NSLeftTextAlignment];
    [main setAutoresizingMask:NSViewWidthSizable];
    [_views[2] addSubview:main];
    _folderList = [self _listWithTitles:@[ @"Other Directories" ] top:34 editable:NO in:_views[2]];
    [self _button:@"Remove" at:289 width:61 action:@selector(_remove:) in:_views[2]];
    [self _button:@"Add..." at:353 width:61 action:@selector(_add:) in:_views[2]];
    [self _showPage:nil];
    [self _showKind:nil];
    [self _update:nil];
}

- (void)show {
    [self _update:nil];
    [super show];
}

- (void)close {
    [self.panel makeFirstResponder:nil];
    [super close];
}

- (void)_showPage:(id)sender {
    [self.panel makeFirstResponder:nil];
    NSInteger page = [_pages indexOfSelectedItem];
    for (NSInteger i = 0; i < 3; i++) [_views[i] setHidden:i != page];
}

- (void)_showKind:(id)sender {
    [self.panel makeFirstResponder:nil];
    BOOL variables = [_kinds indexOfSelectedItem] == 1;
    [_argumentScroll setHidden:variables];
    [_variableScroll setHidden:!variables];
}

- (NSTableView *)_list {
    switch ([_pages indexOfSelectedItem]) {
        case 0: return _programList;
        case 1: return [_kinds indexOfSelectedItem] == 1 ? _variableList : _argumentList;
        default: return _folderList;
    }
}

- (NSMutableArray *)_rowsOf:(NSTableView *)table {
    if (table == _programList) return _programs;
    if (table == _argumentList) return _arguments;
    if (table == _variableList) return _variables;
    return _folders;
}

// Those that the project makes, and those that were added.
- (void)_update:(id)sender {
    _programs = [NSMutableArray array];
    for (BDProject *project in self.owner.project.family) if (project.executablePath) [_programs addObject:project.executablePath];
    for (NSString *path in _added) if (![_programs containsObject:path]) [_programs addObject:path];
    if (_chosen && ![_programs containsObject:_chosen]) _chosen = nil;
    [_programList reloadData];
    NSString *executable = self.executable;
    NSUInteger row = executable ? [_programs indexOfObject:executable] : NSNotFound;
    if (row != NSNotFound) [_programList selectRow:row byExtendingSelection:NO];
    [_path setStringValue:[executable stringByAbbreviatingWithTildeInPath] ?: @""];
}

- (void)_add:(id)sender {
    NSTableView *list = [self _list];
    [self.panel makeFirstResponder:nil];
    if (list == _argumentList || list == _variableList) {
        if (list == _argumentList) [_arguments addObject:@""];
        else [_variables addObject:[@[ @"", @"" ] mutableCopy]];
        [list reloadData];
        NSInteger row = [list numberOfRows] - 1;
        [list selectRow:row byExtendingSelection:NO];
        [list editColumn:0 row:row withEvent:nil select:YES];
        return;
    }
    BOOL programs = list == _programList;
    NXTOpenPanel *panel = [NXTOpenPanel openPanel];
    [panel setTitle:programs ? @"Add Executable" : @"Add Directory"];
    [panel setAllowsMultipleSelection:NO];
    [panel setCanChooseDirectories:!programs];
    [panel setCanChooseFiles:programs];
    if ([panel runModalForDirectory:self.owner.project.folder file:nil types:nil] != NSOKButton) return;
    NSString *path = [panel filename];
    if (programs) {
        if ([[path pathExtension] isEqualToString:@"app"]) {
            path = [path stringByAppendingPathComponent:[[path lastPathComponent] stringByDeletingPathExtension]];
        }
        if (![[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
            NSBeep();
            return;
        }
        if (![_added containsObject:path]) [_added addObject:path];
        _chosen = path;
        [self _update:nil];
    } else {
        if (![_folders containsObject:path]) [_folders addObject:path];
        [list reloadData];
    }
    [self _changed];
}

- (void)_remove:(id)sender {
    NSTableView *list = [self _list];
    NSInteger row = [list selectedRow];
    [self.panel makeFirstResponder:nil];
    NSMutableArray *rows = [self _rowsOf:list];
    if (row < 0 || row >= (NSInteger)[rows count]) return;
    if (list == _programList) {
        // Those of the project stay.
        if (![_added containsObject:rows[row]]) {
            NSBeep();
            return;
        }
        [_added removeObject:rows[row]];
        _chosen = nil;
        [self _update:nil];
    } else {
        [rows removeObjectAtIndex:row];
        [list deselectAll:nil];
        [list reloadData];
    }
    [self _changed];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return [[self _rowsOf:table] count]; }

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSArray *rows = [self _rowsOf:table];
    if (row >= (NSInteger)[rows count]) return @"";
    if (table == _variableList) return rows[row][[[column identifier] isEqualToString:@"Name"] ? 0 : 1];
    if (table == _programList) return [rows[row] lastPathComponent];
    if (table == _folderList) return [rows[row] stringByAbbreviatingWithTildeInPath];
    return rows[row];
}

- (void)tableView:(NSTableView *)table setObjectValue:(id)value forTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSMutableArray *rows = [self _rowsOf:table];
    if (row >= (NSInteger)[rows count]) return;
    NSString *text = [value description] ?: @"";
    if (table == _variableList) rows[row][[[column identifier] isEqualToString:@"Name"] ? 0 : 1] = text;
    else if (table == _argumentList) rows[row] = text;
    else return;
    [self _changed];
}

- (void)tableViewSelectionDidChange:(NSNotification *)note {
    NSInteger row = [_programList selectedRow];
    if ([note object] != _programList || row < 0 || row >= (NSInteger)[_programs count]) return;
    [_path setStringValue:[_programs[row] stringByAbbreviatingWithTildeInPath]];
    if ([_programs[row] isEqualToString:self.executable]) return;
    _chosen = _programs[row];
    [self _changed];
}

- (NSString *)executable {
    if (_chosen) return _chosen;
    NSString *first = nil;
    for (BDProject *project in self.owner.project.family) {
        NSString *path = project.executablePath;
        if (!first) first = path;
        if (path && [[NSFileManager defaultManager] isExecutableFileAtPath:path]) return path;
    }
    return first ?: [_added firstObject];
}

- (NSArray *)arguments { return [_arguments copy]; }

- (NSDictionary *)environment {
    NSMutableDictionary *all = [NSMutableDictionary dictionary];
    for (NSArray *pair in _variables) if ([pair[0] length]) all[pair[0]] = pair[1];
    return all;
}

- (NSArray *)folders { return [_folders copy]; }

@end
