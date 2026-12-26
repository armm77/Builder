/*
   Project: Builder
   Module:  BDSource

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDSource.h"

@implementation BDSymbol
@end

static BOOL BDIsLetter(unichar c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c == '$';
}
static BOOL BDIsDigit(unichar c) { return c >= '0' && c <= '9'; }

static NSSet *BDKeywords(void) {
    static NSSet *words;
    if (!words) {
        words = [NSSet setWithArray:
            [@"auto break case char const continue default do double else enum extern float for goto if "
              "inline int long register return short signed sizeof static struct switch typedef union "
              "unsigned void volatile while id SEL IMP BOOL Class YES NO nil Nil NULL self super in out "
              "inout bycopy byref oneway instancetype @interface @implementation @end @protocol @class "
              "@selector @encode @defs @private @protected @public @property @synthesize @dynamic @try "
              "@catch @finally @throw @synchronized @autoreleasepool @import @optional @required "
              "class delete new namespace private protected public template this virtual bool true false"
                componentsSeparatedByString:@" "]];
    }
    return words;
}

// Calls back for each token in the range, that must not begin inside one.
static void BDScan(NSString *text, NSRange range, void (^found)(BDToken token, NSRange range)) {
    NSUInteger n = NSMaxRange(range), i = range.location, length = [text length];
    unichar *s = malloc((length + 2) * sizeof(unichar));
    [text getCharacters:s range:NSMakeRange(0, length)];
    s[length] = s[length + 1] = 0;
    BOOL lineStart = YES;
    while (i < n) {
        unichar c = s[i];
        NSUInteger start = i;
        if (c == '\n') {
            lineStart = YES;
            i++;
            continue;
        }
        if (c == '/' && s[i + 1] == '/') {
            while (i < length && s[i] != '\n') i++;
            found(BDTokenComment, NSMakeRange(start, i - start));
        } else if (c == '/' && s[i + 1] == '*') {
            i += 2;
            while (i < length && !(s[i] == '*' && s[i + 1] == '/')) i++;
            i = MIN(i + 2, length);
            found(BDTokenComment, NSMakeRange(start, i - start));
        } else if (c == '"' || c == '\'') {
            i++;
            while (i < length && s[i] != c && s[i] != '\n') i += (s[i] == '\\' && i + 1 < length) ? 2 : 1;
            if (i < length && s[i] == c) i++;
            i = MIN(i, length);
            found(BDTokenString, NSMakeRange(start, i - start));
        } else if (c == '#' && lineStart) {
            i++;
            while (s[i] == ' ' || s[i] == '\t') i++;
            while (BDIsLetter(s[i])) i++;
            found(BDTokenDirective, NSMakeRange(start, i - start));
        } else if (BDIsLetter(c) || (c == '@' && BDIsLetter(s[i + 1]))) {
            i++;
            while (BDIsLetter(s[i]) || BDIsDigit(s[i])) i++;
            NSRange word = NSMakeRange(start, i - start);
            if (word.length < 18 && [BDKeywords() containsObject:[text substringWithRange:word]]) {
                found(BDTokenKeyword, word);
            }
        } else if (BDIsDigit(c)) {
            while (BDIsLetter(s[i]) || BDIsDigit(s[i]) || s[i] == '.') i++;
            found(BDTokenNumber, NSMakeRange(start, i - start));
        } else {
            i++;
        }
        if (c != ' ' && c != '\t') lineStart = NO;
    }
    free(s);
}

// Classes, methods and functions: they begin a line.
static NSArray *BDSymbolsOfText(NSString *text) {
    NSMutableArray *symbols = [NSMutableArray array];
    NSString *code = [BDSource codeOfText:text withStrings:NO];
    NSArray *lines = [code componentsSeparatedByString:@"\n"];
    NSCharacterSet *spaces = [NSCharacterSet whitespaceCharacterSet];
    NSInteger depth = 0;
    for (NSUInteger i = 0; i < [lines count]; i++) {
        NSString *line = lines[i];
        NSString *name = nil;
        unichar c = [line length] ? [line characterAtIndex:0] : 0;
        if ([line hasPrefix:@"@interface"] || [line hasPrefix:@"@implementation"] ||
            ([line hasPrefix:@"@protocol"] && ![line hasSuffix:@";"])) {
            NSScanner *scanner = [NSScanner scannerWithString:line];
            NSString *kind = nil, *rest = nil;
            [scanner scanUpToCharactersFromSet:spaces intoString:&kind];
            [scanner scanUpToCharactersFromSet:[NSCharacterSet characterSetWithCharactersInString:@":<{;"]
                                    intoString:&rest];
            rest = [rest stringByTrimmingCharactersInSet:spaces];
            name = [kind isEqualToString:@"@protocol"] ? [NSString stringWithFormat:@"<%@>", rest] : rest;
            depth = 0;
        } else if (c == '-' || c == '+') {
            // The selector: what is not in parentheses, up to { or ;
            NSMutableString *whole = [line mutableCopy];
            for (NSUInteger j = i + 1; j < [lines count] && j < i + 12 &&
                 ![whole rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"{;"]].length; j++) {
                [whole appendFormat:@" %@", lines[j]];
            }
            NSMutableString *selector = [NSMutableString string], *word = [NSMutableString string];
            NSInteger parentheses = 0;
            for (NSUInteger k = 1; k < [whole length]; k++) {
                unichar d = [whole characterAtIndex:k];
                if (d == '{' || d == ';' || d == ',') break;
                if (d == '(') parentheses++;
                else if (d == ')') { parentheses--; [word setString:@""]; }
                else if (parentheses) continue;
                else if (BDIsLetter(d) || BDIsDigit(d)) [word appendFormat:@"%C", d];
                else if (d == ':') { [selector appendFormat:@"%@:", word]; [word setString:@""]; }
                else if ([word length] && ![selector length]) {
                    // Is it a method without arguments?
                    NSString *rest = [[whole substringFromIndex:k] stringByTrimmingCharactersInSet:spaces];
                    if (![rest hasPrefix:@":"]) break;
                } else [word setString:@""];
            }
            if (![selector length]) [selector setString:word];
            if ([selector length]) name = [NSString stringWithFormat:@"%C %@", c, selector];
        } else if (depth == 0 && BDIsLetter(c) && ![line hasPrefix:@"typedef"] && ![line hasPrefix:@"extern"]) {
            // A function: a name before a parenthesis, and a brace before any semicolon.
            NSRange open = [line rangeOfString:@"("];
            if (open.length) {
                BOOL body = NO;
                for (NSUInteger j = i; j < [lines count] && j < i + 12; j++) {
                    NSRange stop = [lines[j] rangeOfCharacterFromSet:
                        [NSCharacterSet characterSetWithCharactersInString:@"{;"]];
                    if (stop.length) {
                        body = [lines[j] characterAtIndex:stop.location] == '{';
                        break;
                    }
                }
                NSUInteger end = open.location;
                while (end > 0 && [line characterAtIndex:end - 1] == ' ') end--;
                NSUInteger start = end;
                while (start > 0 && (BDIsLetter([line characterAtIndex:start - 1]) ||
                                     BDIsDigit([line characterAtIndex:start - 1]))) start--;
                if (body && end > start) {
                    name = [[line substringWithRange:NSMakeRange(start, end - start)] stringByAppendingString:@"()"];
                }
            }
        }
        for (NSUInteger k = 0; k < [line length]; k++) {
            unichar d = [line characterAtIndex:k];
            if (d == '{') depth++;
            if (d == '}') depth = MAX(0, depth - 1);
        }
        if (name) {
            BDSymbol *symbol = [[BDSymbol alloc] init];
            symbol.name = name;
            symbol.line = i + 1;
            [symbols addObject:symbol];
        }
    }
    return symbols;
}

static BOOL BDIsSpace(unichar c) { return c == ' ' || c == '\t'; }

@implementation BDSource

+ (BOOL)isSourceFile:(NSString *)path {
    return [@[ @"m", @"mm", @"h", @"c", @"cc", @"cpp", @"cxx", @"hh", @"hpp" ]
        containsObject:[[path pathExtension] lowercaseString]];
}

// How much a text looks well read: accented letters are in words, and small
// ones after small ones.
static NSInteger BDLikeness(NSString *text) {
    NSCharacterSet *letters = [NSCharacterSet letterCharacterSet], *small = [NSCharacterSet lowercaseLetterCharacterSet];
    NSString *usual = @"áéíóúñüàèìòùâêîôû"
                       "äëïöãõçåøß¿¡«»©ÁÉÍÓÚÑÄÖÜ";
    NSInteger likeness = 0;
    for (NSUInteger i = 0, n = [text length]; i < n; i++) {
        unichar c = [text characterAtIndex:i];
        if (c < 0x80) continue;
        BOOL isUsual = [usual rangeOfString:[NSString stringWithCharacters:&c length:1] options:NSLiteralSearch].length > 0;
        BOOL after = i && [small characterIsMember:[text characterAtIndex:i - 1]];
        BOOL before = i + 1 < n && [small characterIsMember:[text characterAtIndex:i + 1]];
        likeness += isUsual ? 2 : c < 0xa0 ? -4 : -1;
        if ((after || before) && ![letters characterIsMember:c]) likeness -= 1;
        if (after && [letters characterIsMember:c] && ![small characterIsMember:c]) likeness -= 3;
    }
    return likeness;
}

// Is the file of a project of OPENSTEP?
static BOOL BDIsOfNeXT(NSString *path) {
    for (NSString *folder = [path stringByDeletingLastPathComponent]; [folder length] > 1;
         folder = [folder stringByDeletingLastPathComponent]) {
        NSData *project = [NSData dataWithContentsOfFile:[folder stringByAppendingPathComponent:@"PB.project"]];
        if (!project) continue;
        return [project rangeOfData:[NSData dataWithBytes:"NEXTSTEP_" length:9] options:0
                              range:NSMakeRange(0, [project length])].length > 0;
    }
    return NO;
}

+ (NSString *)textOfFile:(NSString *)path { return [self textOfFile:path encoding:NULL]; }

+ (NSString *)textOfFile:(NSString *)path encoding:(NSStringEncoding *)encoding {
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return nil;
    NSStringEncoding used = NSUTF8StringEncoding;
    NSString *text = [[NSString alloc] initWithData:data encoding:used];
    if (!text) {
        used = NSISOLatin1StringEncoding;
        text = [[NSString alloc] initWithData:data encoding:used];
        NSString *next = [[NSString alloc] initWithData:data encoding:NSNEXTSTEPStringEncoding];
        NSInteger more = next ? BDLikeness(next) - BDLikeness(text) : -1;
        if (more > 0 || (more == 0 && BDIsOfNeXT(path))) {
            used = NSNEXTSTEPStringEncoding;
            text = next;
        }
    }
    if (encoding) *encoding = used;
    return text;
}

+ (void)scanText:(NSString *)text range:(NSRange)range found:(void (^)(BDToken, NSRange))found {
    BDScan(text, range, found);
}

+ (NSString *)codeOfText:(NSString *)text withStrings:(BOOL)strings {
    NSUInteger length = [text length];
    unichar *s = malloc((length + 1) * sizeof(unichar));
    [text getCharacters:s range:NSMakeRange(0, length)];
    BDScan(text, NSMakeRange(0, length), ^(BDToken token, NSRange r) {
        if (token != BDTokenComment && (strings || token != BDTokenString)) return;
        for (NSUInteger i = r.location; i < NSMaxRange(r) && i < length; i++) {
            if (s[i] != '\n') s[i] = ' ';
        }
    });
    NSString *code = [[NSString alloc] initWithCharacters:s length:length];
    free(s);
    return code;
}

+ (NSArray *)symbolsOfText:(NSString *)text { return BDSymbolsOfText(text); }

#pragma mark Indentation

static NSUInteger BDWidth(NSString *indent, NSUInteger tab) {
    NSUInteger width = 0;
    for (NSUInteger i = 0; i < [indent length]; i++) {
        width = [indent characterAtIndex:i] == '\t' ? (width / tab + 1) * tab : width + 1;
    }
    return width;
}

+ (NSArray<NSValue *> *)declaredNamesInCode:(NSString *)code {
    static NSRegularExpression *names, *lists, *items;
    if (!names) {
        names = [NSRegularExpression regularExpressionWithPattern:
            @"^\\s*#\\s*define\\s+(\\w+)|^typedef\\b[^;{]*\\b(\\w+)\\s*;|^\\}\\s*(\\w+)\\s*;|"
             "^(?:typedef\\s+)?(?:struct|enum|union)\\s+(\\w+)[^;(]*$|^typedef\\s+NS_\\w+\\([^,]*,\\s*(\\w+)|"
             "^@property\\b[^;]*\\b(\\w+)\\s*;|"
             "^(?:extern|\\w+_(?:EXPORT|EXTERN))\\b[^;(={]*\\b(\\w+)\\s*[;(]"
                                                          options:NSRegularExpressionAnchorsMatchLines error:NULL];
        lists = [NSRegularExpression regularExpressionWithPattern:@"\\b(?:enum|NS_ENUM|NS_OPTIONS)\\b[^{};]*\\{([^}]*)\\}"
                                                          options:0 error:NULL];
        items = [NSRegularExpression regularExpressionWithPattern:@"(?:^|,)\\s*([A-Za-z_]\\w*)\\s*(?=[=,]|$)" options:0 error:NULL];
    }
    NSMutableArray *found = [NSMutableArray array];
    for (NSTextCheckingResult *match in [names matchesInString:code options:0 range:NSMakeRange(0, [code length])]) {
        for (NSUInteger i = 1; i < [match numberOfRanges]; i++) {
            NSRange r = [match rangeAtIndex:i];
            if (r.location != NSNotFound && r.length) [found addObject:[NSValue valueWithRange:r]];
        }
    }
    for (NSTextCheckingResult *list in [lists matchesInString:code options:0 range:NSMakeRange(0, [code length])]) {
        for (NSTextCheckingResult *item in [items matchesInString:code options:0 range:[list rangeAtIndex:1]]) {
            [found addObject:[NSValue valueWithRange:[item rangeAtIndex:1]]];
        }
    }
    return found;
}

+ (NSArray<BDSymbol *> *)definitionsOfText:(NSString *)text {
    NSMutableArray *all = [[self symbolsOfText:text] mutableCopy];
    NSString *code = [self codeOfText:text withStrings:NO];
    NSMutableArray *others = [NSMutableArray array];
    NSArray *places = [[self declaredNamesInCode:code] sortedArrayUsingComparator:^NSComparisonResult(NSValue *a, NSValue *b) {
        NSUInteger x = [a rangeValue].location, y = [b rangeValue].location;
        return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame;
    }];
    NSUInteger line = 1, at = 0;
    for (NSValue *place in places) {
        NSRange r = [place rangeValue], end;
        while ((end = [code rangeOfString:@"\n" options:NSLiteralSearch range:NSMakeRange(at, r.location - at)]).length) {
            at = NSMaxRange(end);
            line++;
        }
        BDSymbol *symbol = [[BDSymbol alloc] init];
        symbol.name = [code substringWithRange:r];
        symbol.line = line;
        [others addObject:symbol];
    }
    [all addObjectsFromArray:others];
    return all;
}

+ (NSString *)indentedLinesOfText:(NSString *)text range:(NSRange)range unit:(NSString *)unit {
    NSCharacterSet *spaces = [NSCharacterSet whitespaceCharacterSet];
    NSArray *lines = [text componentsSeparatedByString:@"\n"];
    NSArray *codes = [[self codeOfText:text withStrings:NO] componentsSeparatedByString:@"\n"];
    BOOL tabs = [unit isEqualToString:@"\t"];
    NSUInteger tab = 8, step = tabs ? 8 : [unit length];
    NSMutableArray *result = [NSMutableArray array];
    // The brackets open: the character, the column of the text after it, the
    // indentation of its line, whether it is the body of a switch, and the column
    // of its first colon.
    NSMutableArray<NSMutableArray *> *open = [NSMutableArray array];
    NSUInteger place = 0;
    BOOL continued = NO;
    NSString *statement = @"";
    NSUInteger statementColumn = 0;
    NSRegularExpression *keyword = [NSRegularExpression regularExpressionWithPattern:@"^\\w+:" options:0 error:NULL];
    for (NSUInteger i = 0; i < [lines count]; i++) {
        NSString *line = lines[i], *code = codes[i];
        NSString *bare = [line stringByTrimmingCharactersInSet:spaces];
        NSString *bareCode = [code stringByTrimmingCharactersInSet:spaces];
        NSUInteger start = 0;
        while (start < [line length] && BDIsSpace([line characterAtIndex:start])) start++;
        NSUInteger column = BDWidth([line substringToIndex:start], tab);
        // Is it asked for? The end of the range may be the beginning of a line.
        BOOL wanted = place + [line length] >= range.location &&
                      (place < NSMaxRange(range) || (range.length == 0 && place <= range.location));
        BOOL inComment = [bare length] && ![bareCode length] && ![bare hasPrefix:@"//"] && ![bare hasPrefix:@"/*"];
        if (wanted && [bare length] && !inComment && ![bareCode hasPrefix:@"#"]) {
            unichar first = [bareCode length] ? [bareCode characterAtIndex:0] : 0;
            NSArray *last = [open lastObject];
            BOOL closes = first == '}' || first == ')' || first == ']';
            if (!last) {
                column = continued && first != '{' ? step : 0;
            } else if (closes) {
                column = [last[2] unsignedIntegerValue];
                if (first == ')') column = [last[1] unsignedIntegerValue];
            } else if ([last[0] isEqualToString:@"("]) {
                column = [last[1] unsignedIntegerValue];
            } else {
                column = [last[2] unsignedIntegerValue] + step;
                NSUInteger word = [keyword rangeOfFirstMatchInString:bareCode options:0
                                                               range:NSMakeRange(0, [bareCode length])].length;
                if (word && [last count] > 4 && [last[4] unsignedIntegerValue] + 1 >= word) {
                    column = [last[4] unsignedIntegerValue] + 1 - word;
                }
                if ([last[3] boolValue]) {
                    BOOL label = ([bareCode hasPrefix:@"case "] || [bareCode hasPrefix:@"default"]);
                    if (!label) column += step;
                }
                if (continued && first != '{' && [last[0] isEqualToString:@"{"]) column += step;
            }
        } else if (![bare length]) {
            column = 0;
        }
        NSUInteger shift = start;    // what this line had before its text
        if (wanted && !inComment) {
            NSString *indent = tabs
                ? [[@"" stringByPaddingToLength:column / tab withString:@"\t" startingAtIndex:0]
                      stringByAppendingString:[@"" stringByPaddingToLength:column % tab withString:@" " startingAtIndex:0]]
                : [@"" stringByPaddingToLength:column withString:@" " startingAtIndex:0];
            [result addObject:[bare length] ? [indent stringByAppendingString:[line substringFromIndex:start]] : @""];
        } else if (wanted) {
            [result addObject:line];
        }
        if (![bareCode hasPrefix:@"#"]) {
            if (![statement length] && [bareCode length]) statementColumn = column;
            for (NSUInteger k = shift; k < [code length]; k++) {
                unichar c = [code characterAtIndex:k];
                if (c == '{' || c == '(' || c == '[') {
                    NSString *before = [statement stringByAppendingString:[code substringToIndex:k]];
                    BOOL isSwitch = c == '{' && [before rangeOfString:@"switch"].length > 0;
                    BOOL inside = c != '{' || ([open count] && ![[open lastObject][0] isEqualToString:@"{"]);
                    [open addObject:[@[ [NSString stringWithFormat:@"%C", c], @(column + k - shift + 1),
                                        @(inside ? column : statementColumn), @(isSwitch) ] mutableCopy]];
                } else if (c == ':' && [[open lastObject] count] == 4 && [[open lastObject][0] isEqualToString:@"["] &&
                           k > 0 && (BDIsLetter([code characterAtIndex:k - 1]) || BDIsDigit([code characterAtIndex:k - 1]))) {
                    [[open lastObject] addObject:@(column + k - shift)];
                } else if ((c == '}' || c == ')' || c == ']') && [open count]) {
                    [open removeLastObject];
                }
            }
            if ([bareCode length]) {
                unichar end = [bareCode characterAtIndex:[bareCode length] - 1];
                BOOL method = ![open count] && ([bareCode hasPrefix:@"-"] || [bareCode hasPrefix:@"+"] ||
                                                [bareCode hasPrefix:@"@"]);
                BOOL ends = end == ';' || end == '{' || end == '}' || end == ':' || end == ',';
                // The statement of an if, else, for or while without braces.
                continued = !ends && !method;
                if ([bareCode hasPrefix:@"@"] && ![open count]) continued = NO;
                statement = ends ? @"" : [statement stringByAppendingString:code];
            }
        }
        place += [line length] + 1;
    }
    return [result componentsJoinedByString:@"\n"];
}

+ (NSString *)expandedMessage:(NSString *)message column:(NSUInteger)column {
    NSString *code = [self codeOfText:message withStrings:NO];
    NSInteger depth = 0;
    NSMutableArray<NSNumber *> *colons = [NSMutableArray array];
    NSUInteger choices = 0;    // the colon of a ? b : c is not of the message
    for (NSUInteger i = 0; i < [code length]; i++) {
        unichar c = [code characterAtIndex:i];
        if (c == '[' || c == '(' || c == '{') depth++;
        else if (c == ']' || c == ')' || c == '}') depth--;
        else if (depth == 1 && c == '?') choices++;
        else if (depth == 1 && c == ':') {
            if (choices) choices--;
            else [colons addObject:@(i)];
        }
    }
    if ([colons count] < 2) return nil;
    NSMutableString *result = [NSMutableString string];
    NSCharacterSet *blank = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSUInteger from = 0, align = 0;
    for (NSUInteger i = 0; i <= [colons count]; i++) {
        // Each piece goes up to the word of the next colon.
        NSUInteger to = [message length];
        if (i + 1 <= [colons count] && i > 0 && i < [colons count]) {
            to = [colons[i] unsignedIntegerValue];
            while (to > from && (BDIsLetter([code characterAtIndex:to - 1]) || BDIsDigit([code characterAtIndex:to - 1]))) to--;
        }
        if (i == 0) continue;
        NSString *piece = [[message substringWithRange:NSMakeRange(from, to - from)] stringByTrimmingCharactersInSet:blank];
        NSUInteger colon = [colons[i - 1] unsignedIntegerValue];
        if (i == 1) {
            align = column + colon;
            [result appendString:piece];
        } else {
            NSUInteger word = colon - from;
            [result appendFormat:@"\n%@%@", [@"" stringByPaddingToLength:align > word ? align - word : 0
                                                              withString:@" " startingAtIndex:0], piece];
        }
        from = to;
    }
    return result;
}

@end
