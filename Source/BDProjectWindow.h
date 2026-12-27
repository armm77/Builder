/*
   Project: Builder
   Module:  BDProjectWindow

   Copyright (C) 2020-2026 Andres Morales

   The window of a project: the tool bar, the browser of its files and the editor.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <AppKit/AppKit.h>

@class BDProject, BDBuildPanel, BDEditor, BDBreakpoints, BDIndex;


NS_ASSUME_NONNULL_BEGIN

/// A project was opened or closed.
extern NSString *const BDProjectWindowsDidChangeNotification;

@interface BDProjectWindow : NSObject <NSWindowDelegate, NSBrowserDelegate, NSSplitViewDelegate>

+ (NSArray<BDProjectWindow *> *)all;
/// That of the key or main window, or the last one used.
+ (nullable BDProjectWindow *)current;
+ (void)openProject:(BDProject *)project;

@property (nonatomic, readonly) BDProject *project;
/// That of the selection: the same one, or a subproject.
@property (nonatomic, readonly) BDProject *selectedProject;
@property (nonatomic, readonly) NSWindow *window;
@property (nonatomic, readonly) BDBreakpoints *breakpoints;
@property (nonatomic, readonly) BDIndex *index;
@property (nonatomic, readonly) BDBuildPanel *buildPanel;
/// The one in use: that of the window, or of a file in a window of its own.
@property (nonatomic, readonly, nullable) BDEditor *editor;
@property (nonatomic, readonly) NSArray<NSString *> *selectedFiles;
/// In the order chosen for the Loaded Files panel.
@property (nonatomic, readonly) NSArray<BDEditor *> *loadedEditors;

/// Opens it, though it is not of the project; a line of 0 is none.
- (nullable BDEditor *)showFileAtPath:(NSString *)path line:(NSUInteger)line message:(nullable NSString *)message;
/// A line of text under the tool bar.
- (void)say:(NSString *)text;
/// Opens it without showing it.
- (nullable BDEditor *)loadFileAtPath:(NSString *)path;
/// As it is here, though it is not saved.
- (nullable NSString *)textOfFileAtPath:(NSString *)path;
- (void)fileAtPath:(NSString *)path movedTo:(NSString *)newPath;
/// Asks what to do with the files modified; NO to cancel. For "build" or "close".
- (BOOL)saveModifiedFilesFor:(NSString *)purpose;
- (BOOL)validateMenuItem:(NSMenuItem *)item;

- (void)showBuildPanel:(nullable id)sender;
- (void)buildProject:(nullable id)sender;
- (void)stopBuild:(nullable id)sender;
- (void)cleanProject:(nullable id)sender;
- (void)nextError:(nullable id)sender;
- (void)previousError:(nullable id)sender;
- (void)saveProject:(nullable id)sender;
- (void)addFiles:(nullable id)sender;
- (void)saveFiles:(nullable id)sender;
- (void)removeFiles:(nullable id)sender;
- (void)newSubproject:(nullable id)sender;
- (void)addSubprojects:(nullable id)sender;
- (void)showLauncher:(nullable id)sender;
- (void)runProgram:(nullable id)sender;
- (void)debugProgram:(nullable id)sender;
- (void)showIndexer:(nullable id)sender;
- (void)purgeIndices:(nullable id)sender;
- (void)indexProject:(nullable id)sender;
- (void)indexFile:(nullable id)sender;
/// The next click on a word shows what it is.
- (void)askWhatIs:(nullable id)sender;
- (void)newInProject:(nullable id)sender;
- (void)saveFile:(nullable id)sender;
- (void)revertFile:(nullable id)sender;
- (void)closeFile:(nullable id)sender;
- (void)undoEdit:(nullable id)sender;
- (void)redoEdit:(nullable id)sender;
- (void)shiftLeft:(nullable id)sender;
- (void)shiftRight:(nullable id)sender;
- (void)indentLines:(nullable id)sender;
- (void)compressWhitespace:(nullable id)sender;
- (void)expandMessage:(nullable id)sender;
- (void)completeCode:(nullable id)sender;
- (void)openDefinition:(nullable id)sender;
- (void)commentLines:(nullable id)sender;
- (void)duplicateLines:(nullable id)sender;
- (void)moveLinesUp:(nullable id)sender;
- (void)moveLinesDown:(nullable id)sender;
/// Those found while typing.
- (void)nextProblem:(nullable id)sender;
- (void)previousProblem:(nullable id)sender;
- (void)fixProblem:(nullable id)sender;
- (void)saveFileAs:(nullable id)sender;
- (void)saveFileTo:(nullable id)sender;
- (void)splitView:(nullable id)sender;
- (void)maximizeView:(nullable id)sender;
- (void)tearOff:(nullable id)sender;
- (void)openQuickly:(nullable id)sender;
- (void)renameFile:(nullable id)sender;
- (void)newUntitled:(nullable id)sender;
- (void)goToLineNumber:(nullable id)sender;
- (void)jumpToSelection:(nullable id)sender;
- (void)showManPage:(nullable id)sender;
- (void)makeRichText:(nullable id)sender;
- (void)toggleToolBar:(nullable id)sender;
- (void)showInspector:(nullable id)sender;
- (void)showFindPanel:(nullable id)sender;
- (void)findReferences:(nullable id)sender;
- (void)findDefinitions:(nullable id)sender;
- (void)findText:(nullable id)sender;
- (void)findRegularExpression:(nullable id)sender;
- (void)nextMatch:(nullable id)sender;
- (void)previousMatch:(nullable id)sender;
- (void)showLoadedFiles:(nullable id)sender;
- (void)sortFilesByTime:(nullable id)sender;
- (void)sortFilesByName:(nullable id)sender;
- (void)nextFile:(nullable id)sender;
- (void)previousFile:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END
