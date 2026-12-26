/*
   Project: Builder
   Module:  BDIndex

   Copyright (C) 2020-2026 Andres Morales

   Where each class, method, function, type and constant is defined: in the files
   of a project, and in the headers of the system.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <Foundation/Foundation.h>

@class BDResult;

NS_ASSUME_NONNULL_BEGIN

@interface BDIndex : NSObject

/// The headers of AppKit, Foundation and the other frameworks; one for all the
/// projects, read once and in the background.
+ (BDIndex *)systemIndex;
- (void)indexSystemHeaders;

/// Reads them in the background; the texts are those of the files open, and the
/// others are read from the disk. Calls back in the main thread.
- (void)indexFiles:(NSArray<NSString *> *)paths texts:(NSDictionary<NSString *, NSString *> *)texts
              done:(nullable void (^)(void))done;
- (void)indexText:(NSString *)text ofFile:(NSString *)path;
- (void)purge;

@property (nonatomic, readonly) BOOL busy;
@property (nonatomic, readonly) NSArray<NSString *> *files;
- (NSUInteger)countInFile:(NSString *)path;
/// In this index and, when it has none, in that of the system.
- (NSArray<BDResult *> *)definitionsOf:(NSString *)word;
@end

NS_ASSUME_NONNULL_END
