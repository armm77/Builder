/*
   Project: Builder
   Module:  BDFindPanel

   Copyright (C) 2020-2026 Andres Morales

   The Project Find panel: definitions, references, text and regular expressions
   in the files of the project.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDProjectPanel.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, BDFindMode) { BDFindDefinitions, BDFindReferences, BDFindText, BDFindRegularExpression };

@interface BDFindPanel : BDProjectPanel
/// Shows the panel and finds it; an empty text only shows it.
- (void)find:(NSString *)text mode:(BDFindMode)mode;
/// 1 for the next match, -1 for the previous one.
- (void)goToMatch:(NSInteger)step;
@property (nonatomic, readonly) BOOL hasMatches;
@end

NS_ASSUME_NONNULL_END
