/*
   Project: Builder
   Module:  BDBreakpoints

   Copyright (C) 2020-2026 Andres Morales

   The breakpoints of a project, and the line where its program is stopped.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface BDBreakpoint : NSObject
@property (nonatomic, copy) NSString *file;    // the full path
@property (nonatomic) NSUInteger line;         // from 1
@property (nonatomic) BOOL enabled;
/// The one that the debugger gave it; 0 when it does not have it.
@property (nonatomic) NSInteger number;
@end

/// They changed, or the place where the program is.
extern NSString *const BDBreakpointsDidChangeNotification;

@interface BDBreakpoints : NSObject
- (instancetype)initWithFolder:(NSString *)folder;
@property (nonatomic, readonly) NSArray<BDBreakpoint *> *all;
- (NSArray<BDBreakpoint *> *)inFile:(NSString *)path;
- (nullable BDBreakpoint *)inFile:(NSString *)path line:(NSUInteger)line;
- (void)addInFile:(NSString *)path line:(NSUInteger)line;
- (void)remove:(BDBreakpoint *)breakpoint;
- (void)setEnabled:(BOOL)enabled of:(BDBreakpoint *)breakpoint;
/// Lines were added or removed after that one.
- (void)file:(NSString *)path movedBy:(NSInteger)lines after:(NSUInteger)line;
- (void)file:(NSString *)path renamedTo:(NSString *)newPath;

/// The debugger is on: the editors show their margin.
@property (nonatomic) BOOL shown;
- (void)setStoppedInFile:(nullable NSString *)path line:(NSUInteger)line;
@property (nonatomic, readonly, nullable) NSString *stoppedFile;
@property (nonatomic, readonly) NSUInteger stoppedLine;

/// Called for each change, to tell it to the debugger.
@property (nonatomic, copy, nullable) void (^added)(BDBreakpoint *breakpoint);
@property (nonatomic, copy, nullable) void (^removed)(BDBreakpoint *breakpoint);
@property (nonatomic, copy, nullable) void (^switched)(BDBreakpoint *breakpoint);
@end

NS_ASSUME_NONNULL_END
