/*
   Project: Builder
   Module:  BDSource

   Copyright (C) 2020-2026 Andres Morales

   Reads C and Objective-C: tokens, symbols and indentation.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, BDToken) { BDTokenKeyword, BDTokenNumber, BDTokenString, BDTokenComment, BDTokenDirective };

/// A class, method or function of a file.
@interface BDSymbol : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic) NSUInteger line;    // from 1
@end

@interface BDSource : NSObject

/// Is it a file of C or Objective-C?
+ (BOOL)isSourceFile:(NSString *)path;
+ (nullable NSString *)textOfFile:(NSString *)path;
/// Files that are not UTF-8 are of the system of before, Latin 1, or of
/// OPENSTEP, that has its own encoding: it is known by the letters.
+ (nullable NSString *)textOfFile:(NSString *)path encoding:(nullable NSStringEncoding *)encoding;

/// Calls back for each token of the range, that must not begin inside one.
+ (void)scanText:(NSString *)text range:(NSRange)range found:(void (^)(BDToken token, NSRange range))found;
/// The text with blanks for comments and, if asked, strings: every
/// character keeps its place.
+ (NSString *)codeOfText:(NSString *)text withStrings:(BOOL)strings;

+ (NSArray<BDSymbol *> *)symbolsOfText:(NSString *)text;

/// The symbols and the types, constants, macros and properties too.
+ (NSArray<BDSymbol *> *)definitionsOfText:(NSString *)text;
/// Where the names of those others are, in a text without comments.
+ (NSArray<NSValue *> *)declaredNamesInCode:(NSString *)code;

/// The lines of the range, indented by the braces and parentheses around them.
+ (NSString *)indentedLinesOfText:(NSString *)text range:(NSRange)range unit:(NSString *)unit;
/// A message [a b:c d:e] with each argument in a line, aligned by the colons;
/// nil when it has less than two. The column is that of the bracket.
+ (nullable NSString *)expandedMessage:(NSString *)message column:(NSUInteger)column;

@end

NS_ASSUME_NONNULL_END
