/*
   Project: Builder
   Module:  BDBuildPanel

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDBuildPanel.h"
#import "BDProjectWindow.h"
#import "BDProject.h"
#import "BDResultsView.h"
#import "BDTaskWatch.h"
#import "BDWidgets.h"
#import <DesktopKit/NXTAlert.h>

// ── The panel ─────────────────────────────────────────────────────────────────

@implementation BDBuildPanel {
    __weak BDProjectWindow *_owner;
    NSPanel *_panel, *_options;
    NSButton *_buildButton, *_cleanButton;
    NSTextField *_target, *_status, *_count;
    BDResultsView *_list;
    NSTextView *_output;
    NSSplitView *_split;

    NSTextField *_arguments;
    NSPopUpButton *_targets;
    NSButton *_continue;

    NSTask *_task;
    NSFileHandle *_reader;
    NSMutableData *_pending;
    NSMutableArray<BDResult *> *_issues;
    NSMutableArray<NSString *> *_folders;    // where the build tool is
    NSUInteger _errors, _warnings;
    BOOL _cleaning, _stopped, _ended;
    NSInteger _selected;
}

- (instancetype)initWithProjectWindow:(BDProjectWindow *)owner {
    if ((self = [super init])) {
        _owner = owner;
        _issues = [NSMutableArray array];
        _selected = -1;
        [self _makeOptions];
        [self _makePanel];
        [self _showTarget];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_task terminate];
}

- (void)_makePanel {
    NSRect r = NSMakeRect(0, 0, 471, 284);
    _panel = [[NSPanel alloc] initWithContentRect:r
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
                                          backing:NSBackingStoreBuffered defer:NO];
    [_panel setTitle:[NSString stringWithFormat:@"%@ - Project Build", [_owner.project name]]];
    [_panel setReleasedWhenClosed:NO];
    [_panel setMinSize:NSMakeSize(380, 220)];
    [_panel setDelegate:self];
    [_panel setHidesOnDeactivate:YES];
    // Above the window of the project, that comes to the front with each error.
    [_panel setFloatingPanel:YES];
    NSRect main = [[_owner window] frame];
    [_panel setFrameTopLeftPoint:NSMakePoint(NSMinX(main) + 62, NSMaxY(main) - 83)];

    BDFlippedView *content = [[BDFlippedView alloc] initWithFrame:r];
    [_panel setContentView:content];

    _buildButton = [BDWidgets toolButtonWithImage:@"build" title:@"Build" target:self action:@selector(build:)];
    _cleanButton = [BDWidgets toolButtonWithImage:@"clean" title:@"Clean" target:self action:@selector(clean:)];
    NSButton *options = [BDWidgets toolButtonWithImage:@"options" title:@"Options" target:self
                                                action:@selector(showOptions:)];
    CGFloat x = 9;
    for (NSButton *button in @[ _buildButton, _cleanButton, options ]) {
        [button setFrameOrigin:NSMakePoint(x, 8)];
        [content addSubview:button];
        x += 41;
    }
    [content addSubview:[BDWidgets labelWithText:@"Target:" frame:NSMakeRect(143, 11, 46, 17)
                                       alignment:NSLeftTextAlignment]];
    [content addSubview:[BDWidgets labelWithText:@"Status:" frame:NSMakeRect(143, 31, 46, 17)
                                       alignment:NSLeftTextAlignment]];
    _target = [BDWidgets labelWithText:@"" frame:NSMakeRect(189, 11, 274, 17) alignment:NSLeftTextAlignment];
    _status = [BDWidgets labelWithText:@"" frame:NSMakeRect(189, 31, 274, 17) alignment:NSLeftTextAlignment];
    _count = [BDWidgets labelWithText:@"" frame:NSMakeRect(6, 49, 300, 15) alignment:NSLeftTextAlignment];
    [_count setFont:[NSFont systemFontOfSize:10]];
    [_count setTextColor:[NSColor colorWithCalibratedRed:0.45 green:0.1 blue:0.05 alpha:1]];
    for (NSTextField *label in @[ _target, _status ]) [label setAutoresizingMask:NSViewWidthSizable];
    for (NSTextField *label in @[ _target, _status, _count ]) [content addSubview:label];

    _split = [[NSSplitView alloc] initWithFrame:NSMakeRect(8, 66, 455, 211)];
    [_split setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [_split setVertical:NO];
    [_split setDelegate:self];

    NSScrollView *top;
    _list = [BDResultsView viewInScrollView:&top frame:NSMakeRect(0, 0, 455, 120) color:[BDWidgets sandColor]];
    _list.results = _issues;
    __weak BDBuildPanel *weak = self;
    _list.picked = ^(NSInteger index) { [weak _pick:index]; };

    NSScrollView *bottom = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 455, 80)];
    [bottom setHasVerticalScroller:YES];
    [bottom setBorderType:NSBezelBorder];
    NSSize size = [bottom contentSize];
    _output = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    [_output setUsesFindPanel:YES];
    [_output setMinSize:NSMakeSize(0, 0)];
    [_output setMaxSize:NSMakeSize(1e7, 1e7)];
    [_output setVerticallyResizable:YES];
    [_output setHorizontallyResizable:NO];
    [_output setAutoresizingMask:NSViewWidthSizable];
    [[_output textContainer] setWidthTracksTextView:YES];
    [_output setEditable:NO];
    [_output setRichText:NO];
    [_output setFont:[NSFont systemFontOfSize:12]];
    [_output setBackgroundColor:[NSColor lightGrayColor]];
    [bottom setDocumentView:_output];
    [_split addSubview:top];
    [_split addSubview:bottom];
    [_split adjustSubviews];
    [content addSubview:_split];
    [_list reload];
}

- (CGFloat)splitView:(NSSplitView *)view constrainMinCoordinate:(CGFloat)min ofSubviewAt:(NSInteger)index { return 40; }
- (CGFloat)splitView:(NSSplitView *)view constrainMaxCoordinate:(CGFloat)max ofSubviewAt:(NSInteger)index { return max - 20; }

- (void)windowDidResize:(NSNotification *)note { [_list reload]; }

- (void)_makeOptions {
    NSRect r = NSMakeRect(0, 0, 306, 118);
    _options = [[NSPanel alloc] initWithContentRect:r styleMask:NSTitledWindowMask | NSClosableWindowMask
                                            backing:NSBackingStoreBuffered defer:NO];
    [_options setTitle:@"Build Options"];
    [_options setReleasedWhenClosed:NO];
    [_options setHidesOnDeactivate:YES];
    [_options setFloatingPanel:YES];
    BDFlippedView *content = [[BDFlippedView alloc] initWithFrame:r];
    [_options setContentView:content];
    [content addSubview:[BDWidgets labelWithText:@"Arguments:" frame:NSMakeRect(4, 13, 70, 17)
                                       alignment:NSRightTextAlignment]];
    [content addSubview:[BDWidgets labelWithText:@"Target:" frame:NSMakeRect(4, 43, 70, 17)
                                       alignment:NSRightTextAlignment]];
    _arguments = [[NSTextField alloc] initWithFrame:NSMakeRect(76, 11, 221, 21)];
    [_arguments setTarget:self];
    [_arguments setAction:@selector(_optionsChanged:)];
    [_arguments setDelegate:(id)self];
    [content addSubview:_arguments];
    _targets = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(76, 41, 221, 20) pullsDown:NO];
    [_targets addItemsWithTitles:@[ @"all", @"debug", @"install" ]];
    [_targets setTarget:self];
    [_targets setAction:@selector(_optionsChanged:)];
    [content addSubview:_targets];
    _continue = [[NSButton alloc] initWithFrame:NSMakeRect(76, 74, 221, 18)];
    [_continue setButtonType:NSSwitchButton];
    [_continue setTitle:@"Continue after error"];
    [_continue setTarget:self];
    [_continue setAction:@selector(_optionsChanged:)];
    [content addSubview:_continue];

    NSDictionary *saved = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"BDBuildOptions"][_owner.project.folder];
    [_arguments setStringValue:saved[@"arguments"] ?: @""];
    [_targets selectItemWithTitle:saved[@"target"] ?: @"all"];
    if ([_targets indexOfSelectedItem] < 0) [_targets selectItemAtIndex:0];
    [_continue setState:[saved[@"continue"] boolValue] ? NSOnState : NSOffState];
}

- (void)controlTextDidChange:(NSNotification *)note { [self _optionsChanged:nil]; }

- (void)_optionsChanged:(id)sender {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *all = [([defaults dictionaryForKey:@"BDBuildOptions"] ?: @{}) mutableCopy];
    all[_owner.project.folder] = @{ @"arguments" : [_arguments stringValue],
                                    @"target" : [_targets titleOfSelectedItem],
                                    @"continue" : [_continue state] == NSOnState ? @"YES" : @"NO" };
    [defaults setObject:all forKey:@"BDBuildOptions"];
    [self _showTarget];
}

- (void)_showTarget {
    [_target setStringValue:[NSString stringWithFormat:@"%@ with args '%@'", [_targets titleOfSelectedItem],
                                                       [_arguments stringValue]]];
}

- (void)showOptions:(id)sender {
    NSRect r = [_panel frame];
    if (![_options isVisible]) [_options setFrameTopLeftPoint:NSMakePoint(NSMidX(r), NSMaxY(r) + 36)];
    [_options makeKeyAndOrderFront:nil];
}

- (void)show { [_panel makeKeyAndOrderFront:nil]; }

- (void)close {
    [self stop:nil];
    [_options orderOut:nil];
    [_panel orderOut:nil];
}

#pragma mark Building

- (BOOL)building { return _task != nil; }
- (BOOL)hasIssues { return [_issues count] > 0; }

- (void)build:(id)sender {
    if (_task) {
        [self stop:sender];
        return;
    }
    if (![_owner saveModifiedFilesFor:@"build"]) return;
    [self show];
    NSMutableArray *arguments = [NSMutableArray array];
    NSString *target = [_targets titleOfSelectedItem];
    if ([target isEqualToString:@"debug"]) [arguments addObject:@"debug=yes"];
    else [arguments addObject:target];
    if ([_continue state] == NSOnState) [arguments addObject:@"-k"];
    for (NSString *word in [[_arguments stringValue] componentsSeparatedByCharactersInSet:
             [NSCharacterSet whitespaceCharacterSet]]) {
        if ([word length]) [arguments addObject:word];
    }
    _cleaning = NO;
    [self _run:arguments];
}

- (void)clean:(id)sender {
    if (_task) return;
    [self show];
    if (NXTRunAlertPanel(@"Clean", @"Do you really want to remove all that was built of %@?",
                         @"Clean", @"Cancel", nil, [_owner.project name]) != NSAlertDefaultReturn) return;
    _cleaning = YES;
    [self _run:@[ @"clean" ]];
}

- (void)stop:(id)sender {
    if (!_task) return;
    _stopped = YES;
    [_task terminate];
}

- (void)_run:(NSArray *)arguments {
    BDProject *project = _owner.project;
    [project updateMakefiles];
    NSFileManager *manager = [NSFileManager defaultManager];
    NSMutableDictionary *environment = [[[NSProcessInfo processInfo] environment] mutableCopy];
    for (NSString *folder in @[ @"/Developer/Makefiles", @"/usr/NextSpace/Makefiles", @"/usr/local/NextSpace/Makefiles" ]) {
        if ([environment[@"GNUSTEP_MAKEFILES"] length]) break;
        if ([manager fileExistsAtPath:[folder stringByAppendingPathComponent:@"common.make"]]) {
            environment[@"GNUSTEP_MAKEFILES"] = folder;
        }
    }
    // The messages of the compiler are read: without colours, and in English.
    environment[@"LC_ALL"] = @"C";
    environment[@"TERM"] = @"dumb";

    NSString *tool = [project buildTool];
    if (![tool isAbsolutePath]) {
        NSString *found = nil;
        NSString *path = [environment[@"PATH"] ?: @"" stringByAppendingString:@":/usr/local/bin:/usr/bin:/bin"];
        NSArray *names = @[ tool ];
#ifdef __linux__
        // There make is GNU make, and gmake may not be installed.
        if ([tool isEqualToString:@"gmake"]) names = @[ tool, @"make" ];
#endif
        for (NSString *name in names) {
            for (NSString *folder in [path componentsSeparatedByString:@":"]) {
                NSString *candidate = [folder stringByAppendingPathComponent:name];
                if (!found && [folder length] && [manager isExecutableFileAtPath:candidate]) found = candidate;
            }
        }
        tool = found ?: tool;
    }
    if (![manager isExecutableFileAtPath:tool]) {
        NXTRunAlertPanel(@"Build", @"The build tool %@ was not found.", @"OK", nil, nil, tool);
        return;
    }

    [_issues removeAllObjects];
    _errors = _warnings = 0;
    _selected = _list.selected = -1;
    _pending = [NSMutableData data];
    _folders = [NSMutableArray arrayWithObject:project.folder];
    _stopped = _ended = NO;
    [_output setString:@""];
    [_count setStringValue:@""];
    [_list reload];

    NSPipe *pipe = [NSPipe pipe];
    _task = [[NSTask alloc] init];
    [_task setLaunchPath:tool];
    [_task setArguments:arguments];
    [_task setCurrentDirectoryPath:project.folder];
    [_task setEnvironment:environment];
    [_task setStandardOutput:pipe];
    [_task setStandardError:pipe];
    [_task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
    _reader = [pipe fileHandleForReading];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(_read:) name:NSFileHandleReadCompletionNotification object:_reader];
    [nc addObserver:self selector:@selector(_ended:) name:NSTaskDidTerminateNotification object:_task];
    [self _append:[NSString stringWithFormat:@"%@ %@\n", [tool lastPathComponent],
                                             [arguments componentsJoinedByString:@" "]]];
    [_status setStringValue:[NSString stringWithFormat:@"%@ - %@", [project productName],
                                                       _cleaning ? @"Cleaning..." : @"Building..."]];
    @try {
        [_task launch];
        BDWatchTask(_task);
    } @catch (NSException *exception) {
        [nc removeObserver:self name:nil object:_reader];
        [nc removeObserver:self name:nil object:_task];
        _task = nil;
        _reader = nil;
        [_status setStringValue:@"The build tool could not be run."];
        return;
    }
    [[pipe fileHandleForWriting] closeFile];
    [_buildButton setImage:[BDWidgets artworkNamed:@"stopSign"]];
    [_buildButton setToolTip:@"Stop"];
    [_cleanButton setEnabled:NO];
    [_reader readInBackgroundAndNotify];
}

- (void)_append:(NSString *)text {
    NSTextStorage *storage = [_output textStorage];
    NSRect visible = [_output visibleRect];
    BOOL atEnd = NSMaxY(visible) >= NSMaxY([_output bounds]) - 30;
    [storage appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:
        @{ NSFontAttributeName : [NSFont systemFontOfSize:12] }]];
    if (atEnd) [_output scrollRangeToVisible:NSMakeRange([storage length], 0)];
}

- (void)_read:(NSNotification *)note {
    if ([note object] != _reader) return;
    NSData *data = [note userInfo][NSFileHandleNotificationDataItem];
    if (![data length]) {
        // The end of the output.
        [[NSNotificationCenter defaultCenter] removeObserver:self name:NSFileHandleReadCompletionNotification
                                                      object:_reader];
        _reader = nil;
        if ([_pending length]) [self _takeLines:YES];
        if (_ended) [self _finish];
        return;
    }
    [_pending appendData:data];
    [self _takeLines:NO];
    [_reader readInBackgroundAndNotify];
}

- (void)_takeLines:(BOOL)all {
    NSUInteger end = [_pending length];
    const char *bytes = [_pending bytes];
    if (!all) while (end > 0 && bytes[end - 1] != '\n') end--;
    if (!end) return;
    NSData *whole = [_pending subdataWithRange:NSMakeRange(0, end)];
    [_pending replaceBytesInRange:NSMakeRange(0, end) withBytes:NULL length:0];
    NSString *text = [[NSString alloc] initWithData:whole encoding:NSUTF8StringEncoding]
        ?: [[NSString alloc] initWithData:whole encoding:NSISOLatin1StringEncoding];
    [self _append:text];
    NSUInteger before = [_issues count];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) [self _takeLine:line];
    if ([_issues count] != before) {
        [self _showCount];
        [_list reload];
    }
}

- (void)_takeLine:(NSString *)line {
    if (![line length]) return;
    // The build tool goes to another folder and comes back.
    NSRange r = [line rangeOfString:@": Entering directory "];
    if (r.length) {
        [_folders addObject:[[line substringFromIndex:NSMaxRange(r)] stringByTrimmingCharactersInSet:
            [NSCharacterSet characterSetWithCharactersInString:@"'`\""]]];
        return;
    }
    if ([line rangeOfString:@": Leaving directory "].length) {
        if ([_folders count] > 1) [_folders removeLastObject];
        return;
    }
    // file:line:column: error: message
    BDResult *issue = nil;
    for (NSString *kind in @[ @": fatal error: ", @": error: ", @": warning: " ]) {
        r = [line rangeOfString:kind];
        if (!r.length) continue;
        issue = [[BDResult alloc] init];
        issue.kind = [kind isEqualToString:@": warning: "] ? BDResultWarning : BDResultError;
        issue.message = [line substringFromIndex:NSMaxRange(r)];
        NSMutableArray *place = [[[line substringToIndex:r.location] componentsSeparatedByString:@":"] mutableCopy];
        NSMutableArray *numbers = [NSMutableArray array];
        while ([place count] > 1 && [[place lastObject] intValue] > 0 && [numbers count] < 2) {
            [numbers insertObject:[place lastObject] atIndex:0];
            [place removeLastObject];
        }
        if ([numbers count]) {
            NSString *file = [place componentsJoinedByString:@":"];
            if (![file isAbsolutePath]) file = [[_folders lastObject] stringByAppendingPathComponent:file];
            issue.file = [file stringByStandardizingPath];
            issue.line = [numbers[0] integerValue];
        }
        break;
    }
    // The makefile itself: "GNUmakefile:12: *** missing separator.  Stop."
    if (!issue && (r = [line rangeOfString:@": *** "]).length && [line rangeOfString:@"Error"].length == 0) {
        issue = [[BDResult alloc] init];
        issue.message = [line substringFromIndex:NSMaxRange(r)];
        NSArray *place = [[line substringToIndex:r.location] componentsSeparatedByString:@":"];
        if ([place count] == 2 && [place[1] intValue] > 0) {
            issue.file = [place[0] isAbsolutePath] ? place[0] : [[_folders lastObject] stringByAppendingPathComponent:place[0]];
            issue.line = [place[1] integerValue];
        }
    }
    if (!issue) return;
    for (BDResult *other in _issues) {    // a header is read more than once
        if (issue.file && other.line == issue.line && [other.file isEqualToString:issue.file] &&
            [other.message isEqualToString:issue.message]) return;
    }
    // Together with those of the same file.
    NSUInteger at = [_issues count];
    for (NSUInteger i = 0; i < [_issues count]; i++) {
        if (issue.file && [_issues[i].file isEqualToString:issue.file]) at = i + 1;
    }
    [_issues insertObject:issue atIndex:at];
    if (issue.kind == BDResultWarning) _warnings++;
    else _errors++;
}

static NSString *BDCounted(NSUInteger n, NSString *what) {
    return [NSString stringWithFormat:@"%lu %@%@", (unsigned long)n, what, n == 1 ? @"" : @"s"];
}

- (NSString *)_counts {
    NSMutableArray *parts = [NSMutableArray array];
    if (_errors) [parts addObject:BDCounted(_errors, @"error")];
    if (_warnings) [parts addObject:BDCounted(_warnings, @"warning")];
    return [parts componentsJoinedByString:@", "];
}

- (void)_showCount { [_count setStringValue:[self _counts]]; }

- (void)_ended:(NSNotification *)note {
    if ([note object] != _task) return;
    _ended = YES;
    // What was left running may hold the pipe: it is not waited for.
    if (!_reader || _stopped) [self _finish];
    else [self performSelector:@selector(_finish) withObject:nil afterDelay:2];
}

- (void)_finish {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_finish) object:nil];
    if (!_task) return;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    if (_reader) [nc removeObserver:self name:NSFileHandleReadCompletionNotification object:_reader];
    [nc removeObserver:self name:NSTaskDidTerminateNotification object:_task];
    int result = [_task terminationStatus];
    _reader = nil;
    _task = nil;
    [_buildButton setImage:[BDWidgets artworkNamed:@"build"]];
    [_buildButton setToolTip:@"Build"];
    [_cleanButton setEnabled:YES];
    NSString *what = _cleaning ? @"Clean" : @"Build";
    NSString *counts = [self _counts];
    NSString *end = _stopped ? @"stopped" : result ? @"failed" : @"succeeded";
    [_status setStringValue:[NSString stringWithFormat:@"%@ - %@ %@%@", [_owner.project productName], what, end,
        [counts length] && !_stopped ? [NSString stringWithFormat:@" (%@)", counts] : @""]];
    if (!_stopped && result) NSBeep();
}

#pragma mark Issues

- (void)_pick:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_issues count]) return;
    _selected = _list.selected = index;
    BDResult *issue = _issues[index];
    if (!issue.file) return;
    [_owner showFileAtPath:issue.file line:issue.line message:
        [NSString stringWithFormat:@"%@: %@", issue.kind == BDResultWarning ? @"Warning" : @"Error", issue.message]];
}

- (void)goToIssue:(NSInteger)step {
    NSInteger next = _selected < 0 ? (step > 0 ? 0 : (NSInteger)[_issues count] - 1) : _selected + step;
    if (next < 0 || next >= (NSInteger)[_issues count]) NSBeep();
    else [self _pick:next];
}

@end
