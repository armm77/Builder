/*
   Project: Builder
   Module:  BDProject

   Copyright (C) 2020-2026 Andres Morales

   A project: its PB.project file, a property list as that of
   Project Builder, and the GNUmakefile made from it.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const BDProjectDidChangeNotification;

@interface BDProject : NSObject

/// From a PB.project file, or the folder with it.
+ (nullable BDProject *)projectWithPath:(NSString *)path error:(NSString *_Nullable *_Nonnull)error;
/// Makes the folder with the files of a new project.
+ (nullable BDProject *)createProjectAtPath:(NSString *)folder type:(NSString *)type
                                      error:(NSString *_Nullable *_Nonnull)error;
+ (NSArray<NSString *> *)types;
/// Those that may be inside another project.
+ (NSArray<NSString *> *)subprojectTypes;

/// The keys of the file table, in the order of the browser.
+ (NSArray<NSString *> *)categories;
+ (NSString *)titleOfCategory:(NSString *)category;
+ (nullable NSString *)suitcaseOfCategory:(NSString *)category;
+ (NSString *)categoryForFile:(NSString *)name;

/// Where gnustep-make is; nil when it is not found.
+ (nullable NSString *)makefilesFolder;
/// It is looked for in the PATH; nil when it is not there.
+ (nullable NSString *)pathOfBuildTool:(NSString *)tool;

@property (nonatomic, readonly, copy) NSString *folder;
@property (nonatomic, readonly) NSMutableDictionary *attributes;
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSString *type;
/// What a build makes: Name.app, Name.framework...
@property (nonatomic, readonly) NSString *productName;
@property (nonatomic, readonly) NSString *buildTool;
/// The program that a build makes; nil when it makes none.
@property (nonatomic, readonly, nullable) NSString *executablePath;
/// Where the library or framework that it makes is; nil when it makes none.
@property (nonatomic, readonly, nullable) NSString *libraryFolder;
/// Those of its type.
@property (nonatomic, readonly) NSArray<NSString *> *categories;

/// The project it is a part of.
@property (nonatomic, readonly, weak, nullable) BDProject *parent;
@property (nonatomic, readonly) BDProject *root;
@property (nonatomic, readonly) NSArray<BDProject *> *subprojects;
/// This one, its subprojects and those inside them.
@property (nonatomic, readonly) NSArray<BDProject *> *family;
/// By the name of its folder, as it is in the list of files.
- (nullable BDProject *)subprojectNamed:(NSString *)name;
- (nullable NSString *)nameOfSubproject:(BDProject *)project;
- (nullable BDProject *)createSubprojectNamed:(NSString *)name type:(NSString *)type
                                        error:(NSString *_Nullable *_Nonnull)error;
/// From its folder, that is copied into this one when it is outside.
- (nullable BDProject *)addSubprojectAtPath:(NSString *)path error:(NSString *_Nullable *_Nonnull)error;

- (NSArray<NSString *> *)filesInCategory:(NSString *)category;
- (NSString *)pathOfFile:(NSString *)file;
- (nullable NSString *)categoryOfFile:(NSString *)file;
/// Copies it into the project when it is outside; returns the name it has there.
- (nullable NSString *)addFileAtPath:(NSString *)path error:(NSString *_Nullable *_Nonnull)error;
// The suggested category counts when the extension does not decide it.
- (nullable NSString *)addFileAtPath:(NSString *)path category:(nullable NSString *)suggested error:(NSString *_Nullable *_Nonnull)error;
- (void)removeFile:(NSString *)file;
/// A new file; a class gets its .h too.
- (nullable NSString *)createFileNamed:(NSString *)name withHeader:(BOOL)header
                                 error:(NSString *_Nullable *_Nonnull)error;

/// Sets it, or removes it when it is empty, and saves the project.
- (void)setAttribute:(nullable id)value forKey:(NSString *)key;
/// The lists of the project that a file may be in: PUBLIC_HEADERS...
- (BOOL)file:(NSString *)file isIn:(NSString *)list;
- (void)setFile:(NSString *)file isIn:(NSString *)list to:(BOOL)isIn;
- (BOOL)isLocalizable:(NSString *)file;
/// Moves it to the folder of the language, or out of it.
- (BOOL)setLocalizable:(BOOL)localizable file:(NSString *)file error:(NSString *_Nullable *_Nonnull)error;
/// Changes its name on the disk too; returns the new one.
- (nullable NSString *)renameFile:(NSString *)file to:(NSString *)name error:(NSString *_Nullable *_Nonnull)error;

/// Writes PB.project and GNUmakefile.
- (BOOL)save;
/// Before building: writes the makefiles that are missing, as in a project
/// that comes from OPENSTEP, and those of Builder that are out of date.
- (BOOL)updateMakefiles;
/// The interface that Designer made of a .nib of the project, beside it; nil if none.
- (nullable NSString *)convertedInterfaceOfFile:(NSString *)file;

@end

NS_ASSUME_NONNULL_END
