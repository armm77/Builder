/*
   Project: Builder
   Module:  BDDebugger

   Copyright (C) 2020-2026 Andres Morales

   Runs lldb and talks with it through pipes.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <Foundation/Foundation.h>

@class BDBreakpoint;

NS_ASSUME_NONNULL_BEGIN

@interface BDFrame : NSObject
@property (nonatomic) NSInteger index;
@property (nonatomic, copy, nullable) NSString *file;    // the full path, when it is known
@property (nonatomic) NSUInteger line;
@property (nonatomic, copy) NSString *function, *module;
@end

typedef NS_ENUM(NSInteger, BDDebuggerState) {
    BDDebuggerEnded, BDDebuggerIdle,    // without a program running
    BDDebuggerRunning, BDDebuggerStopped
};

@interface BDDebugger : NSObject
/// The debugger to use, or nil when there is none.
+ (nullable NSString *)path;

- (instancetype)initWithProgram:(NSString *)program arguments:(NSArray<NSString *> *)arguments
                         folder:(NSString *)folder environment:(NSDictionary<NSString *, NSString *> *)environment
                    breakpoints:(NSArray<BDBreakpoint *> *)breakpoints;
- (BOOL)start;
- (void)end;

@property (nonatomic, readonly) BDDebuggerState state;
/// Of the last stop.
@property (nonatomic, readonly, copy, nullable) NSString *reason;
@property (nonatomic, readonly) NSArray<BDFrame *> *stack;
@property (nonatomic, readonly) NSInteger selectedFrame;

@property (nonatomic, copy, nullable) void (^written)(NSString *text);
@property (nonatomic, copy, nullable) void (^changed)(void);

- (void)run;
- (void)proceed;
- (void)pause;
- (void)stepOver;
- (void)stepInto;
- (void)stepOut;
- (void)selectFrame:(NSInteger)index;
- (void)printExpression:(NSString *)expression;
- (void)printContentsOf:(NSString *)expression;
- (void)printObject:(NSString *)expression;
/// To the program when it runs, and to the debugger when it does not.
- (void)type:(NSString *)line;

- (void)add:(BDBreakpoint *)breakpoint;
- (void)remove:(BDBreakpoint *)breakpoint;
- (void)switchTo:(BDBreakpoint *)breakpoint;
@end

NS_ASSUME_NONNULL_END
