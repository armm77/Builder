/*
   Project: Builder
   Module:  BDLaunchPanel

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDLaunchPanel.h"
#import "BDBreakpoints.h"
#import "BDConsole.h"
#import "BDDebugger.h"
#import "BDEditor.h"
#import "BDLaunchOptions.h"
#import "BDProject.h"
#import "BDProjectWindow.h"
#import "BDTaskInspector.h"
#import "BDTaskWatch.h"
#import "BDTerminal.h"
#import "BDWidgets.h"
#import <DesktopKit/NXTAlert.h>
#include <signal.h>

@implementation BDLaunchPanel {
    BDConsole *_console;
    NSMutableDictionary<NSString *, NSButton *> *_buttons;
    BDLaunchOptions *_options;
    BDTaskInspector *_inspector;

    NSTask *_task;
    BDTerminal *_terminal;    // that of the program
    NSString *_name;
    BOOL _asked;    // to end
    BDDebugger *_debugger;
}

+ (NSString *)title { return @"Launch"; }
+ (NSSize)size { return NSMakeSize(476, 265); }
+ (NSPoint)offset { return NSMakePoint(347, 441); }
+ (BOOL)isResizable { return YES; }

- (void)makeContents:(NSView *)content {
    [self.panel setMinSize:NSMakeSize(476, 180)];
    _buttons = [NSMutableDictionary dictionary];
    CGFloat x = 8;
    for (NSArray *tool in @[ @[ @"run", @"Run", @"run:" ], @[ @"debugOff", @"Debug", @"debug:" ],
                             @[ @"processes", @"Task Inspector", @"showInspector:" ], @[ @"options", @"Options", @"showOptions:" ],
                             @[], @[ @"play", @"Run in Debugger", @"_play:" ], @[ @"continue", @"Continue", @"_continue:" ],
                             @[ @"stepOver", @"Step Over", @"_stepOver:" ], @[ @"stepInto", @"Step Into", @"_stepInto:" ],
                             @[ @"print", @"Print Value", @"_print:" ], @[ @"printStar", @"Print Contents of Pointer", @"_printStar:" ],
                             @[ @"printObject", @"Print Object", @"_printObject:" ] ]) {
        if (![tool count]) {
            x += 7;
            continue;
        }
        NSButton *button = [BDWidgets toolButtonWithImage:tool[0] title:tool[1] target:self action:NSSelectorFromString(tool[2])];
        if ([tool[0] isEqualToString:@"play"]) {
            [button setImage:[self _arrow]];
            [button setImagePosition:NSImageOnly];
        }
        [button setFrameOrigin:NSMakePoint(x, 8)];
        [content addSubview:button];
        _buttons[tool[0]] = button;
        x += 41;
    }
    NSScrollView *scroll;
    _console = [BDConsole consoleInScrollView:&scroll frame:NSMakeRect(8, 65, 460, 192)];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [content addSubview:scroll];
    __weak BDLaunchPanel *weak = self;
    _console.typed = ^(NSString *line) { [weak _typed:line]; };
    [self _show];
}

// The only one of the bar that has no drawing.
- (NSImage *)_arrow {
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(37, 37)];
    [image lockFocus];
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint:NSMakePoint(13, 27.5)];
    [path lineToPoint:NSMakePoint(13, 9.5)];
    [path lineToPoint:NSMakePoint(26, 18.5)];
    [path closePath];
    [[NSColor colorWithCalibratedRed:0.45 green:0.48 blue:0.68 alpha:1] set];
    [path fill];
    [[NSColor blackColor] set];
    [path stroke];
    [image unlockFocus];
    return image;
}

- (BDLaunchOptions *)_options {
    if (!_options) {
        _options = [[BDLaunchOptions alloc] initWithProjectWindow:self.owner];
        __weak BDLaunchPanel *weak = self;
        _options.changed = ^{ [weak _show]; };
    }
    return _options;
}

- (void)showOptions:(id)sender { [[self _options] show]; }

- (void)showInspector:(id)sender {
    if (!_inspector) {
        _inspector = [[BDTaskInspector alloc] initWithProjectWindow:self.owner];
        __weak BDLaunchPanel *weak = self;
        _inspector.picked = ^(BDFrame *frame) { [weak _pick:frame]; };
    }
    [self _show];
    [_inspector show];
}

- (void)show {
    [self _show];
    [super show];
}

// The window of the project closes.
- (void)close {
    _asked = YES;
    if (_task) kill([_task processIdentifier], SIGTERM);
    [self _endDebugger];
    [_options close];
    [_inspector close];
    [super close];
}

- (BOOL)running { return _task || _debugger; }

- (NSString *)_nameOf:(NSString *)path {
    NSString *folder = [[path stringByDeletingLastPathComponent] lastPathComponent];
    return [[folder pathExtension] length] && [[folder stringByDeletingPathExtension] isEqualToString:[path lastPathComponent]]
        ? folder : [path lastPathComponent];
}

#pragma mark What is shown

- (void)_show {
    NSString *path = [self _options].executable;
    BDDebuggerState state = _debugger ? _debugger.state : BDDebuggerEnded;
    NSString *title = [self.owner.project.name stringByAppendingString:@" - Launch"];
    if (path) title = [title stringByAppendingFormat:@" - '%@'", self.running ? _name : [self _nameOf:path]];
    [self.panel setTitle:title];

    BOOL stopped = state == BDDebuggerStopped, running = state == BDDebuggerRunning;
    BOOL (^able)(NSString *) = ^BOOL(NSString *tool) {
        if ([tool isEqualToString:@"run"]) return path && !self->_debugger;
        if ([tool isEqualToString:@"debugOff"]) return path && !self->_task;
        if ([tool isEqualToString:@"options"]) return YES;
        if ([tool isEqualToString:@"processes"]) return self->_debugger != nil;
        if ([tool isEqualToString:@"play"]) return state == BDDebuggerIdle;
        if ([tool isEqualToString:@"continue"]) return stopped || running;
        return stopped;
    };
    for (NSString *tool in _buttons) [_buttons[tool] setEnabled:able(tool)];
    NSArray *images = @[ @[ @"run", _task ? @"stop" : @"run", _task ? @"Stop" : @"Run" ],
                         @[ @"debugOff", _debugger ? @"debug" : @"debugOff", _debugger ? @"End Debugging" : @"Debug" ],
                         @[ @"continue", running ? @"continuePause" : @"continue", running ? @"Pause" : @"Continue" ] ];
    for (NSArray *each in images) {
        NSImage *image = [BDWidgets artworkNamed:each[1]];
        if (image) [_buttons[each[0]] setImage:image];
        else [_buttons[each[0]] setTitle:each[2]];
        [_buttons[each[0]] setToolTip:each[2]];
    }

    NSString *status = state == BDDebuggerEnded ? @"Not running" : state == BDDebuggerIdle ? @"Ready to run"
        : running ? @"Running" : _debugger.reason ?: @"Stopped";
    [_inspector setStatus:status stack:_debugger.stack ?: @[] selected:_debugger.selectedFrame];
}

#pragma mark Running

- (NSDictionary *)_environment {
    NSMutableDictionary *environment = [[[NSProcessInfo processInfo] environment] mutableCopy];
    // The frameworks and libraries of the subprojects are not installed.
    NSMutableArray *folders = [NSMutableArray array];
    for (BDProject *project in self.owner.project.family) if (project.libraryFolder) [folders addObject:project.libraryFolder];
    if ([environment[@"LD_LIBRARY_PATH"] length]) [folders addObject:environment[@"LD_LIBRARY_PATH"]];
    if ([folders count]) environment[@"LD_LIBRARY_PATH"] = [folders componentsJoinedByString:@":"];
    [environment addEntriesFromDictionary:[self _options].environment];
    return environment;
}

- (NSString *)_programFor:(NSString *)title {
    NSString *path = [self _options].executable;
    if (!path) {
        NXTRunAlertPanel(title, @"%@ does not make a program. Add one in the Launch Options panel.", @"OK", nil, nil,
                         self.owner.project.name);
        return nil;
    }
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
        if (NXTRunAlertPanel(title, @"%@ has not been built.", @"Build", @"Cancel", nil,
                             [self _nameOf:path]) == NSAlertDefaultReturn) [self.owner buildProject:nil];
        return nil;
    }
    _name = [self _nameOf:path];
    return path;
}

- (void)run:(id)sender {
    if (_task) {
        // The second time, by force.
        kill([_task processIdentifier], _asked ? SIGKILL : SIGTERM);
        _asked = YES;
        return;
    }
    if (_debugger) return;
    NSString *path = [self _programFor:@"Run"];
    if (!path) return;
    [self show];

    _terminal = [BDTerminal terminal];
    if (!_terminal) {
        NXTRunAlertPanel(@"Run", @"There is no terminal for the program.", @"OK", nil, nil);
        return;
    }
    __weak BDLaunchPanel *weak = self;
    _terminal.written = ^(NSString *text) { [weak _write:text]; };
    _task = [[NSTask alloc] init];
    [_task setLaunchPath:path];
    [_task setArguments:[self _options].arguments];
    [_task setCurrentDirectoryPath:self.owner.project.folder];
    [_task setEnvironment:[self _environment]];
    [_task setStandardInput:_terminal.side];
    [_task setStandardOutput:_terminal.side];
    [_task setStandardError:_terminal.side];
    _asked = NO;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(_ended:) name:NSTaskDidTerminateNotification object:_task];
    [_console clear];
    @try {
        [_task launch];
        BDWatchTask(_task);
    } @catch (NSException *exception) {
        [nc removeObserver:self];
        _task = nil;
        _terminal = nil;
        [_console append:[NSString stringWithFormat:@"%@ could not be run: %@\n", _name, [exception reason]]];
    }
    [self _show];
    [self.panel makeFirstResponder:_console];
}

- (void)_write:(NSString *)text { [_console append:text]; }

- (void)_ended:(NSNotification *)note {
    if ([note object] != _task) return;
    // What it wrote last may not have been read yet.
    [self performSelector:@selector(_finish) withObject:nil afterDelay:0.3];
}

- (void)_finish {
    if (!_task) return;
    [[NSNotificationCenter defaultCenter] removeObserver:self name:NSTaskDidTerminateNotification object:_task];
    int status = [_task terminationStatus];
    BOOL bySignal = [_task terminationReason] == NSTaskTerminationReasonUncaughtSignal;
    [_console append:_asked ? [NSString stringWithFormat:@"\n%@ was stopped.\n", _name]
        : bySignal ? [NSString stringWithFormat:@"\n%@ ended by signal %d (%s).\n", _name, status, strsignal(status)]
        : [NSString stringWithFormat:@"\n%@ exited with status %d.\n", _name, status]];
    _task = nil;
    _terminal = nil;
    [self _show];
}

- (void)_typed:(NSString *)line {
    if (_debugger) {
        [_debugger type:line];
    } else if (_task) {
        [_terminal type:line];
    }
}

#pragma mark Debugging

- (void)debug:(id)sender {
    if (_task) return;
    if (_debugger) {
        [self _endDebugger];
        return;
    }
    if (![BDDebugger path]) {
        NXTRunAlertPanel(@"Debug", @"The debugger lldb was not found.", @"OK", nil, nil);
        return;
    }
    NSString *path = [self _programFor:@"Debug"];
    if (!path) return;
    [self show];
    [_console clear];
    BDBreakpoints *breakpoints = self.owner.breakpoints;
    BDDebugger *debugger = [[BDDebugger alloc] initWithProgram:path arguments:[self _options].arguments
        folder:self.owner.project.folder environment:[self _environment] breakpoints:breakpoints.all];
    __weak BDLaunchPanel *weak = self;
    __weak BDDebugger *same = debugger;
    debugger.written = ^(NSString *text) { [weak _debugger:same wrote:text]; };
    debugger.changed = ^{ [weak _debuggerChanged:same]; };
    _debugger = debugger;
    if (![debugger start]) {
        _debugger = nil;
        [_console append:@"The debugger could not be run.\n"];
        [self _show];
        return;
    }
    breakpoints.added = ^(BDBreakpoint *breakpoint) { [same add:breakpoint]; };
    breakpoints.removed = ^(BDBreakpoint *breakpoint) { [same remove:breakpoint]; };
    breakpoints.switched = ^(BDBreakpoint *breakpoint) { [same switchTo:breakpoint]; };
    breakpoints.shown = YES;
    [_console append:[NSString stringWithFormat:@"Debugging %@ with %@.\n", _name, [[BDDebugger path] lastPathComponent]]];
    [self.panel makeFirstResponder:_console];
}

- (void)_endDebugger {
    if (!_debugger) return;
    BDDebugger *debugger = _debugger;
    _debugger = nil;
    debugger.changed = nil;
    debugger.written = nil;
    [debugger end];
    [self _forget];
}

- (void)_forget {
    BDBreakpoints *breakpoints = self.owner.breakpoints;
    breakpoints.added = breakpoints.removed = breakpoints.switched = nil;
    [breakpoints setStoppedInFile:nil line:0];
    breakpoints.shown = NO;
    [_console append:@"\nThe debugger ended.\n"];
    [self _show];
}

- (void)_debugger:(BDDebugger *)debugger wrote:(NSString *)text {
    if (debugger == _debugger) [_console append:text];
}

- (void)_debuggerChanged:(BDDebugger *)debugger {
    if (debugger != _debugger) return;
    if (debugger.state == BDDebuggerEnded) {
        _debugger = nil;
        [self _forget];
        return;
    }
    BDBreakpoints *breakpoints = self.owner.breakpoints;
    BDFrame *shown = nil;
    if (debugger.state == BDDebuggerStopped) {
        for (BDFrame *frame in debugger.stack) if (frame.index == debugger.selectedFrame) shown = frame;
    }
    NSString *path = [self _sourceOf:shown];
    [breakpoints setStoppedInFile:path line:shown.line];
    if (path) [self.owner showFileAtPath:path line:shown.line message:nil];
    [self _show];
}

// Where it was compiled, or in the project and the folders of the options.
- (NSString *)_sourceOf:(BDFrame *)frame {
    if (!frame.file) return nil;
    NSFileManager *manager = [NSFileManager defaultManager];
    NSString *path = [frame.file stringByResolvingSymlinksInPath], *name = [path lastPathComponent];
    if ([manager isReadableFileAtPath:path]) return path;
    for (BDProject *project in self.owner.project.family) {
        path = [project.folder stringByAppendingPathComponent:name];
        if ([manager isReadableFileAtPath:path]) return path;
    }
    for (NSString *folder in [self _options].folders) {
        path = [folder stringByAppendingPathComponent:name];
        if ([manager isReadableFileAtPath:path]) return path;
    }
    return nil;
}

- (void)_pick:(BDFrame *)frame { [_debugger selectFrame:frame.index]; }
- (void)_play:(id)sender { [_debugger run]; }
- (void)_continue:(id)sender {
    if (_debugger.state == BDDebuggerRunning) [_debugger pause];
    else [_debugger proceed];
}
- (void)_stepOver:(id)sender { [_debugger stepOver]; }
- (void)_stepInto:(id)sender { [_debugger stepInto]; }

// The selection of the editor.
- (NSString *)_expression {
    NSString *text = [self.owner.editor.selectedWord stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([text length]) return text;
    NSBeep();
    [self.owner say:@"Select a variable or an expression first."];
    return nil;
}

- (void)_print:(id)sender { NSString *text = [self _expression]; if (text) [_debugger printExpression:text]; }
- (void)_printStar:(id)sender { NSString *text = [self _expression]; if (text) [_debugger printContentsOf:text]; }
- (void)_printObject:(id)sender { NSString *text = [self _expression]; if (text) [_debugger printObject:text]; }

@end
