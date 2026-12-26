/*
   Project: Builder
   Module:  BDPanels

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDPanels.h"
#import "BDProject.h"
#import "BDWidgets.h"
#import <DesktopKit/NXTSavePanel.h>

// The buttons end the modal session with their tag.
@interface BDModal : NSObject
@end
@implementation BDModal
- (void)end:(id)sender { [NSApp stopModalWithCode:[sender tag]]; }
@end

// The names of the files.
@interface BDFileList : NSView
@property (nonatomic, strong) NSArray<NSString *> *paths;
@end
@implementation BDFileList
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    CGFloat y = 1;
    NSImage *image = [BDWidgets artworkNamed:@"smallFileImageStale"];
    for (NSString *path in _paths) {
        [[NSColor whiteColor] set];
        NSRectFill(NSMakeRect(0, y, NSWidth([self bounds]), 19));
        [image drawInRect:NSMakeRect(2, y, 18, 18) fromRect:NSZeroRect operation:NSCompositeSourceOver
                 fraction:1 respectFlipped:YES hints:nil];
        [[path lastPathComponent] drawAtPoint:NSMakePoint(22, y + 2)
                               withAttributes:@{ NSFontAttributeName : [NSFont systemFontOfSize:12] }];
        y += 20;
    }
}
@end

@implementation BDPanels

// A panel with the icon and a title, as the alerts.
+ (NSPanel *)_panelWithTitle:(NSString *)title size:(NSSize)size {
    NSRect r = NSMakeRect(0, 0, size.width, size.height);
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:r styleMask:NSTitledWindowMask
                                                  backing:NSBackingStoreBuffered defer:NO];
    [panel setTitle:@""];
    [panel setReleasedWhenClosed:NO];
    [panel setLevel:NSModalPanelWindowLevel];
    BDFlippedView *content = [[BDFlippedView alloc] initWithFrame:r];
    [panel setContentView:content];
    NSImageView *icon = [[NSImageView alloc] initWithFrame:NSMakeRect(8, 8, 48, 48)];
    [icon setImage:[NSImage imageNamed:@"NSApplicationIcon"]];
    [content addSubview:icon];
    NSTextField *label = [BDWidgets labelWithText:title frame:NSMakeRect(62, 20, size.width - 70, 26)
                                        alignment:NSLeftTextAlignment];
    [label setFont:[NSFont systemFontOfSize:18]];
    [content addSubview:label];
    NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(0, 64, size.width, 2)];
    [line setBoxType:NSBoxSeparator];
    [content addSubview:line];
    [panel center];
    return panel;
}

+ (NSInteger)_runPanel:(NSPanel *)panel buttons:(NSArray *)titles first:(NSView *)first {
    BDModal *target = [[BDModal alloc] init];
    NSView *content = [panel contentView];
    CGFloat width = floor((NSWidth([content bounds]) - 16 - 4 * ([titles count] - 1)) / [titles count]);
    for (NSUInteger i = 0; i < [titles count]; i++) {
        NSButton *button = [[NSButton alloc] initWithFrame:
            NSMakeRect(8 + i * (width + 4), NSHeight([content bounds]) - 32, width, 24)];
        [button setTitle:titles[i]];
        [button setTag:i];
        [button setTarget:target];
        [button setAction:@selector(end:)];
        [content addSubview:button];
        if (i == [titles count] - 1) {
            [button setKeyEquivalent:@"\r"];
            [button setImage:[NSImage imageNamed:@"common_ret"]];
            [button setAlternateImage:[NSImage imageNamed:@"common_retH"]];
            [button setImagePosition:NSImageRight];
        }
    }
    [panel makeKeyAndOrderFront:nil];
    if (first) [panel makeFirstResponder:first];
    NSInteger answer = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];
    return answer < 0 ? 0 : answer;
}

+ (NSString *)askForNewProject:(NSString **)type {
    NXTSavePanel *panel = [NXTSavePanel savePanel];
    BDFlippedView *accessory = [[BDFlippedView alloc] initWithFrame:NSMakeRect(0, 0, 290, 30)];
    [accessory addSubview:[BDWidgets labelWithText:@"Project Type:" frame:NSMakeRect(0, 7, 96, 17)
                                         alignment:NSRightTextAlignment]];
    NSPopUpButton *types = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(100, 5, 184, 20) pullsDown:NO];
    [types addItemsWithTitles:[BDProject types]];
    [accessory addSubview:types];
    [panel setTitle:@"New Project"];
    [panel setAccessoryView:accessory];
    NSString *folder = [[NSUserDefaults standardUserDefaults] stringForKey:@"BDProjectsFolder"] ?: NSHomeDirectory();
    NSInteger answer = [panel runModalForDirectory:folder file:@""];
    NSString *path = answer == NSOKButton ? [panel filename] : nil;
    *type = [types titleOfSelectedItem];
    [panel setAccessoryView:nil];
    if (path) {
        [[NSUserDefaults standardUserDefaults] setObject:[path stringByDeletingLastPathComponent]
                                                  forKey:@"BDProjectsFolder"];
    }
    return path;
}

+ (NSString *)askForNewSubprojectIn:(NSString *)project type:(NSString **)type {
    NSPanel *panel = [self _panelWithTitle:@"New Subproject" size:NSMakeSize(310, 170)];
    NSView *content = [panel contentView];
    [content addSubview:[BDWidgets labelWithText:[@"In: " stringByAppendingString:project] frame:NSMakeRect(62, 42, 240, 17)
                                       alignment:NSLeftTextAlignment]];
    [content addSubview:[BDWidgets labelWithText:@"Name:" frame:NSMakeRect(8, 80, 41, 17) alignment:NSRightTextAlignment]];
    NSTextField *name = [[NSTextField alloc] initWithFrame:NSMakeRect(50, 78, 248, 21)];
    [content addSubview:name];
    [content addSubview:[BDWidgets labelWithText:@"Type:" frame:NSMakeRect(8, 106, 41, 17) alignment:NSRightTextAlignment]];
    NSPopUpButton *types = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(50, 104, 124, 20) pullsDown:NO];
    [types addItemsWithTitles:[BDProject subprojectTypes]];
    [types selectItemWithTitle:@"Component"];
    [content addSubview:types];
    if ([self _runPanel:panel buttons:@[ @"Cancel", @"OK" ] first:name] != 1) return nil;
    [panel makeFirstResponder:nil];
    *type = [types titleOfSelectedItem];
    NSString *text = [[name stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return [text length] ? text : nil;
}

+ (NSString *)askForNewFile:(BOOL *)header {
    NSPanel *panel = [self _panelWithTitle:@"New in Project" size:NSMakeSize(310, 170)];
    NSView *content = [panel contentView];
    [content addSubview:[BDWidgets labelWithText:@"Name:" frame:NSMakeRect(8, 80, 48, 17)
                                       alignment:NSRightTextAlignment]];
    NSTextField *name = [[NSTextField alloc] initWithFrame:NSMakeRect(60, 78, 242, 21)];
    [content addSubview:name];
    NSButton *both = [[NSButton alloc] initWithFrame:NSMakeRect(60, 106, 242, 18)];
    [both setButtonType:NSSwitchButton];
    [both setTitle:@"A class (.m) with its header (.h)"];
    [both setState:NSOnState];
    [content addSubview:both];
    if ([self _runPanel:panel buttons:@[ @"Cancel", @"OK" ] first:name] != 1) return nil;
    [panel makeFirstResponder:nil];
    *header = [both state] == NSOnState;
    NSString *text = [[name stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([text length] && ![[text pathExtension] length] && *header) text = [text stringByAppendingPathExtension:@"m"];
    return text;
}

+ (NSString *)ask:(NSString *)label title:(NSString *)title value:(NSString *)value button:(NSString *)button {
    NSPanel *panel = [self _panelWithTitle:title size:NSMakeSize(330, 148)];
    NSView *content = [panel contentView];
    CGFloat width = ceil([label sizeWithAttributes:@{ NSFontAttributeName : [NSFont systemFontOfSize:12] }].width) + 8;
    [content addSubview:[BDWidgets labelWithText:label frame:NSMakeRect(8, 80, width, 17) alignment:NSRightTextAlignment]];
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(12 + width, 78, 310 - width, 21)];
    [field setStringValue:value];
    [content addSubview:field];
    [field selectText:nil];
    if ([self _runPanel:panel buttons:@[ @"Cancel", button ] first:field] != 1) return nil;
    [panel makeFirstResponder:nil];
    NSString *text = [[field stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return [text length] ? text : nil;
}

+ (NSString *)askForPathToSave:(NSString *)path title:(NSString *)title {
    NXTSavePanel *panel = [NXTSavePanel savePanel];
    [panel setTitle:title];
    [panel setAccessoryView:nil];
    NSInteger answer = [panel runModalForDirectory:[path stringByDeletingLastPathComponent] file:[path lastPathComponent]];
    return answer == NSOKButton ? [panel filename] : nil;
}

+ (BOOL)showManPage:(NSString *)name {
    static NSMutableArray *windows;
    // A name, and perhaps its section before it.
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.+: "];
    if ([name rangeOfCharacterFromSet:[allowed invertedSet]].length || [name hasPrefix:@"-"]) return NO;
    NSTask *task = [[NSTask alloc] init];
    NSPipe *pipe = [NSPipe pipe];
    NSMutableDictionary *environment = [[[NSProcessInfo processInfo] environment] mutableCopy];
    environment[@"MANPAGER"] = environment[@"PAGER"] = @"cat";
    environment[@"MANWIDTH"] = @"78";
    environment[@"LC_ALL"] = @"C.UTF-8";
    [task setLaunchPath:@"/bin/sh"];
    [task setArguments:@[ @"-c", @"man \"$@\" 2>/dev/null | col -bx", @"man" ]];
    NSMutableArray *arguments = [[task arguments] mutableCopy];
    for (NSString *word in [name componentsSeparatedByString:@" "]) if ([word length]) [arguments addObject:word];
    [task setArguments:arguments];
    [task setEnvironment:environment];
    [task setStandardOutput:pipe];
    [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
    } @catch (NSException *exception) {
        return NO;
    }
    NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
        ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    if ([[text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length] < 20) return NO;

    if (!windows) windows = [NSMutableArray array];
    for (NSWindow *old in [windows copy]) if (![old isVisible]) [windows removeObject:old];
    NSRect r = NSMakeRect(0, 0, 610, 480);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:r
        styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask | NSResizableWindowMask
          backing:NSBackingStoreBuffered defer:NO];
    [window setTitle:[NSString stringWithFormat:@"Man Page - %@", name]];
    [window setReleasedWhenClosed:NO];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:r];
    [scroll setHasVerticalScroller:YES];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    NSSize size = [scroll contentSize];
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    [view setUsesFindPanel:YES];
    [view setMinSize:NSZeroSize];
    [view setMaxSize:NSMakeSize(1e7, 1e7)];
    [view setVerticallyResizable:YES];
    [view setHorizontallyResizable:NO];
    [view setAutoresizingMask:NSViewWidthSizable];
    [[view textContainer] setWidthTracksTextView:YES];
    [view setRichText:NO];
    [view setFont:[NSFont userFixedPitchFontOfSize:0]];
    [view setString:text];
    [view setEditable:NO];
    [scroll setDocumentView:view];
    [[window contentView] addSubview:scroll];
    [window center];
    [window makeKeyAndOrderFront:nil];
    [windows addObject:window];
    return YES;
}

+ (NSInteger)askToSaveFiles:(NSArray *)paths purpose:(NSString *)purpose {
    NSPanel *panel = [self _panelWithTitle:@"Save Modified Files" size:NSMakeSize(388, 222)];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(8, 73, 372, 112)];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSBezelBorder];
    BDFileList *list = [[BDFileList alloc] initWithFrame:
        NSMakeRect(0, 0, [scroll contentSize].width, MAX([paths count] * 20 + 2, [scroll contentSize].height))];
    list.paths = paths;
    [scroll setDocumentView:list];
    [[panel contentView] addSubview:scroll];
    NSString *anyway = [purpose isEqualToString:@"build"] ? @"Build anyway" : @"Close anyway";
    return [self _runPanel:panel buttons:@[ @"Cancel", anyway, [@"Save and " stringByAppendingString:purpose] ]
                     first:nil];
}

@end
