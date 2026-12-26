/*
   Project: Builder
   Module:  main

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <AppKit/AppKit.h>
#import "BDAppDelegate.h"

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        BDAppDelegate *delegate = [[BDAppDelegate alloc] init];
        [app setDelegate:delegate];
        [delegate buildMainMenu];
        [app run];
    }
    return 0;
}
