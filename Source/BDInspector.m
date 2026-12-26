/*
   Project: Builder
   Module:  BDInspector

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDInspector.h"
#import "BDProject.h"
#import "BDProjectWindow.h"
#import "BDResultsView.h"
#import "BDWidgets.h"
#import <DesktopKit/NXTAlert.h>
#import <DesktopKit/NXTOpenPanel.h>

static const CGFloat kWidth = 268;

// The well of the application icon: an image dropped on it is the icon.
@interface BDIconWell : NSImageView
@property (nonatomic, copy) void (^dropped)(NSString *path);
@end

@implementation BDIconWell

- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) [self registerForDraggedTypes:@[ NSFilenamesPboardType ]];
    return self;
}

- (NSString *)_imageOf:(id<NSDraggingInfo>)info {
    NSArray *files = [[info draggingPasteboard] propertyListForType:NSFilenamesPboardType];
    NSString *path = [files isKindOfClass:[NSArray class]] && [files count] == 1 ? files[0] : nil;
    return [[NSImage imageFileTypes] containsObject:[[path pathExtension] lowercaseString]] ? path : nil;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info {
    return [self _imageOf:info] ? NSDragOperationCopy : NSDragOperationNone;
}
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info { return [self draggingEntered:info]; }
- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)info { return [self _imageOf:info] != nil; }
- (BOOL)performDragOperation:(id<NSDraggingInfo>)info {
    NSString *path = [self _imageOf:info];
    if (path) _dropped(path);
    return path != nil;
}
- (void)concludeDragOperation:(id<NSDraggingInfo>)info {}

@end

@interface BDInspector () <NSTextFieldDelegate, NSTableViewDataSource>
@end

@implementation BDInspector {
    NSPopUpButton *_pages, *_order;
    NSArray<NSView *> *_views;
    NSMutableDictionary<NSString *, NSTextField *> *_fields;    // by the key of the attribute
    NSTextField *_projectName, *_folder, *_fileName;
    NSButton *_remove, *_add;
    BDNameList *_folders;
    BDIconWell *_well;
    NSTableView *_icons;
    NSImageView *_fileIcon;
    NSArray<NSButton *> *_switches;
    BOOL _changing;
}

+ (NSString *)title { return @"Project Inspector"; }
+ (NSSize)size { return NSMakeSize(kWidth, 403); }
+ (NSPoint)offset { return NSMakePoint(223, 221); }

- (void)makeContents:(NSView *)content {
    _fields = [NSMutableDictionary dictionary];
    _pages = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(66, 6, 136, 20) pullsDown:NO];
    [_pages addItemsWithTitles:@[ @"Build Attributes", @"Project Attributes", @"File Attributes" ]];
    [_pages setTarget:self];
    [_pages setAction:@selector(_changePage:)];
    [content addSubview:_pages];
    [content addSubview:[BDWidgets lineAt:33 width:kWidth]];
    NSMutableArray *views = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        NSView *view = [[BDFlippedView alloc] initWithFrame:NSMakeRect(0, 35, kWidth, 368)];
        [content addSubview:view];
        [views addObject:view];
    }
    _views = views;
    [self _makeBuildPage:views[0]];
    [self _makeProjectPage:views[1]];
    [self _makeFilePage:views[2]];
    [self reload];
}

- (NSTextField *)_field:(NSString *)key label:(NSString *)label frame:(NSRect)frame in:(NSView *)view {
    [view addSubview:[BDWidgets labelWithText:label frame:NSMakeRect(2, NSMinY(frame) + 2, NSMinX(frame) - 5, 17)
                                    alignment:NSRightTextAlignment]];
    return [self _field:key frame:frame in:view];
}

- (NSTextField *)_field:(NSString *)key frame:(NSRect)frame in:(NSView *)view {
    NSTextField *field = [[NSTextField alloc] initWithFrame:frame];
    [field setDelegate:self];
    [view addSubview:field];
    if (key) _fields[key] = field;
    return field;
}

- (NSButton *)_button:(NSString *)title frame:(NSRect)frame action:(SEL)action in:(NSView *)view {
    NSButton *button = [[NSButton alloc] initWithFrame:frame];
    [button setTitle:title];
    [button setTarget:self];
    [button setAction:action];
    [view addSubview:button];
    return button;
}

// The original has one for each system it builds for.
- (void)_addSystemAt:(CGFloat)y in:(NSView *)view {
    NSPopUpButton *system = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(9, y, 252, 20) pullsDown:NO];
    [system addItemWithTitle:@"GNUstep"];
    [view addSubview:system];
}

- (void)_makeBuildPage:(NSView *)view {
    _projectName = [BDWidgets labelWithText:@"" frame:NSMakeRect(0, 4, kWidth, 17) alignment:NSCenterTextAlignment];
    [view addSubview:_projectName];
    [view addSubview:[BDWidgets lineAt:23 width:kWidth]];
    _order = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(9, 29, 252, 20) pullsDown:NO];
    [_order addItemsWithTitles:@[ @"Framework Search Order", @"Header Search Order", @"Library Search Order" ]];
    [_order setTarget:self];
    [_order setAction:@selector(reload)];
    [view addSubview:_order];
    NSScrollView *scroll;
    _folders = [BDNameList listInScrollView:&scroll frame:NSMakeRect(9, 55, 252, 74)];
    __weak BDInspector *weak = self;
    _folders.picked = ^(NSInteger index) { [weak _pickFolder]; };
    [view addSubview:scroll];
    _folder = [self _field:nil frame:NSMakeRect(9, 132, 252, 21) in:view];
    [self _button:@"Set..." frame:NSMakeRect(9, 157, 81, 25) action:@selector(_chooseFolder:) in:view];
    _remove = [self _button:@"Remove" frame:NSMakeRect(94, 157, 81, 25) action:@selector(_removeFolder:) in:view];
    _add = [self _button:@"Add" frame:NSMakeRect(179, 157, 81, 25) action:@selector(_addFolder:) in:view];
    [view addSubview:[BDWidgets lineAt:185 width:kWidth]];
    [self _addSystemAt:192 in:view];
    CGFloat y = 218;
    for (NSArray *row in @[ @[ @"GNUSTEP_COMPILEROPTIONS", @"Compiler Flags:" ], @[ @"GNUSTEP_LINKEROPTIONS", @"Linker Flags:" ],
                            @[ @"GNUSTEP_INSTALLDIR", @"Install In:" ], @[ @"GNUSTEP_BUILDDIR", @"Build In:" ],
                            @[ @"GNUSTEP_BUILDTOOL", @"Build Tool:" ],
                            @[ @"GNUSTEP_PUBLICHEADERSDIR", @"Public Headers In:" ] ]) {
        [self _field:row[0] label:row[1] frame:NSMakeRect(113, y, 148, 21) in:view];
        y += 24;
    }
}

- (void)_makeProjectPage:(NSView *)view {
    [self _field:@"PROJECTNAME" label:@"Project Name:" frame:NSMakeRect(106, 6, 156, 21) in:view];
    [self _field:@"LANGUAGE" label:@"Language:" frame:NSMakeRect(106, 30, 156, 21) in:view];
    [self _field:@"APPCLASS" label:@"Application Class:" frame:NSMakeRect(106, 54, 156, 21) in:view];
    [view addSubview:[BDWidgets lineAt:81 width:kWidth]];
    [self _addSystemAt:89 in:view];
    [self _field:@"GNUSTEP_MAINNIB" label:@"Main NIB File:" frame:NSMakeRect(90, 116, 171, 21) in:view];

    NSBox *box = [[NSBox alloc] initWithFrame:NSMakeRect(9, 142, 252, 220)];
    [box setTitlePosition:NSNoTitle];
    [box setBorderType:NSGrooveBorder];
    [box setContentViewMargins:NSZeroSize];
    [view addSubview:box];
    for (NSArray *label in @[ @[ @"Help File:", @147 ], @[ @"Application Icon:", @190 ], @[ @"Document Icons:", @235 ] ]) {
        [view addSubview:[BDWidgets labelWithText:label[0] frame:NSMakeRect(17, [label[1] floatValue], 160, 17)
                                        alignment:NSLeftTextAlignment]];
    }
    [self _field:@"GNUSTEP_HELPFILE" frame:NSMakeRect(19, 165, 169, 21) in:view];
    [self _field:@"GNUSTEP_APPICON" frame:NSMakeRect(19, 209, 169, 21) in:view];
    _well = [[BDIconWell alloc] initWithFrame:NSMakeRect(196, 165, 56, 56)];
    [_well setImageFrameStyle:NSImageFrameGrayBezel];
    [_well setImageScaling:NSImageScaleProportionallyDown];
    __weak BDInspector *weak = self;
    _well.dropped = ^(NSString *path) { [weak _dropIcon:path]; };
    [view addSubview:_well];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(19, 253, 169, 102)];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSBezelBorder];
    _icons = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 145, 80)];
    for (NSArray *column in @[ @[ @"Extension", @68 ], @[ @"IconName", @78 ] ]) {
        NSTableColumn *made = [[NSTableColumn alloc] initWithIdentifier:column[0]];
        [[made headerCell] setStringValue:[column[0] isEqualToString:@"IconName"] ? @"Icon Name" : column[0]];
        [made setWidth:[column[1] floatValue]];
        [made setMinWidth:40];
        [made setEditable:YES];
        [_icons addTableColumn:made];
    }
    [_icons setDataSource:self];
    [_icons setAllowsMultipleSelection:NO];
    [scroll setDocumentView:_icons];
    [view addSubview:scroll];
    [self _button:@"Add" frame:NSMakeRect(196, 301, 56, 25) action:@selector(_addIcon:) in:view];
    [self _button:@"Remove" frame:NSMakeRect(196, 330, 56, 25) action:@selector(_removeIcon:) in:view];
}

- (void)_makeFilePage:(NSView *)view {
    _fileIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(10, 13, 48, 48)];
    [_fileIcon setImageFrameStyle:NSImageFrameNone];
    [view addSubview:_fileIcon];
    _fileName = [BDWidgets labelWithText:@"" frame:NSMakeRect(60, 24, 206, 26) alignment:NSLeftTextAlignment];
    [_fileName setFont:[NSFont systemFontOfSize:18]];
    [view addSubview:_fileName];
    [view addSubview:[BDWidgets lineAt:68 width:kWidth]];
    NSMutableArray *switches = [NSMutableArray array];
    for (NSString *title in @[ @"Localizable Resource", @"Public Header", @"Project Header", @"Precompiled Header" ]) {
        NSButton *button = [self _button:title frame:NSMakeRect(62, 92 + 19 * [switches count], 180, 18)
                                  action:@selector(_changeFile:) in:view];
        [button setButtonType:NSSwitchButton];
        [button setTag:[switches count]];
        [switches addObject:button];
    }
    _switches = switches;
}

#pragma mark Showing

- (BDProject *)_project { return self.owner.selectedProject; }

- (NSString *)_orderKey {
    return @[ @"FRAMEWORKSEARCH", @"HEADERSEARCH", @"LIBRARYSEARCH" ][[_order indexOfSelectedItem]];
}

- (void)reload {
    if (_changing) return;
    BDProject *project = [self _project];
    [self.panel setTitle:[NSString stringWithFormat:@"%@ - %@", project.name, [BDInspector title]]];
    for (NSUInteger i = 0; i < 3; i++) [_views[i] setHidden:(NSInteger)i != [_pages indexOfSelectedItem]];
    [_projectName setStringValue:project.name];
    for (NSString *key in _fields) {
        if (![_fields[key] currentEditor]) [_fields[key] setStringValue:project.attributes[key] ?: @""];
    }
    BOOL application = [project.type isEqualToString:@"Application"];
    for (NSString *key in @[ @"APPCLASS", @"GNUSTEP_MAINNIB", @"GNUSTEP_HELPFILE", @"GNUSTEP_APPICON" ]) {
        [_fields[key] setEnabled:application];
    }
    [_folders setNames:project.attributes[[self _orderKey]] ?: @[] images:nil selected:-1];
    [_remove setEnabled:NO];
    [_add setEnabled:[[_folder stringValue] length] > 0];
    NSString *icon = project.attributes[@"GNUSTEP_APPICON"];
    [_well setImage:icon ? [[NSImage alloc] initWithContentsOfFile:[project pathOfFile:icon]] : nil];
    [_icons reloadData];

    NSArray *files = [self.owner selectedFiles];
    NSString *file = [files count] == 1 && [project categoryOfFile:files[0]] ? files[0] : nil;
    NSString *category = [project categoryOfFile:file];
    [_fileIcon setImage:file ? [BDWidgets iconOfFile:[project pathOfFile:file]] : nil];
    [_fileName setStringValue:file ? [file lastPathComponent] : @"No Selection"];
    BOOL header = [category isEqualToString:@"H_FILES"];
    BOOL resource = [@[ @"INTERFACES", @"IMAGES", @"OTHER_RESOURCES", @"HELP_RESOURCES" ] containsObject:category ?: @""];
    BOOL all = project.attributes[@"PUBLIC_HEADERS"] == nil;    // it does not say which are public
    NSArray *states = @[ @(file && [project isLocalizable:file]), @(header && (all || [project file:file isIn:@"PUBLIC_HEADERS"])),
                         @(header && [project file:file isIn:@"PROJECT_HEADERS"]),
                         @(header && [project file:file isIn:@"PRECOMPILED_HEADERS"]) ];
    for (NSUInteger i = 0; i < 4; i++) {
        [_switches[i] setEnabled:i == 0 ? resource : header];
        [_switches[i] setState:[states[i] boolValue] ? NSOnState : NSOffState];
    }
}

- (void)_changePage:(id)sender {
    [self.panel makeFirstResponder:nil];    // ends the editing of a field
    [self reload];
}

- (void)_do:(void (^)(void))change {
    _changing = YES;
    change();
    _changing = NO;
    [self reload];
}

#pragma mark Changing

- (void)controlTextDidChange:(NSNotification *)note {
    if ([note object] == _folder) [_add setEnabled:[[_folder stringValue] length] > 0];
}

- (void)controlTextDidEndEditing:(NSNotification *)note {
    NSTextField *field = [note object];
    BDProject *project = [self _project];
    for (NSString *key in _fields) {
        if (_fields[key] != field) continue;
        NSString *value = [[field stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([value isEqualToString:project.attributes[key] ?: @""]) return;
        if ([@[ @"PROJECTNAME", @"LANGUAGE" ] containsObject:key]) {
            NSCharacterSet *bad = [[NSCharacterSet characterSetWithCharactersInString:
                @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-+"] invertedSet];
            if (![value length] || [value rangeOfCharacterFromSet:bad].length) {
                NSBeep();
                [field setStringValue:project.attributes[key] ?: @""];
                return;
            }
        }
        [self _do:^{ [project setAttribute:value forKey:key]; }];
        return;
    }
}

- (void)close {
    [self.panel makeFirstResponder:nil];    // ends the editing of a field
    [super close];
}

- (void)windowDidResignKey:(NSNotification *)note { [self.panel makeFirstResponder:nil]; }

- (void)_pickFolder {
    NSArray *folders = [self _project].attributes[[self _orderKey]];
    BOOL picked = _folders.selected >= 0;
    [_remove setEnabled:picked];
    if (picked) [_folder setStringValue:folders[_folders.selected]];
    [_add setEnabled:[[_folder stringValue] length] > 0];
}

- (void)_chooseFolder:(id)sender {
    NXTOpenPanel *panel = [NXTOpenPanel openPanel];
    [panel setTitle:[_order titleOfSelectedItem]];
    [panel setAllowsMultipleSelection:NO];
    [panel setCanChooseDirectories:YES];
    [panel setCanChooseFiles:NO];
    NSInteger answer = [panel runModalForDirectory:[self _project].folder file:nil types:nil];
    [panel setCanChooseFiles:YES];
    if (answer != NSOKButton) return;
    [_folder setStringValue:[panel filename]];
    [_add setEnabled:YES];
}

- (void)_setFolders:(NSArray *)folders {
    [self _do:^{ [[self _project] setAttribute:[folders count] ? folders : nil forKey:[self _orderKey]]; }];
}

- (void)_addFolder:(id)sender {
    NSString *folder = [_folder stringValue];
    NSArray *folders = [self _project].attributes[[self _orderKey]] ?: @[];
    [_folder setStringValue:@""];
    if ([folder length] && ![folders containsObject:folder]) [self _setFolders:[folders arrayByAddingObject:folder]];
    else [self reload];
}

- (void)_removeFolder:(id)sender {
    NSMutableArray *folders = [[self _project].attributes[[self _orderKey]] mutableCopy];
    if (_folders.selected < 0 || _folders.selected >= (NSInteger)[folders count]) return;
    [folders removeObjectAtIndex:_folders.selected];
    [_folder setStringValue:@""];
    [self _setFolders:folders];
}

- (void)_dropIcon:(NSString *)path {
    BDProject *project = [self _project];
    NSString *problem = nil, *name = nil;
    for (NSString *image in [project filesInCategory:@"IMAGES"]) {
        if ([[project pathOfFile:image] isEqualToString:path]) name = image;
    }
    if (!name) name = [project addFileAtPath:path error:&problem];
    if (!name) NXTRunAlertPanel(@"Application Icon", @"%@", @"OK", nil, nil, problem);
    else [self _do:^{ [project setAttribute:name forKey:@"GNUSTEP_APPICON"]; }];
}

- (void)_changeFile:(NSButton *)sender {
    BDProject *project = [self _project];
    NSArray *files = [self.owner selectedFiles];
    if ([files count] != 1) return;
    NSString *file = files[0], *problem = nil;
    BOOL on = [sender state] == NSOnState;
    if ([sender tag] == 0) {
        NSString *old = [project pathOfFile:file];
        if (![project setLocalizable:on file:file error:&problem]) {
            NXTRunAlertPanel(@"Localizable Resource", @"%@", @"OK", nil, nil, problem);
        } else {
            [self.owner fileAtPath:old movedTo:[project pathOfFile:file]];
        }
    } else {
        NSString *list = @[ @"", @"PUBLIC_HEADERS", @"PROJECT_HEADERS", @"PRECOMPILED_HEADERS" ][[sender tag]];
        if ([sender tag] == 1 && !project.attributes[list]) {
            // From now on the project says which ones.
            [project setAttribute:[[project filesInCategory:@"H_FILES"] copy] forKey:list];
        }
        [project setFile:file isIn:list to:on];
    }
    [self reload];
}

#pragma mark Document icons

- (NSArray *)_documentIcons { return [self _project].attributes[@"GNUSTEP_DOCICONS"] ?: @[]; }

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return [[self _documentIcons] count]; }

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSArray *icons = [self _documentIcons];
    return row < (NSInteger)[icons count] ? icons[row][[column identifier]] : @"";
}

- (void)tableView:(NSTableView *)table setObjectValue:(id)value forTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSMutableArray *icons = [[self _documentIcons] mutableCopy];
    if (row >= (NSInteger)[icons count]) return;
    NSMutableDictionary *icon = [icons[row] mutableCopy];
    icon[[column identifier]] = [value description] ?: @"";
    icons[row] = icon;
    [self _do:^{ [[self _project] setAttribute:icons forKey:@"GNUSTEP_DOCICONS"]; }];
}

- (void)_addIcon:(id)sender {
    [self.panel makeFirstResponder:nil];
    NSArray *icons = [[self _documentIcons] arrayByAddingObject:@{ @"Extension" : @"", @"IconName" : @"" }];
    [self _do:^{ [[self _project] setAttribute:icons forKey:@"GNUSTEP_DOCICONS"]; }];
    NSInteger row = [icons count] - 1;
    [_icons selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    [_icons editColumn:0 row:row withEvent:nil select:YES];
}

- (void)_removeIcon:(id)sender {
    [_icons abortEditing];
    NSInteger row = [_icons selectedRow];
    NSMutableArray *icons = [[self _documentIcons] mutableCopy];
    if (row < 0 || row >= (NSInteger)[icons count]) return;
    [icons removeObjectAtIndex:row];
    [self _do:^{ [[self _project] setAttribute:icons forKey:@"GNUSTEP_DOCICONS"]; }];
}

@end
