/*
   Project: Builder
   Module:  BDCompiler

   Copyright (C) 2020-2026 Andres Morales

   Asks clang, in the background, what is wrong in a text and what may follow.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDCompiler.h"
#import <stdio.h>
#import <stdlib.h>
#import "BDProject.h"
#import "BDSource.h"

@implementation BDFix
@end
@implementation BDProblem
@end
@implementation BDCompletion
@end

static NSString *BDQuoted(NSString *word) {
    return [NSString stringWithFormat:@"'%@'", [word stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]];
}

// What a command of the shell writes. The commands have a limit of time.
static NSString *BDOutputOf(NSString *command) {
    FILE *pipe = popen([command UTF8String], "re");
    if (!pipe) return nil;
    NSMutableData *data = [NSMutableData data];
    char buffer[16384];
    size_t n;
    while ((n = fread(buffer, 1, sizeof buffer, pipe)) > 0) [data appendBytes:buffer length:n];
    pclose(pipe);
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
        ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
}

// The places of the compiler, by line and by byte, are changed to characters.
@interface BDPlaces : NSObject
- (instancetype)initWithText:(NSString *)text;
- (NSUInteger)placeOfLine:(NSInteger)line column:(NSInteger)column;
@end

@implementation BDPlaces {
    NSArray<NSString *> *_lines;
    NSMutableArray<NSNumber *> *_starts;
}

- (instancetype)initWithText:(NSString *)text {
    if ((self = [super init])) {
        _lines = [text componentsSeparatedByString:@"\n"];
        _starts = [NSMutableArray array];
        NSUInteger start = 0;
        for (NSString *line in _lines) {
            [_starts addObject:@(start)];
            start += [line length] + 1;
        }
    }
    return self;
}

- (NSUInteger)placeOfLine:(NSInteger)line column:(NSInteger)column {
    if (line < 1) return 0;
    if (line > (NSInteger)[_lines count]) return [_starts.lastObject unsignedIntegerValue] + [_lines.lastObject length];
    NSString *text = _lines[line - 1];
    NSUInteger at = 0;
    for (NSInteger bytes = 1; at < [text length] && bytes < column; at++) {
        unichar c = [text characterAtIndex:at];
        // Each half of a pair of surrogates counts as two of its four bytes.
        bytes += c < 0x80 ? 1 : c < 0x800 || (c >= 0xd800 && c < 0xe000) ? 2 : 3;
    }
    return [_starts[line - 1] unsignedIntegerValue] + at;
}

@end

@implementation BDCompiler {
    BDProject *_project;
    NSOperationQueue *_checks, *_completions;
    NSMutableDictionary<NSString *, NSDictionary *> *_commands;    // by folder: stamp, and files
}

- (instancetype)initWithProject:(BDProject *)project {
    if ((self = [super init])) {
        _project = project;
        _commands = [NSMutableDictionary dictionary];
        // One for each thing: a completion does not wait for a check.
        _checks = [[NSOperationQueue alloc] init];
        _completions = [[NSOperationQueue alloc] init];
        [_checks setMaxConcurrentOperationCount:1];
        [_completions setMaxConcurrentOperationCount:1];
    }
    return self;
}

#pragma mark The options of each file

// The commands that make would run for all the files, without running them: the
// folder for the objects does not exist, so nothing seems to be built.
- (NSDictionary *)_commandsIn:(NSString *)folder tool:(NSString *)tool {
    NSMutableString *stamp = [NSMutableString string];
    for (NSString *name in @[ @"GNUmakefile", @"GNUmakefile.preamble", @"GNUmakefile.postamble" ]) {
        [stamp appendFormat:@"%@ ", [[[NSFileManager defaultManager]
            attributesOfItemAtPath:[folder stringByAppendingPathComponent:name] error:NULL] fileModificationDate]];
    }
    @synchronized(self) {
        NSDictionary *known = _commands[folder];
        if ([known[@"stamp"] isEqualToString:stamp]) return known[@"files"];
        NSString *makefiles = [BDProject makefilesFolder];
        NSString *output = BDOutputOf([NSString stringWithFormat:
            @"cd %@ && env LC_ALL=C TERM=dumb %@ timeout 20 %@ -n messages=yes GNUSTEP_OBJ_DIR_NAME=.none/check "
             "GNUSTEP_OBJ_DIR=.none/check all 2>/dev/null </dev/null",
            BDQuoted(folder), makefiles ? [@"GNUSTEP_MAKEFILES=" stringByAppendingString:BDQuoted(makefiles)] : @"",
            BDQuoted(tool)]) ?: @"";
        output = [output stringByReplacingOccurrencesOfString:@"\\\n" withString:@" "];
        static NSRegularExpression *form;
        if (!form) {
            form = [NSRegularExpression regularExpressionWithPattern:
                @"^\\s*(\\S.*?)\\s+(\\S+\\.(?:m|mm|M|c|cc|cpp|cxx|C))\\s+-c\\s+(.*)\\s-o\\s+\\S+\\s*$" options:0 error:NULL];
        }
        NSMutableDictionary *files = [NSMutableDictionary dictionary];
        for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
            NSTextCheckingResult *match = [form firstMatchInString:line options:0 range:NSMakeRange(0, [line length])];
            if (!match) continue;
            NSString *compiler = [line substringWithRange:[match rangeAtIndex:1]];
            NSString *file = [line substringWithRange:[match rangeAtIndex:2]];
            NSString *options = [[line substringWithRange:[match rangeAtIndex:3]] stringByAppendingString:@" "];
            if (![compiler rangeOfString:@"clang"].length) compiler = @"clang";
            for (NSString *made in @[ @"-MMD ", @"-MD ", @"-MP " ]) {    // the lists of dependencies
                options = [options stringByReplacingOccurrencesOfString:made withString:@""];
            }
            if (![file isAbsolutePath]) file = [folder stringByAppendingPathComponent:file];
            files[[file stringByStandardizingPath]] = @[ compiler, options ];
        }
        _commands[folder] = @{ @"stamp" : stamp, @"files" : files };
        return files;
    }
}

// A header is read as the source of its name, or as any of its project.
static NSString *BDCommand(NSDictionary *files, NSString *path, NSString *folder) {
    NSString *like = [path stringByStandardizingPath], *language = @"";
    if (!files[like]) {
        if (![[path pathExtension] hasPrefix:@"h"]) return nil;
        NSString *base = [like stringByDeletingPathExtension];
        like = nil;
        for (NSString *file in [[files allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
            if ([[file stringByDeletingPathExtension] isEqualToString:base]) like = file;
            else if (!like || (![[like pathExtension] hasPrefix:@"m"] && [[file pathExtension] hasPrefix:@"m"])) {
                if (![[like stringByDeletingPathExtension] isEqualToString:base]) like = file;
            }
        }
        if (!like) return nil;
        NSString *extension = [like pathExtension];
        language = [extension isEqualToString:@"m"] ? @"-x objective-c-header" : [extension isEqualToString:@"c"]
            ? @"-x c-header" : [extension isEqualToString:@"mm"] || [extension isEqualToString:@"M"]
            ? @"-x objective-c++-header" : @"-x c++-header";
        language = [language stringByAppendingString:@" -Wno-pragma-once-outside-header"];
    }
    return [NSString stringWithFormat:@"cd %@ && LC_ALL=C TERM=dumb timeout 20 %@ %@ %@ %@ -fsyntax-only -Wno-error",
        BDQuoted(folder), files[like][0], files[like][1], language, BDQuoted(path)];
}

// Runs in the background; nil when it is not known how the file is compiled.
- (NSString *)_run:(NSString *)path folder:(NSString *)folder tool:(NSString *)tool texts:(NSDictionary *)texts
           options:(NSString *)options {
    NSString *command = BDCommand([self _commandsIn:folder tool:tool], path, folder);
    if (!command) return nil;
    char name[1024];
    snprintf(name, sizeof name, "%s/Builder.XXXXXX", [NSTemporaryDirectory() fileSystemRepresentation]);
    if (!mkdtemp(name)) return nil;
    NSString *temporary = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:name length:strlen(name)];
    NSMutableString *whole = [command mutableCopy];
    NSUInteger n = 0;
    for (NSString *file in texts) {
        NSString *copy = [temporary stringByAppendingPathComponent:[NSString stringWithFormat:@"%lu", (unsigned long)n++]];
        if (![[texts[file] dataUsingEncoding:NSUTF8StringEncoding] writeToFile:copy atomically:NO]) continue;
        [whole appendFormat:@" -Xclang -remap-file -Xclang %@", BDQuoted([NSString stringWithFormat:@"%@;%@", file, copy])];
    }
    [whole appendFormat:@" %@ </dev/null", options];
    NSString *output = BDOutputOf(whole);
    [[NSFileManager defaultManager] removeItemAtPath:temporary error:NULL];
    return output;
}

- (void)_answer:(void (^)(void))answer { answer(); }

- (void)_workIn:(NSOperationQueue *)queue text:(NSString *)text ofFile:(NSString *)path options:(NSString *)options
           read:(id (^)(NSString *output))read done:(void (^)(id))done {
    // The project it is of: that of the nearest folder.
    BDProject *project = nil;
    for (BDProject *each in _project.family) {
        if ([path hasPrefix:[each.folder stringByAppendingString:@"/"]] &&
            [each.folder length] > [project.folder length]) project = each;
    }
    NSString *folder = project.folder, *tool = [BDProject pathOfBuildTool:[_project buildTool]];
    if (!folder || !tool) {
        done(nil);
        return;
    }
    NSMutableDictionary *texts = [(_texts ? _texts() : @{}) mutableCopy];
    texts[path] = [text copy];
    [queue addOperation:[NSBlockOperation blockOperationWithBlock:^{
        @autoreleasepool {
            NSString *output = [self _run:path folder:folder tool:tool texts:texts options:options];
            id result = output ? read(output) : nil;
            void (^answer)(void) = ^{ done(result); };
            [self performSelectorOnMainThread:@selector(_answer:) withObject:[answer copy] waitUntilDone:NO];
        }
    }]];
}

#pragma mark Problems

static NSInteger BDNumber(NSString *line, NSTextCheckingResult *match, NSUInteger index) {
    NSRange r = [match rangeAtIndex:index];
    return r.location == NSNotFound ? 0 : [[line substringWithRange:r] integerValue];
}

static NSArray<BDProblem *> *BDProblemsIn(NSString *output, NSString *path, NSString *text) {
    static NSRegularExpression *form, *fix;
    @synchronized([BDProblem class]) {
        if (!form) {
            form = [NSRegularExpression regularExpressionWithPattern:
                @"^(.+?):(\\d+):(\\d+):(?:((?:\\{[-:\\d]+\\})+):)? (fatal error|error|warning): (.*)$" options:0 error:NULL];
            fix = [NSRegularExpression regularExpressionWithPattern:
                @"^fix-it:\"(.*)\":\\{(\\d+):(\\d+)-(\\d+):(\\d+)\\}:\"(.*)\"$" options:0 error:NULL];
        }
    }
    NSMutableArray *problems = [NSMutableArray array];
    BDPlaces *places = [[BDPlaces alloc] initWithText:text];
    NSString *from = [NSString stringWithFormat:@"In file included from %@:", path];
    NSInteger included = 0;
    BDProblem *last = nil;
    BOOL ofNote = NO;
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        NSRange all = NSMakeRange(0, [line length]);
        if ([line hasPrefix:from]) {
            included = [[line substringFromIndex:[from length]] integerValue];
            continue;
        }
        if ([line hasPrefix:@"clang: error"]) return nil;
        if ([line rangeOfString:@": note: "].length) ofNote = YES;
        NSTextCheckingResult *match = [form firstMatchInString:line options:0 range:all];
        if (match) {
            ofNote = NO;
            NSString *file = [line substringWithRange:[match rangeAtIndex:1]];
            NSInteger number = BDNumber(line, match, 2);
            BDProblem *problem = [[BDProblem alloc] init];
            problem.error = [[line substringWithRange:[match rangeAtIndex:5]] hasSuffix:@"error"];
            problem.message = [line substringWithRange:[match rangeAtIndex:6]];
            // An argument not written yet is seen already.
            if ([problem.message hasPrefix:@"editor placeholder"]) continue;
            problem.fixes = @[];
            last = problem;
            if ([file isEqualToString:path]) {
                NSUInteger place = [places placeOfLine:number column:BDNumber(line, match, 3)];
                problem.range = NSMakeRange(place, 0);
            } else if (included) {    // it is shown where the header is imported
                problem.message = [NSString stringWithFormat:@"%@:%ld: %@", [file lastPathComponent], (long)number, problem.message];
                problem.range = NSMakeRange([places placeOfLine:included column:1], 0);
            } else {
                continue;
            }
            included = 0;
            [problems addObject:problem];
            continue;
        }
        match = last && !ofNote ? [fix firstMatchInString:line options:0 range:all] : nil;
        if (match && [[line substringWithRange:[match rangeAtIndex:1]] isEqualToString:path]) {
            NSUInteger start = [places placeOfLine:BDNumber(line, match, 2) column:BDNumber(line, match, 3)];
            NSUInteger end = [places placeOfLine:BDNumber(line, match, 4) column:BDNumber(line, match, 5)];
            BDFix *made = [[BDFix alloc] init];
            made.range = NSMakeRange(start, end > start ? end - start : 0);
            NSString *new = [line substringWithRange:[match rangeAtIndex:6]];
            new = [new stringByReplacingOccurrencesOfString:@"\\n" withString:@"\n"];
            new = [new stringByReplacingOccurrencesOfString:@"\\\"" withString:@"\""];
            made.text = [new stringByReplacingOccurrencesOfString:@"\\\\" withString:@"\\"];
            last.fixes = [last.fixes arrayByAddingObject:made];
        }
    }
    return problems;
}

- (void)checkText:(NSString *)text ofFile:(NSString *)path done:(void (^)(NSArray<BDProblem *> *))done {
    [self _workIn:_checks text:text ofFile:path
          options:@"-ferror-limit=100 -fno-color-diagnostics -fdiagnostics-parseable-fixits "
                   "-fdiagnostics-print-source-range-info 2>&1 >/dev/null"
             read:^id(NSString *output) { return BDProblemsIn(output, path, text); }
             done:done];
}

#pragma mark Completions

// Takes out what is between two marks, and gives the first one.
static NSString *BDTakeOut(NSMutableString *text, NSString *open, NSString *close) {
    NSString *first = nil;
    for (;;) {
        NSRange start = [text rangeOfString:open];
        if (!start.length) return first;
        NSRange end = [text rangeOfString:close options:0
                                    range:NSMakeRange(NSMaxRange(start), [text length] - NSMaxRange(start))];
        if (!end.length) return first;
        if (!first) first = [text substringWithRange:NSMakeRange(NSMaxRange(start), end.location - NSMaxRange(start))];
        [text deleteCharactersInRange:NSMakeRange(start.location, NSMaxRange(end) - start.location)];
    }
}

static BOOL BDIsWord(unichar c) { return c == '_' || (c < 0x80 ? isalnum(c) : c > 0xa0); }

static NSArray<BDCompletion *> *BDCompletionsIn(NSString *output) {
    NSMutableArray *completions = [NSMutableArray array];
    NSMutableSet *known = [NSMutableSet set];
    // Those of a statement have several lines: what follows is of the one before.
    for (NSString *entry in [[@"\n" stringByAppendingString:output] componentsSeparatedByString:@"\nCOMPLETION: "]) {
        NSRange colon = [entry rangeOfString:@" : "];
        if (!colon.length) continue;
        BDCompletion *completion = [[BDCompletion alloc] init];
        NSString *name = [entry substringToIndex:colon.location];
        NSMutableString *text = [[entry substringFromIndex:NSMaxRange(colon)] mutableCopy];
        if ([name rangeOfString:@" (Hidden"].length) continue;
        NSRange inherited = [name rangeOfString:@" (InBase"];
        if (inherited.length) {
            completion.inherited = YES;
            name = [name substringToIndex:inherited.location];
        }
        NSString *type = BDTakeOut(text, @"[#", @"#]");
        BDTakeOut(text, @"{#", @"#}");
        [text replaceOccurrencesOfString:@" _Nonnull" withString:@"" options:0 range:NSMakeRange(0, [text length])];
        [text replaceOccurrencesOfString:@" _Nullable" withString:@"" options:0 range:NSMakeRange(0, [text length])];
        while ([text hasSuffix:@"\n"]) [text deleteCharactersInRange:NSMakeRange([text length] - 1, 1)];
        if ([name isEqualToString:@"Pattern"]) {
            // Its first word: of a method, the one after its type.
            NSUInteger i = 0, length = [text length];
            if ([text hasPrefix:@"- ("] || [text hasPrefix:@"+ ("] || [text hasPrefix:@"("]) {
                NSInteger depth = 0;
                for (; i < length; i++) {
                    unichar c = [text characterAtIndex:i];
                    if (c == '(') depth++;
                    if (c == ')' && --depth == 0) break;
                }
            }
            while (i < length && !BDIsWord([text characterAtIndex:i])) i++;
            NSUInteger start = i;
            while (i < length && BDIsWord([text characterAtIndex:i])) i++;
            name = [text substringWithRange:NSMakeRange(start, i - start)];
        }
        if (![text length] || [known containsObject:text]) continue;
        [known addObject:text];
        completion.name = name;
        completion.text = text;
        completion.type = type && [type rangeOfString:@"<anonymous>"].length ? @"enum" : type ?: @"";
        [completions addObject:completion];
    }
    return completions;
}

- (void)completeText:(NSString *)text ofFile:(NSString *)path at:(NSUInteger)place done:(void (^)(NSArray<BDCompletion *> *))done {
    NSString *before = [text substringToIndex:place];
    NSRange end = [before rangeOfString:@"\n" options:NSBackwardsSearch];
    NSString *line = end.length ? [before substringFromIndex:NSMaxRange(end)] : before;
    NSString *where = [NSString stringWithFormat:@"-code-completion-at=%@:%lu:%lu", path,
        (unsigned long)[[before componentsSeparatedByString:@"\n"] count],
        (unsigned long)[line lengthOfBytesUsingEncoding:NSUTF8StringEncoding] + 1];
    [_completions cancelAllOperations];    // those asked before are of no use now
    [self _workIn:_completions text:text ofFile:path
          options:[NSString stringWithFormat:@"-Xclang -code-completion-macros -Xclang -code-completion-patterns "
                                              "-Xclang %@ 2>/dev/null", BDQuoted(where)]
             read:^id(NSString *output) { return BDCompletionsIn(output); }
             done:done];
}

@end
