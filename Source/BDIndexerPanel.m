/*
   Project: Builder
   Module:  BDIndexerPanel

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDIndexerPanel.h"
#import "BDEditor.h"
#import "BDIndex.h"
#import "BDPreferences.h"
#import "BDProject.h"
#import "BDProjectWindow.h"
#import "BDResultsView.h"
#import "BDWidgets.h"

@implementation BDIndexerPanel {
    NSTextField *_target, *_status;
    BDResultsView *_list;
    NSArray<NSString *> *_files;
}

+ (NSString *)title { return @"Project Indexer"; }
+ (NSSize)size { return NSMakeSize(336, 178); }
+ (NSPoint)offset { return NSMakePoint(143, 499); }
+ (BOOL)isResizable { return YES; }

- (void)makeContents:(NSView *)content {
    CGFloat x = 8;
    for (NSArray *tool in @[ @[ @"indexProject", @"Index Project", @"indexProject:" ],
                             @[ @"indexFile", @"Index File", @"indexFile:" ], @[ @"purge", @"Purge Indices", @"purge:" ] ]) {
        NSButton *button = [BDWidgets toolButtonWithImage:tool[0] title:tool[1] target:self
                                                   action:NSSelectorFromString(tool[2])];
        [button setFrameOrigin:NSMakePoint(x, 8)];
        [content addSubview:button];
        x += 41;
    }
    [content addSubview:[BDWidgets labelWithText:@"Target:" frame:NSMakeRect(146, 11, 46, 17) alignment:NSLeftTextAlignment]];
    [content addSubview:[BDWidgets labelWithText:@"Status:" frame:NSMakeRect(146, 29, 46, 17) alignment:NSLeftTextAlignment]];
    _target = [BDWidgets labelWithText:@"" frame:NSMakeRect(192, 11, 138, 17) alignment:NSLeftTextAlignment];
    _status = [BDWidgets labelWithText:@"" frame:NSMakeRect(192, 29, 138, 17) alignment:NSLeftTextAlignment];
    for (NSTextField *label in @[ _target, _status ]) {
        [label setAutoresizingMask:NSViewWidthSizable];
        [content addSubview:label];
    }
    NSScrollView *scroll;
    _list = [BDResultsView viewInScrollView:&scroll frame:NSMakeRect(8, 68, 320, 102) color:[BDWidgets sandColor]];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    __weak BDIndexerPanel *weak = self;
    _list.picked = ^(NSInteger index) { [weak _pick:index]; };
    [content addSubview:scroll];
    [self _reload];
}

- (void)windowDidResize:(NSNotification *)note { [_list reload]; }

- (void)_reload {
    BDIndex *index = self.owner.index;
    NSMutableArray *rows = [NSMutableArray array];
    NSUInteger symbols = 0;
    _files = index.files;
    for (NSString *path in _files) {
        BDResult *row = [[BDResult alloc] init];
        NSUInteger count = [index countInFile:path];
        symbols += count;
        row.kind = BDResultMatch;
        row.message = [NSString stringWithFormat:@"%@: %lu symbol%@", [path lastPathComponent], (unsigned long)count,
                                                 count == 1 ? @"" : @"s"];
        [rows addObject:row];
    }
    _list.results = rows;
    [_list reload];
    if (!index.busy) {
        [_status setStringValue:[_files count] ? [NSString stringWithFormat:@"%lu symbols", (unsigned long)symbols] : @"Empty"];
    }
}

- (void)_pick:(NSInteger)row {
    _list.selected = row;
    [self.owner showFileAtPath:_files[row] line:0 message:nil];
}

- (void)indexProject:(id)sender {
    BDProjectWindow *owner = self.owner;
    BDProject *top = owner.selectedProject;
    NSMutableArray *paths = [NSMutableArray array];
    NSMutableDictionary *texts = [NSMutableDictionary dictionary];
    for (BDProject *project in top.family) {
        for (NSString *category in @[ @"CLASSES", @"H_FILES", @"OTHER_LINKED" ]) {
            for (NSString *file in [project filesInCategory:category]) [paths addObject:[project pathOfFile:file]];
        }
    }
    for (BDEditor *editor in owner.loadedEditors) if (editor.modified) texts[editor.path] = [editor.text copy];
    [_target setStringValue:top.name];
    [_status setStringValue:@"Indexing..."];
    __weak BDIndexerPanel *weak = self;
    NSString *done = [NSString stringWithFormat:@"Done indexing project %@", top.name];
    [owner.index indexFiles:paths texts:texts done:^{
        [weak _reload];
        [weak.owner say:done];
    }];
    if ([BDPreferences indexesHeaders]) [[BDIndex systemIndex] indexSystemHeaders];
}

- (void)indexFile:(id)sender {
    BDEditor *editor = self.owner.editor;
    if (!editor || ![BDSource isSourceFile:editor.path]) {
        NSBeep();
        return;
    }
    [self.owner.index indexText:editor.text ofFile:editor.path];
    [_target setStringValue:[editor.path lastPathComponent]];
    [self _reload];
    [_status setStringValue:[NSString stringWithFormat:@"%lu symbols", (unsigned long)[self.owner.index countInFile:editor.path]]];
}

- (void)purge:(id)sender {
    [self.owner.index purge];
    [_target setStringValue:self.owner.project.name];
    [self _reload];
}

@end
