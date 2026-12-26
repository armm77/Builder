/*
   Project: Builder
   Module:  BDLoadedFilesPanel

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDLoadedFilesPanel.h"
#import "BDEditor.h"
#import "BDProjectWindow.h"
#import "BDResultsView.h"
#import "BDWidgets.h"

@implementation BDLoadedFilesPanel {
    BDNameList *_list;
    NSArray<BDEditor *> *_editors;
}

+ (NSString *)title { return @"Loaded Files"; }
+ (NSSize)size { return NSMakeSize(163, 225); }
+ (NSPoint)offset { return NSMakePoint(-108, 175); }
+ (BOOL)isResizable { return YES; }

- (void)makeContents:(NSView *)content {
    NSScrollView *scroll;
    _list = [BDNameList listInScrollView:&scroll frame:[content bounds]];
    [scroll setBorderType:NSNoBorder];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    __weak BDLoadedFilesPanel *weak = self;
    _list.picked = ^(NSInteger index) { [weak _pick:index]; };
    [content addSubview:scroll];
    [self reload];
}

- (void)windowDidResize:(NSNotification *)note { [self reload]; }

- (void)reload {
    _editors = [self.owner loadedEditors];
    NSMutableArray *names = [NSMutableArray array], *images = [NSMutableArray array];
    NSImage *none = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
    NSInteger selected = -1;
    for (BDEditor *editor in _editors) {
        if (editor == self.owner.editor) selected = [names count];
        [names addObject:[editor.path lastPathComponent]];
        [images addObject:[BDWidgets artworkNamed:editor.modified ? @"smallFileImageStale" : @"smallFileImageLoaded"] ?: none];
    }
    [_list setNames:names images:images selected:selected];
}

- (void)_pick:(NSInteger)index { [self.owner showFileAtPath:_editors[index].path line:0 message:nil]; }

@end
