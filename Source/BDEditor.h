/*
   Project: Builder
   Module:  BDEditor

   Copyright (C) 2020-2026 Andres Morales

   A file open for editing: its text, coloured, and the views that show it. Each file
   keeps its selection, scroll position and undo.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <AppKit/AppKit.h>
#import "BDSource.h"

@class BDBreakpoints;

NS_ASSUME_NONNULL_BEGIN

extern NSString *const BDEditorStateDidChangeNotification;

@interface BDEditor : NSObject <NSTextViewDelegate>

/// The next click on a text looks for the word there: this is called with it.
/// Nil to stop waiting for it.
+ (void)askForWord:(nullable void (^)(BDEditor *editor, NSString *word))found;
+ (BOOL)asksForWord;

/// Nil when the file cannot be read as text.
- (nullable instancetype)initWithPath:(NSString *)path;
/// Empty; it is not on the disk until it gets a name.
- (instancetype)initUntitledWithPath:(NSString *)path;

+ (BOOL)canEditFile:(NSString *)path;
+ (NSArray<BDSymbol *> *)symbolsOfFile:(NSString *)path;

@property (nonatomic, copy) NSString *path;
@property (nonatomic, readonly) BOOL untitled;
/// It has fonts and styles, and is written as RTF.
@property (nonatomic, readonly) BOOL rich;
- (void)makeRich;

/// The one of the project window, a second one when it is split, and more for
/// windows of their own; the last ones are closed with closeView:.
@property (nonatomic, readonly) NSScrollView *view;
@property (nonatomic, readonly) NSScrollView *secondView;
- (NSScrollView *)newView;
- (void)closeView:(NSScrollView *)view;
/// That of the last view used.
@property (nonatomic, readonly) NSTextView *textView;
@property (nonatomic, readonly) NSUndoManager *undoManager;
@property (nonatomic, readonly) NSString *text;

@property (nonatomic, readonly, getter=isModified) BOOL modified;
/// The file was written by something else after it was read.
@property (nonatomic, readonly) BOOL changedOnDisk;
@property (nonatomic, readonly) NSArray<BDSymbol *> *symbols;
/// Spaces, tabs and ends of lines are seen, in all the files.
+ (BOOL)showsInvisibles;
+ (void)setShowsInvisibles:(BOOL)shows;

- (BOOL)save;
- (BOOL)writeToPath:(NSString *)path;
- (BOOL)revert;
- (void)goToLine:(NSUInteger)line;
- (void)selectRange:(NSRange)range;
/// Marks the line of an error, until the text is changed or it is nil.
- (void)showMessage:(nullable NSString *)message atLine:(NSUInteger)line;
/// The selection, or the word at the insertion point.
@property (nonatomic, readonly) NSString *selectedWord;

/// Those of its project, shown in a margin at the left while the debugger is on.
@property (nonatomic, strong, nullable) BDBreakpoints *breakpoints;

- (void)replaceRange:(NSRange)range withString:(NSString *)string;
- (void)shiftSelection:(BOOL)right;
- (void)indentSelection;
- (void)compressWhitespace;
- (BOOL)expandMessage;

@end

NS_ASSUME_NONNULL_END
