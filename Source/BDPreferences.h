/*
   Project: Builder
   Module:  BDPreferences

   Copyright (C) 2020-2026 Andres Morales

   What the user prefers, and the Preferences panel.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const BDPreferencesDidChangeNotification;

typedef NS_ENUM(NSInteger, BDSymbolOrder) { BDSymbolsByPosition, BDSymbolsByName, BDSymbolsByTypeAndName };

@interface BDPreferences : NSObject <NSTextFieldDelegate>
+ (NSFont *)font;
/// The width of a tab and of each level of indentation, in characters.
+ (NSInteger)indentWidth;
/// The spaces or the tab of a level.
+ (NSString *)indentUnit;
+ (BOOL)indentsWithTabs;
+ (BOOL)coloursSyntax;
+ (BOOL)savesBeforeBuilding;
+ (BDSymbolOrder)symbolOrder;
/// The files of a project are indexed when it is opened.
+ (BOOL)indexesOnOpening;
/// And the headers of the system, to find what is not of the project.
+ (BOOL)indexesHeaders;
+ (void)showPanel;
@end

NS_ASSUME_NONNULL_END
