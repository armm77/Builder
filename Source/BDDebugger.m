/*
   Project: Builder
   Module:  BDDebugger

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDDebugger.h"
#import "BDBreakpoints.h"
#import "BDTaskWatch.h"
#import "BDTerminal.h"
#include <signal.h>
#include <unistd.h>

static NSString *const kBacktrace = @"thread backtrace -c 60";
static NSString *const kStop = @"@@stop|", *const kFrame = @"@@frame|";

@implementation BDFrame
@end

@implementation BDDebugger {
    NSString *_program, *_folder;
    NSArray *_arguments;
    NSDictionary *_environment;
    NSArray<BDBreakpoint *> *_first;
    NSTask *_task;
    NSFileHandle *_reader, *_writer;
    NSMutableData *_pending;
    NSMutableArray<NSString *> *_sent;       // whose echo has not come yet
    NSMutableSet<NSString *> *_shown;        // those whose answer is for the user
    BDTerminal *_terminal;                   // of the program: that of the debugger is for its commands
    NSMutableArray<BDFrame *> *_frames;
    NSString *_answering;                    // the command of the lines that come
    NSInteger _numbers;
    BOOL _prompted;
}

// A handler and not SIG_IGN, that the programs run from here would inherit.
static void BDNothing(int signal) {}
+ (void)initialize {
    if (self == [BDDebugger class]) signal(SIGPIPE, BDNothing);
}

// Those of the ports are newer or evaluate more than that of the system. The
// packages with a version are lldb19 in FreeBSD and lldb-19 in Debian.
+ (NSString *)path {
    NSString *own = [[NSUserDefaults standardUserDefaults] stringForKey:@"BDDebugger"];
    NSFileManager *manager = [NSFileManager defaultManager];
    if ([own length] && [manager isExecutableFileAtPath:own]) return own;
    for (NSString *folder in @[ @"/usr/local/bin", @"/usr/bin" ]) {
        NSInteger best = 0;
        NSString *found = nil;
        for (NSString *file in [manager directoryContentsAtPath:folder]) {
            if (![file hasPrefix:@"lldb"]) continue;
            NSString *version = [file substringFromIndex:[file hasPrefix:@"lldb-"] ? 5 : 4];
            if ([version integerValue] > best && [version isEqualToString:[@([version integerValue]) description]]) {
                best = [version integerValue];
                found = file;
            }
        }
        // In /usr/bin the one without a version is that chosen by the system.
        NSString *plain = [folder stringByAppendingPathComponent:@"lldb"];
        BOOL system = [folder isEqualToString:@"/usr/bin"];
        if (system && [manager isExecutableFileAtPath:plain]) return plain;
        if (found) return [folder stringByAppendingPathComponent:found];
        if ([manager isExecutableFileAtPath:plain]) return plain;
    }
    return nil;
}

- (instancetype)initWithProgram:(NSString *)program arguments:(NSArray *)arguments folder:(NSString *)folder
                    environment:(NSDictionary *)environment breakpoints:(NSArray *)breakpoints {
    if ((self = [super init])) {
        _program = [program copy];
        _arguments = [arguments copy];
        _folder = [folder copy];
        _environment = [environment copy];
        _first = [breakpoints copy];
        _pending = [NSMutableData data];
        _sent = [NSMutableArray array];
        _shown = [NSMutableSet set];
        _frames = [NSMutableArray array];
    }
    return self;
}

- (void)_show:(NSString *)text { if (_written) _written(text); }

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if ([_task isRunning]) kill([_task processIdentifier], SIGKILL);
}

- (NSArray *)stack { return [_frames copy]; }

- (void)_setState:(BDDebuggerState)state {
    _state = state;
    if (state != BDDebuggerStopped) {
        [_frames removeAllObjects];
        if (_prompted && _written) _written(@"\n");
        _prompted = NO;
    }
    if (_changed) _changed();
}

static NSString *BDQuoted(NSString *text) {
    text = [text stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"];
    return [NSString stringWithFormat:@"\"%@\"", [text stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""]];
}

- (BOOL)start {
    NSString *path = [BDDebugger path];
    if (!path || !(_terminal = [BDTerminal terminal])) return NO;
    __weak BDDebugger *weak = self;
    _terminal.written = ^(NSString *text) { [weak _show:text]; };
    NSPipe *output = [NSPipe pipe], *input = [NSPipe pipe];
    _task = [[NSTask alloc] init];
    [_task setLaunchPath:path];
    [_task setArguments:[@[ @"--no-lldbinit", @"--no-use-colors", @"--", _program ] arrayByAddingObjectsFromArray:_arguments]];
    [_task setCurrentDirectoryPath:_folder];
    [_task setEnvironment:_environment];
    [_task setStandardOutput:output];
    [_task setStandardError:output];
    [_task setStandardInput:input];
    _reader = [output fileHandleForReading];
    _writer = [input fileHandleForWriting];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(_read:) name:NSFileHandleReadCompletionNotification object:_reader];
    [nc addObserver:self selector:@selector(_terminated:) name:NSTaskDidTerminateNotification object:_task];
    @try {
        [_task launch];
        BDWatchTask(_task);
    } @catch (NSException *exception) {
        [nc removeObserver:self];
        _task = nil;
        return NO;
    }
    [[output fileHandleForWriting] closeFile];
    [[input fileHandleForReading] closeFile];
    [_reader readInBackgroundAndNotify];
    _state = BDDebuggerIdle;
    for (NSString *setting in @[
             @"auto-confirm true", @"target.max-string-summary-length 20000", @"stop-line-count-before 0", @"stop-line-count-after 0", @"stop-disassembly-display never",
             @"thread-stop-format \"@@stop|${thread.stop-reason}|${line.file.fullpath}|${line.number}|${function.name-without-args}\\n\"",
             @"frame-format \"@@frame|${frame.index}|${line.file.fullpath}|${line.number}|${module.file.basename}|${function.name-without-args}\\n\"" ]) {
        [self _send:[@"settings set " stringByAppendingString:setting]];
    }
    NSString *helper = [[NSBundle mainBundle] pathForResource:@"libBDDebugHelper" ofType:@"so"];
    if (helper) {
        NSString *others = _environment[@"LD_PRELOAD"];
        if ([others length]) helper = [NSString stringWithFormat:@"%@:%@", helper, others];
        [self _send:[NSString stringWithFormat:@"settings set target.env-vars %@", BDQuoted([@"LD_PRELOAD=" stringByAppendingString:helper])]];
    }
    for (NSString *way in @[ @"input", @"output", @"error" ]) {
        [self _send:[NSString stringWithFormat:@"settings set target.%@-path %@", way, _terminal.path]];
    }
    for (BDBreakpoint *breakpoint in _first) [self add:breakpoint];
    if (_changed) _changed();
    return YES;
}

- (void)end {
    if (!_task) return;
    if (_state != BDDebuggerIdle) [self _send:@"process kill"];
    [self _send:@"quit"];
    [self performSelector:@selector(_kill) withObject:nil afterDelay:2];
}

- (void)_kill {
    if ([_task isRunning]) kill([_task processIdentifier], SIGKILL);
}

#pragma mark Sending

- (void)_write:(NSString *)line {
    NSData *data = [[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
    const char *bytes = [data bytes];
    NSUInteger left = [data length];
    while (left) {
        ssize_t n = write([_writer fileDescriptor], bytes, left);
        if (n <= 0) return;
        bytes += n;
        left -= n;
    }
}

- (void)_send:(NSString *)command {
    if (!_task) return;
    [_sent addObject:command];
    [self _write:command];
}

- (void)_go:(NSString *)command {
    [self _send:command];
    [self _setState:BDDebuggerRunning];
}

- (void)run { if (_state == BDDebuggerIdle) [self _go:@"process launch"]; }
- (void)proceed { if (_state == BDDebuggerStopped) [self _go:@"thread continue"]; }
- (void)stepOver { if (_state == BDDebuggerStopped) [self _go:@"thread step-over"]; }
- (void)stepInto { if (_state == BDDebuggerStopped) [self _go:@"thread step-in"]; }
- (void)stepOut { if (_state == BDDebuggerStopped) [self _go:@"thread step-out"]; }

- (void)pause {
    if (_state != BDDebuggerRunning) return;
    [self _send:@"process interrupt"];
}

- (void)selectFrame:(NSInteger)index {
    if (_state != BDDebuggerStopped) return;
    _selectedFrame = index;
    [self _send:[NSString stringWithFormat:@"frame select %ld", (long)index]];
    if (_changed) _changed();
}

- (void)_ask:(NSString *)command as:(NSString *)title {
    if (_state != BDDebuggerStopped) return;
    if (_written) _written([title stringByAppendingString:@"\n"]);
    _prompted = NO;
    [_shown addObject:command];
    [self _send:command];
}

// In one line: another one would be another command.
static NSString *BDLine(NSString *text) {
    return [[text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]] componentsJoinedByString:@" "];
}

- (void)printExpression:(NSString *)expression {
    [self _ask:[@"dwim-print -- " stringByAppendingString:BDLine(expression)]
            as:[@"print " stringByAppendingString:BDLine(expression)]];
}
- (void)printContentsOf:(NSString *)expression {
    [self _ask:[NSString stringWithFormat:@"dwim-print -- *(%@)", BDLine(expression)]
            as:[@"print *" stringByAppendingString:BDLine(expression)]];
}
- (void)printObject:(NSString *)expression {
    [self _ask:[NSString stringWithFormat:@"expression -l objective-c -- (const char *)BDDescriptionOf((void *)(%@))",
                                          BDLine(expression)]
            as:[@"print object " stringByAppendingString:BDLine(expression)]];
}

- (void)type:(NSString *)line {
    if (_state == BDDebuggerRunning) {
        [_terminal type:line];
        return;
    }
    line = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    _prompted = NO;
    if (![line length]) {
        [self _prompt];
        return;
    }
    [_shown addObject:line];
    [self _send:line];
}

#pragma mark Breakpoints

- (void)add:(BDBreakpoint *)breakpoint {
    breakpoint.number = ++_numbers;
    [self _send:[NSString stringWithFormat:@"breakpoint set %@--file %@ --line %lu --breakpoint-name bd%ld",
        breakpoint.enabled ? @"" : @"--disable ", BDQuoted(breakpoint.file), (unsigned long)breakpoint.line, (long)breakpoint.number]];
}

- (void)remove:(BDBreakpoint *)breakpoint {
    if (breakpoint.number) [self _send:[NSString stringWithFormat:@"breakpoint delete bd%ld", (long)breakpoint.number]];
}

- (void)switchTo:(BDBreakpoint *)breakpoint {
    if (breakpoint.number) {
        [self _send:[NSString stringWithFormat:@"breakpoint %@ bd%ld", breakpoint.enabled ? @"enable" : @"disable",
                                                     (long)breakpoint.number]];
    }
}

#pragma mark Reading

- (void)_read:(NSNotification *)note {
    if ([note object] != _reader) return;
    NSData *data = [note userInfo][NSFileHandleNotificationDataItem];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_flush) object:nil];
    if (![data length]) {
        [self _takeLines];
        [self _flush];
        _reader = nil;
        return;
    }
    [_pending appendData:data];
    [self _takeLines];
    [_reader readInBackgroundAndNotify];
    if ([_pending length]) [self performSelector:@selector(_flush) withObject:nil afterDelay:0.2];
}

static NSString *BDText(NSData *data) {
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
        ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
}

- (void)_takeLines {
    NSUInteger end = [_pending length];
    const char *bytes = [_pending bytes];
    while (end > 0 && bytes[end - 1] != '\n') end--;
    if (!end) return;
    NSString *text = BDText([_pending subdataWithRange:NSMakeRange(0, end - 1)]);
    [_pending replaceBytesInRange:NSMakeRange(0, end) withBytes:NULL length:0];
    NSMutableString *shown = [NSMutableString string];
    for (NSString *each in [text componentsSeparatedByString:@"\n"]) {
        NSString *line = [each hasSuffix:@"\r"] ? [each substringToIndex:[each length] - 1] : each;
        if ([self _takeLine:line]) [shown appendFormat:@"%@\n", line];
    }
    if ([shown length] && _written) _written(shown);
}

- (void)_flush {
    if (![_pending length]) return;
    NSString *text = BDText(_pending);
    if ([text hasPrefix:@"(lldb) "] || [@"(lldb) " hasPrefix:text] || [text rangeOfString:@"@@"].length) {
        // It waits for the next command: the answer to the last one is complete.
        if ([text isEqualToString:@"(lldb) "] && ![_sent count] && _answering && [_shown containsObject:_answering]) {
            [_shown removeObject:_answering];
            _answering = nil;
            [self _prompt];
        }
        return;
    }
}

- (void)_prompt {
    if (_prompted || _state == BDDebuggerRunning || _state == BDDebuggerEnded) return;
    _prompted = YES;
    if (_written) _written(@"(lldb) ");
}

// Returns if it is for the user.
- (BOOL)_takeLine:(NSString *)line {
    if ([line hasPrefix:@"(lldb) "]) {
        NSString *rest = [line substringFromIndex:7];
        if ([_sent count] && [[rest stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
                                 isEqualToString:[_sent[0] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]]) {
            if (_answering) [_shown removeObject:_answering];
            _answering = _sent[0];
            [_sent removeObjectAtIndex:0];
            return NO;
        }
        line = rest;
    }
    if ([line hasPrefix:@"Resuming thread 0x"]) return NO;
    BOOL asked = _answering && [_shown containsObject:_answering];
    NSRange r = [line rangeOfString:kStop];
    if (r.length) {
        // The commands that show the threads write it too.
        BOOL shows = NO;
        if (_state != BDDebuggerRunning) {
            for (NSString *word in @[ @"bt", @"backtrace", @"list", @"status", @"info" ]) {
                if ([_answering rangeOfString:word].length) shows = YES;
            }
        }
        // Without the line of the source the format is cut, and the first frame comes in the same line.
        NSRange first = [line rangeOfString:@"frame #"];
        if (!shows) {
            line = [line substringToIndex:first.length ? first.location : [line length]];
            [self _stopped:[[line substringFromIndex:NSMaxRange(r)] componentsSeparatedByString:@"|"]];
            return NO;
        }
        if (!first.length) return NO;
        line = [line substringFromIndex:first.location];
    }
    if ([line hasPrefix:@"Process "]) {
        if ([line rangeOfString:@" exited with "].length) {
            _reason = [line copy];
            [self _setState:BDDebuggerIdle];
            if (_written) _written([line stringByAppendingString:@"\n"]);
            [self performSelector:@selector(_prompt) withObject:nil afterDelay:0.3];
            return NO;
        }
        if ([line hasSuffix:@" stopped"] || [line hasSuffix:@" resuming"]) {
            if ([line hasSuffix:@" resuming"] && _state == BDDebuggerStopped) [self _setState:BDDebuggerRunning];
            return NO;
        }
        if ([line rangeOfString:@" launched: "].length) {
            if (_state == BDDebuggerIdle) [self _setState:BDDebuggerRunning];    // by a command that was typed
            return NO;
        }
    }
    BDFrame *frame = [self _frameOf:line];
    if ([_answering isEqualToString:kBacktrace] && !asked) {
        if (frame) {
            [_frames addObject:frame];
            [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_stackIsComplete) object:nil];
            [self performSelector:@selector(_stackIsComplete) withObject:nil afterDelay:0.05];
            return NO;
        }
        if ([line rangeOfString:@"* thread #"].length || ![line length]) return NO;
        return YES;
    }
    if (frame) {
        if (asked && _written) {
            _written([NSString stringWithFormat:@"#%ld  %@  %@%@\n", (long)frame.index, frame.function,
                frame.file ? [frame.file lastPathComponent] : frame.module,
                frame.file ? [NSString stringWithFormat:@":%lu", (unsigned long)frame.line] : @""]);
        }
        return NO;
    }
    if (asked && [_answering rangeOfString:@"BDDescriptionOf("].length && [line hasPrefix:@"(const char *) "]) {
        [self _writeDescription:line];
        return NO;
    }
    if (asked) return [[line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] length] > 0;
    if ([_answering hasPrefix:@"breakpoint "]) return [line hasPrefix:@"error: "];
    // The answers to what the panel sends, unless they are errors.
    return [line hasPrefix:@"error: "];
}

// (const char *) $0 = 0x... "the text, with \\n for the ends of its lines"
- (void)_writeDescription:(NSString *)line {
    NSRange r = [line rangeOfString:@"\""];
    if (!r.length || !_written) return;
    NSString *text = [line substringFromIndex:NSMaxRange(r)];
    if ([text hasSuffix:@"\""]) text = [text substringToIndex:[text length] - 1];
    NSMutableString *plain = [NSMutableString string];
    for (NSUInteger i = 0; i < [text length]; i++) {
        unichar c = [text characterAtIndex:i];
        if (c == '\\' && i + 1 < [text length]) {
            c = [text characterAtIndex:++i];
            if (c == 'n') c = '\n';
            else if (c == 't') c = '\t';
        }
        [plain appendFormat:@"%C", c];
    }
    _written([plain stringByAppendingString:@"\n"]);
}

- (BDFrame *)_frameOf:(NSString *)line {
    BDFrame *frame = [[BDFrame alloc] init];
    NSRange r = [line rangeOfString:kFrame];
    if (r.length) {
        NSArray *parts = [[line substringFromIndex:NSMaxRange(r)] componentsSeparatedByString:@"|"];
        if ([parts count] < 5) return nil;
        frame.index = [parts[0] integerValue];
        frame.file = [parts[1] length] ? [parts[1] stringByStandardizingPath] : nil;
        frame.line = [parts[2] integerValue];
        frame.module = parts[3];
        frame.function = [[parts subarrayWithRange:NSMakeRange(4, [parts count] - 4)] componentsJoinedByString:@"|"];
        return frame;
    }
    // Without the lines of the source: "frame #3: 0x... libobjc.so.4`name + 12"
    r = [line rangeOfString:@"frame #"];
    if (!r.length || r.location > 8) return nil;
    NSString *rest = [line substringFromIndex:NSMaxRange(r)];
    frame.index = [rest integerValue];
    r = [rest rangeOfString:@"`"];
    if (r.length) {
        frame.module = [[[rest substringToIndex:r.location] componentsSeparatedByString:@" "] lastObject];
        rest = [rest substringFromIndex:NSMaxRange(r)];
        r = [rest rangeOfString:@" + "];
        frame.function = r.length ? [rest substringToIndex:r.location] : rest;
    } else {
        frame.module = @"";
        frame.function = [[rest componentsSeparatedByString:@" "] lastObject];
    }
    return frame;
}

- (void)_stopped:(NSArray *)parts {
    NSString *reason = [parts[0] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" *\t"]];
    BOOL ours = [reason hasPrefix:@"signal SIGSTOP"] || [reason hasPrefix:@"signal SIGINT"];
    _state = BDDebuggerStopped;
    _reason = ours ? @"Paused" : [reason length] ? [reason copy] : @"Stopped";
    [_frames removeAllObjects];
    _selectedFrame = 0;
    [self _send:kBacktrace];
}

- (void)_stackIsComplete {
    if (_state != BDDebuggerStopped) return;
    // In a library: what the user looks for is the first one of the project, or with a source.
    BDFrame *best = nil;
    NSString *inside = [[_folder stringByResolvingSymlinksInPath] stringByAppendingString:@"/"];
    for (BDFrame *frame in _frames) {
        if (!frame.file || ![[NSFileManager defaultManager] isReadableFileAtPath:frame.file]) continue;
        if (!best) best = frame;
        if (frame.index == 0 || [[frame.file stringByResolvingSymlinksInPath] hasPrefix:inside]) {
            best = frame;
            break;
        }
    }
    if (best.index != 0) {
        _selectedFrame = best.index;
        [self _send:[NSString stringWithFormat:@"frame select %ld", (long)best.index]];
    }
    if (_changed) _changed();
    [self _prompt];
}

- (void)_terminated:(NSNotification *)note {
    if ([note object] != _task) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    _task = nil;
    _reader = _writer = nil;
    _terminal = nil;
    [self _setState:BDDebuggerEnded];
}

@end
