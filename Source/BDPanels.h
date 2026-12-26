/*
   Project: Builder
   Module:  BDPanels

   Copyright (C) 2020-2026 Andres Morales

   The modal panels: New Project, New in Project and Save Modified Files.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface BDPanels : NSObject
/// The folder of the new project, or nil.
+ (nullable NSString *)askForNewProject:(NSString *_Nullable *_Nonnull)type;
/// The name of the new subproject, or nil.
+ (nullable NSString *)askForNewSubprojectIn:(NSString *)project type:(NSString *_Nullable *_Nonnull)type;
/// The name of the new file, or nil.
+ (nullable NSString *)askForNewFile:(BOOL *)header;
/// One line of text, or nil.
+ (nullable NSString *)ask:(NSString *)label title:(NSString *)title value:(NSString *)value button:(NSString *)button;
/// The path to save a file, or nil.
+ (nullable NSString *)askForPathToSave:(NSString *)path title:(NSString *)title;
/// Shows it in a window; NO when there is no such page.
+ (BOOL)showManPage:(NSString *)name;
/// 0 to cancel, 1 to go on without saving, 2 to save.
+ (NSInteger)askToSaveFiles:(NSArray<NSString *> *)paths purpose:(NSString *)purpose;
@end

NS_ASSUME_NONNULL_END
