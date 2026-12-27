/*
   Project: Builder
   Module:  BDTheme

   Copyright (C) 2020-2026 Andres Morales

   The colours of the text being edited: a light theme and a dark one.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDTheme.h"
#import "BDPreferences.h"

static BOOL gPrinting;

static NSColor *BDHex(unsigned rgb) {
    return [NSColor colorWithCalibratedRed:(rgb >> 16 & 255) / 255.0 green:(rgb >> 8 & 255) / 255.0
                                      blue:(rgb & 255) / 255.0 alpha:1];
}

@implementation BDTheme {
    NSArray<NSColor *> *_tokens;
}

+ (NSArray *)names { return @[ @"Light", @"Dark" ]; }

+ (BDTheme *)light {
    static BDTheme *light;
    if (!light) {
        light = [[self alloc] init];
        light->_name = @"Light";
        light->_background = [NSColor whiteColor];
        light->_text = [NSColor blackColor];
        light->_caret = [NSColor blackColor];
        light->_selection = [NSColor lightGrayColor];
        light->_currentLine = BDHex(0xf1f1e9);
        light->_marked = [NSColor lightGrayColor];
        light->_use = BDHex(0xdde6f3);
        light->_bracket = BDHex(0xf5de8c);
        light->_placeholder = BDHex(0xd5dcef);
        light->_margin = [NSColor lightGrayColor];
        light->_marginEdge = [NSColor darkGrayColor];
        light->_lineNumber = BDHex(0x5a5a5a);
        light->_error = BDHex(0xb31414);
        light->_warning = BDHex(0x9a6a00);
        // Keyword, number, string, comment, directive.
        light->_tokens = @[ BDHex(0x540080), BDHex(0x000099), BDHex(0x8c1a0d), BDHex(0x0d5926), BDHex(0x540080) ];
    }
    return light;
}

+ (BDTheme *)_dark {
    static BDTheme *dark;
    if (!dark) {
        dark = [[self alloc] init];
        dark->_name = @"Dark";
        dark->_background = BDHex(0x23252b);
        dark->_text = BDHex(0xd9dbe0);
        dark->_caret = BDHex(0xffffff);
        dark->_selection = BDHex(0x46536e);
        dark->_currentLine = BDHex(0x2d3038);
        dark->_marked = BDHex(0x5b3a3a);
        dark->_use = BDHex(0x3a4356);
        dark->_bracket = BDHex(0x6d5f27);
        dark->_placeholder = BDHex(0x3d4c70);
        dark->_margin = BDHex(0x2c2e35);
        dark->_marginEdge = BDHex(0x454853);
        dark->_lineNumber = BDHex(0x8b909c);
        dark->_error = BDHex(0xff7b72);
        dark->_warning = BDHex(0xe3b341);
        dark->_tokens = @[ BDHex(0xc99bf0), BDHex(0x8ab4f8), BDHex(0xf0a07c), BDHex(0x86b37e), BDHex(0xc99bf0) ];
    }
    return dark;
}

+ (BDTheme *)current {
    return !gPrinting && [[BDPreferences themeName] isEqualToString:@"Dark"] ? [self _dark] : [self light];
}

+ (BOOL)printing { return gPrinting; }
+ (void)setPrinting:(BOOL)printing { gPrinting = printing; }

- (NSColor *)colourOf:(BDToken)token { return _tokens[token]; }

@end
