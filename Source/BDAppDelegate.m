/*
   Project: Builder
   Module:  BDAppDelegate

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDAppDelegate.h"
#import <objc/runtime.h>
#import "BDInfoPanel.h"
#import "BDPanels.h"
#import "BDProject.h"
#import "BDProjectWindow.h"
#import "BDEditor.h"
#import "BDPreferences.h"
#import "BDResultsView.h"
#import <DesktopKit/NXTAlert.h>
#import <DesktopKit/NXTHelpPanel.h>
#import <DesktopKit/NXTOpenPanel.h>

@implementation BDAppDelegate {
    NSMutableSet<NSString *> *_forwarded;    // the actions of the window of a project
    NSPanel *_projectsPanel;
    BDNameList *_projectsList;
}

#pragma mark Menus

static NSMenu *BDMenu(NSMenu *parent, NSString *title, NSArray *items) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:title];
    // Title, action, key and tag; those not made yet have no action.
    for (NSArray *item in items) {
        SEL action = [item[1] length] ? NSSelectorFromString(item[1]) : NULL;
        id made = [menu addItemWithTitle:item[0] action:action keyEquivalent:item[2]];
        if ([item count] > 3) [made setTag:[item[3] integerValue]];
    }
    NSMenuItem *item = (NSMenuItem *)[parent addItemWithTitle:title action:NULL keyEquivalent:@""];
    [parent setSubmenu:menu forItem:item];
    return menu;
}

// The menus of Project Builder 4.2.
- (void)buildMainMenu {
    NSMenu *main = [[NSMenu alloc] initWithTitle:@"Builder"];
    BDMenu(main, @"Info", @[ @[ @"Info Panel...", @"showInfoPanel:", @"" ],
                             @[ @"Preferences...", @"showPreferences:", @"" ], @[ @"Help...", @"showBuilderHelp:", @"?" ] ]);
    BDMenu(main, @"Project", @[
        @[ @"Open...", @"openProject:", @"O" ], @[ @"New...", @"newProject:", @"N" ],
        @[ @"Save", @"saveProject:", @"S" ], @[ @"Add Files...", @"addFiles:", @"A" ],
        @[ @"Save Files...", @"saveFiles:", @"Q" ], @[ @"Remove Files...", @"removeFiles:", @"r" ],
        @[ @"New Subproject...", @"newSubproject:", @"" ], @[ @"Add Subprojects...", @"addSubprojects:", @"" ] ]);
    NSMenu *file = BDMenu(main, @"File", @[
        @[ @"Open...", @"openFile:", @"o" ], @[ @"New in Project", @"newInProject:", @"n" ],
        @[ @"Save", @"saveFile:", @"s" ], @[ @"Save As...", @"saveFileAs:", @"" ], @[ @"Save To...", @"saveFileTo:", @"" ],
        @[ @"Revert to Saved", @"revertFile:", @"u" ], @[ @"Close", @"closeFile:", @"W" ] ]);
    BDMenu(file, @"View", @[ @[ @"Split", @"splitView:", @"2" ], @[ @"Maximize", @"maximizeView:", @"1" ],
                             @[ @"Tear Off", @"tearOff:", @"T" ] ]);
    [file addItemWithTitle:@"Open Quickly..." action:@selector(openQuickly:) keyEquivalent:@"D"];
    [file addItemWithTitle:@"Rename" action:@selector(renameFile:) keyEquivalent:@""];
    [file addItemWithTitle:@"New Untitled" action:@selector(newUntitled:) keyEquivalent:@""];

    NSMenu *edit = BDMenu(main, @"Edit", @[
        @[ @"Cut", @"cut:", @"x" ], @[ @"Copy", @"copy:", @"c" ], @[ @"Paste", @"paste:", @"v" ],
        @[ @"Select All", @"selectAll:", @"a" ] ]);
    BDMenu(edit, @"Find", @[
        @[ @"Find Panel...", @"performFindPanelAction:", @"f", @(NSFindPanelActionShowFindPanel) ],
        @[ @"Find Next", @"performFindPanelAction:", @"g", @(NSFindPanelActionNext) ],
        @[ @"Find Previous", @"performFindPanelAction:", @"d", @(NSFindPanelActionPrevious) ],
        @[ @"Enter Selection", @"performFindPanelAction:", @"e", @(NSFindPanelActionSetFindString) ],
        @[ @"Jump to Selection", @"jumpToSelection:", @"j" ], @[ @"Line Number...", @"goToLineNumber:", @"l" ],
        @[ @"Man Page", @"showManPage:", @"M" ] ]);
    BDMenu(edit, @"Undo", @[ @[ @"Undo", @"undoEdit:", @"z" ], @[ @"Redo", @"redoEdit:", @"Z" ] ]);
    BDMenu(edit, @"Indentation", @[
        @[ @"Indent", @"indentLines:", @"i" ], @[ @"Shift Left", @"shiftLeft:", @"[" ], @[ @"Shift Right", @"shiftRight:", @"]" ],
        @[ @"Compress Whitespace", @"compressWhitespace:", @"{" ], @[ @"Expand Message Expression", @"expandMessage:", @"}" ] ]);
    BDMenu(edit, @"Code", @[
        @[ @"Complete", @"completeCode:", @"'" ], @[ @"Open Definition", @"openDefinition:", @"G" ],
        @[ @"Comment", @"commentLines:", @"k" ], @[ @"Duplicate", @"duplicateLines:", @"K" ],
        @[ @"Move Up", @"moveLinesUp:", @"U" ], @[ @"Move Down", @"moveLinesDown:", @"J" ],
        @[ @"Next Problem", @"nextProblem:", @"." ], @[ @"Previous Problem", @"previousProblem:", @"," ],
        @[ @"Fix Problem", @"fixProblem:", @"=" ] ]);
    [edit addItemWithTitle:@"Spelling..." action:@selector(showGuessPanel:) keyEquivalent:@""];
    [edit addItemWithTitle:@"Check Spelling" action:@selector(checkSpelling:) keyEquivalent:@";"];

    // Fonts and styles are for the files of rich text.
    NSMenu *format = BDMenu(main, @"Format", @[]);
    NSMenu *font = BDMenu(format, @"Font", @[ @[ @"Font Panel...", @"orderFrontFontPanel:", @"t" ],
        @[ @"Bold", @"addFontTrait:", @"b", @(NSBoldFontMask) ], @[ @"Italic", @"addFontTrait:", @"", @(NSItalicFontMask) ],
        @[ @"Larger", @"modifyFont:", @"", @(NSSizeUpFontAction) ], @[ @"Smaller", @"modifyFont:", @"", @(NSSizeDownFontAction) ],
        @[ @"Underline", @"underline:", @"" ] ]);
    for (NSMenuItem *item in [font itemArray]) {
        if (!sel_isEqual([item action], @selector(underline:))) [item setTarget:[NSFontManager sharedFontManager]];
    }
    BDMenu(format, @"Text", @[ @[ @"Align Left", @"alignLeft:", @"" ], @[ @"Center", @"alignCenter:", @"" ],
        @[ @"Align Right", @"alignRight:", @"" ], @[ @"Show Ruler", @"toggleRuler:", @"" ] ]);
    [format addItemWithTitle:@"Make Rich Text" action:@selector(makeRichText:) keyEquivalent:@"R"];
    [format addItemWithTitle:@"Show All Characters" action:@selector(showAllCharacters:) keyEquivalent:@""];
    [format addItemWithTitle:@"Page Layout..." action:@selector(runPageLayout:) keyEquivalent:@"P"];

    NSMenu *tools = BDMenu(main, @"Tools", @[ @[ @"Hide Tool Bar", @"toggleToolBar:", @"" ],
        @[ @"Inspector...", @"showInspector:", @"" ], @[ @"Loaded Projects...", @"showLoadedProjects:", @"" ] ]);
    BDMenu(tools, @"Project Build", @[
        @[ @"Show Panel...", @"showBuildPanel:", @"" ], @[ @"Build", @"buildProject:", @"B" ],
        @[ @"Stop Build", @"stopBuild:", @"/" ], @[ @"Clean", @"cleanProject:", @"" ],
        @[ @"Next error", @"nextError:", @">" ], @[ @"Previous error", @"previousError:", @"<" ] ]);
    BDMenu(tools, @"Project Find", @[
        @[ @"Show Panel...", @"showFindPanel:", @"F" ], @[ @"Find References", @"findReferences:", @"0" ],
        @[ @"Find Definitions", @"findDefinitions:", @"9" ], @[ @"Find Text", @"findText:", @"8" ],
        @[ @"Find Regular Expr", @"findRegularExpression:", @"7" ], @[ @"Next match", @"nextMatch:", @":" ],
        @[ @"Previous match", @"previousMatch:", @"" ] ]);
    BDMenu(tools, @"Loaded Files", @[
        @[ @"Show Panel...", @"showLoadedFiles:", @"L" ], @[ @"Sort by Time Viewed", @"sortFilesByTime:", @"" ],
        @[ @"Sort by Name", @"sortFilesByName:", @"" ], @[ @"Next File", @"nextFile:", @"+" ],
        @[ @"Previous File", @"previousFile:", @"_" ] ]);
    BDMenu(tools, @"Launcher", @[
        @[ @"Show Panel...", @"showLauncher:", @"" ], @[ @"Run", @"runProgram:", @"" ], @[ @"Debug", @"debugProgram:", @"" ] ]);
    BDMenu(tools, @"Indexer", @[
        @[ @"Show Panel...", @"showIndexer:", @"" ], @[ @"Purge Indices", @"purgeIndices:", @"" ],
        @[ @"Index Project", @"indexProject:", @"I" ], @[ @"Index File", @"indexFile:", @"*" ] ]);
    NSMenu *windows = BDMenu(main, @"Windows", @[
        @[ @"Arrange in Front", @"arrangeInFront:", @"" ],
        @[ @"Miniaturize Window", @"performMiniaturize:", @"m" ], @[ @"Close Window", @"performClose:", @"w" ] ]);
    [main addItemWithTitle:@"Print..." action:@selector(print:) keyEquivalent:@"p"];
    NSMenu *services = BDMenu(main, @"Services", @[]);
    [main addItemWithTitle:@"Hide" action:@selector(hide:) keyEquivalent:@"h"];
    [main addItemWithTitle:@"Quit" action:@selector(terminate:) keyEquivalent:@"q"];

    _forwarded = [NSMutableSet set];
    [self _collectActionsOf:main];
    [NSApp setMainMenu:main];
    [NSApp setWindowsMenu:windows];
    [NSApp setServicesMenu:services];
}

// Those that the window of a project does.
- (void)_collectActionsOf:(NSMenu *)menu {
    for (NSMenuItem *item in [menu itemArray]) {
        if ([item submenu]) [self _collectActionsOf:[item submenu]];
        else if ([item action] && ![super respondsToSelector:[item action]] &&
                 [BDProjectWindow instancesRespondToSelector:[item action]]) {
            [_forwarded addObject:NSStringFromSelector([item action])];
        }
    }
}

// What the window of a project does comes here from the menu: a panel of the
// project may be the key window.
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    return [super methodSignatureForSelector:selector]
        ?: [BDProjectWindow instanceMethodSignatureForSelector:selector];
}

- (BOOL)respondsToSelector:(SEL)selector {
    if ([super respondsToSelector:selector]) return YES;
    return [_forwarded containsObject:NSStringFromSelector(selector)];
}

- (id)forwardingTargetForSelector:(SEL)selector { return [BDProjectWindow current]; }
- (void)forwardInvocation:(NSInvocation *)invocation {
    if ([BDProjectWindow current]) [invocation invokeWithTarget:[BDProjectWindow current]];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    SEL action = [item action];
    if (sel_isEqual(action, @selector(showAllCharacters:))) {
        [item setTitle:[BDEditor showsInvisibles] ? @"Hide Special Characters" : @"Show All Characters"];
    }
    if ([NSApp modalWindow]) return NO;
    if (sel_isEqual(action, @selector(openFile:))) return [BDProjectWindow current] != nil;
    if ([super respondsToSelector:action]) return YES;
    return [BDProjectWindow current] && [[BDProjectWindow current] validateMenuItem:item];
}

#pragma mark Application

- (void)showInfoPanel:(id)sender { [[BDInfoPanel sharedInfoPanel] show]; }
- (void)showPreferences:(id)sender { [BDPreferences showPanel]; }
- (void)takeCodeFont:(id)sender { [BDPreferences takeFontFrom:sender]; }
// NEXTSPACE's help panel reads Help/TableOfContents.rtf and the articles in
// Help/Tasks (made from HelpSource/help.txt by "gmake help").
- (void)showBuilderHelp:(id)sender { [[NXTHelpPanel sharedHelpPanel] makeKeyAndOrderFront:sender]; }

- (void)showAllCharacters:(id)sender {
    [BDEditor setShowsInvisibles:![BDEditor showsInvisibles]];
    for (NSWindow *window in [NSApp windows]) [[window contentView] setNeedsDisplay:YES];
}

- (void)showLoadedProjects:(id)sender {
    if (!_projectsPanel) {
        NSRect r = NSMakeRect(0, 0, 260, 160);
        _projectsPanel = [[NSPanel alloc] initWithContentRect:r
            styleMask:NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
              backing:NSBackingStoreBuffered defer:NO];
        [_projectsPanel setTitle:@"Loaded Projects"];
        [_projectsPanel setReleasedWhenClosed:NO];
        [_projectsPanel setHidesOnDeactivate:YES];
        [_projectsPanel setFloatingPanel:YES];
        NSScrollView *scroll;
        _projectsList = [BDNameList listInScrollView:&scroll frame:r];
        [scroll setBorderType:NSNoBorder];
        [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        __weak BDAppDelegate *weak = self;
        _projectsList.picked = ^(NSInteger index) { [weak _pickProject:index]; };
        [[_projectsPanel contentView] addSubview:scroll];
        [_projectsPanel center];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_listProjects)
            name:BDProjectWindowsDidChangeNotification object:nil];
    }
    [self _listProjects];
    [_projectsPanel makeKeyAndOrderFront:nil];
}

static NSArray<BDProjectWindow *> *BDSortedProjects(void) {
    return [[BDProjectWindow all] sortedArrayUsingComparator:^NSComparisonResult(BDProjectWindow *a, BDProjectWindow *b) {
        return [a.project.name caseInsensitiveCompare:b.project.name];
    }];
}

- (void)_listProjects {
    NSMutableArray *names = [NSMutableArray array], *images = [NSMutableArray array];
    NSInteger selected = -1;
    for (BDProjectWindow *window in BDSortedProjects()) {
        if (window == [BDProjectWindow current]) selected = [names count];
        [names addObject:[NSString stringWithFormat:@"%@ \u2014 %@", window.project.name,
            [[window.project.folder stringByDeletingLastPathComponent] stringByAbbreviatingWithTildeInPath]]];
        [images addObject:[NSImage imageNamed:@"NSApplicationIcon"]];
    }
    [_projectsList setNames:names images:images selected:selected];
}

- (void)_pickProject:(NSInteger)index { [[BDSortedProjects()[index] window] makeKeyAndOrderFront:nil]; }

- (BOOL)_openProjectAtPath:(NSString *)path {
    NSString *problem = nil;
    BDProject *project = [BDProject projectWithPath:path error:&problem];
    if (!project) {
        NXTRunAlertPanel(@"Open", @"%@", @"OK", nil, nil, problem);
        return NO;
    }
    [BDProjectWindow openProject:project];
    return YES;
}

// The project of a file: that of its folder or of one above it. Those of the
// subprojects are inside the folder of the main one, that is what is opened.
static NSString *BDProjectFolderOfFile(NSString *path) {
    NSString *found = nil, *folder = [path stringByDeletingLastPathComponent];
    for (; [folder length] > 1; folder = [folder stringByDeletingLastPathComponent]) {
        BOOL has = [[NSFileManager defaultManager]
            fileExistsAtPath:[folder stringByAppendingPathComponent:@"PB.project"]];
        if (has) found = folder;
        else if (found) break;
    }
    return found;
}

- (BOOL)application:(NSApplication *)application openFile:(NSString *)path {
    BOOL folder = NO;
    [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder];
    if (folder || [[path pathExtension] isEqualToString:@"project"]) return [self _openProjectAtPath:path];
    // From the Workspace there may be no project open.
    if (![BDProjectWindow current]) {
        NSString *project = BDProjectFolderOfFile(path);
        if (!project) {
            NXTRunAlertPanel(@"Open", @"%@ is not in a project. Open or make a project first.",
                             @"OK", nil, nil, [path lastPathComponent]);
            return NO;
        }
        if (![self _openProjectAtPath:project]) return NO;
    }
    [[BDProjectWindow current] showFileAtPath:path line:0 message:nil];
    return YES;
}

- (void)openProject:(id)sender {
    NXTOpenPanel *panel = [NXTOpenPanel openPanel];
    [panel setTitle:@"Open Project"];
    [panel setAllowsMultipleSelection:NO];
    [panel setCanChooseDirectories:NO];
    [panel setCanChooseFiles:YES];
    NSString *folder = [[NSUserDefaults standardUserDefaults] stringForKey:@"BDProjectsFolder"] ?: NSHomeDirectory();
    if ([panel runModalForDirectory:folder file:nil types:@[ @"project" ]] == NSOKButton) {
        [self _openProjectAtPath:[panel filename]];
    }
}

- (void)newProject:(id)sender {
    NSString *type = nil, *problem = nil;
    NSString *folder = [BDPanels askForNewProject:&type];
    if (!folder) return;
    BDProject *project = [BDProject createProjectAtPath:folder type:type error:&problem];
    if (project) [BDProjectWindow openProject:project];
    else NXTRunAlertPanel(@"New Project", @"%@", @"OK", nil, nil, problem);
}

- (void)openFile:(id)sender {
    NXTOpenPanel *panel = [NXTOpenPanel openPanel];
    [panel setTitle:@"Open"];
    [panel setAllowsMultipleSelection:NO];
    [panel setCanChooseDirectories:NO];
    [panel setCanChooseFiles:YES];
    if ([panel runModalForDirectory:[BDProjectWindow current].project.folder file:nil types:nil] == NSOKButton) {
        [self application:NSApp openFile:[panel filename]];
    }
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)application {
    for (BDProjectWindow *window in [BDProjectWindow all]) {
        if (![window saveModifiedFilesFor:@"close"]) return NSTerminateCancel;
    }
    for (BDProjectWindow *window in [BDProjectWindow all]) [window stopBuild:nil];
    return NSTerminateNow;
}

@end
