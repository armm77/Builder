/*
   Project: Builder
   Module:  BDCompiler

   Copyright (C) 2020-2026 Andres Morales

   Asks clang, in the background, what is wrong in a text and what may follow.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <Foundation/Foundation.h>

@class BDProject;

NS_ASSUME_NONNULL_BEGIN

/// A change that the compiler proposes.
@interface BDFix : NSObject
@property (nonatomic) NSRange range;
@property (nonatomic, copy) NSString *text;
@end

@interface BDProblem : NSObject
@property (nonatomic) NSRange range;    // in the text; it may be empty
@property (nonatomic) BOOL error;       // or a warning
@property (nonatomic, copy) NSString *message;
@property (nonatomic, strong) NSArray<BDFix *> *fixes;
@end

/// Something that may be written at a place.
@interface BDCompletion : NSObject
@property (nonatomic, copy) NSString *name;    // what is typed to find it
@property (nonatomic, copy) NSString *text;    // with its arguments as <#NSString *title#>
@property (nonatomic, copy) NSString *type;    // of its value, or empty
@property (nonatomic) BOOL inherited;
@end

/// Works with the options that the makefiles of the project have for each file,
/// and with the texts as they are in the editors, though they are not saved.
/// The answers come in the main thread; nil when the file cannot be compiled.
@interface BDCompiler : NSObject

- (instancetype)initWithProject:(BDProject *)project;
/// Those modified, by path.
@property (nonatomic, copy, nullable) NSDictionary<NSString *, NSString *> * (^texts)(void);

- (void)checkText:(NSString *)text ofFile:(NSString *)path
             done:(void (^)(NSArray<BDProblem *> *_Nullable problems))done;
/// What may begin at that place.
- (void)completeText:(NSString *)text ofFile:(NSString *)path at:(NSUInteger)place
                done:(void (^)(NSArray<BDCompletion *> *_Nullable completions))done;

@end

NS_ASSUME_NONNULL_END
