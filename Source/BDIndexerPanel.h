/*
   Project: Builder
   Module:  BDIndexerPanel

   Copyright (C) 2020-2026 Andres Morales

   The Project Indexer panel.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDProjectPanel.h"

NS_ASSUME_NONNULL_BEGIN

@interface BDIndexerPanel : BDProjectPanel
- (void)indexProject:(nullable id)sender;
- (void)indexFile:(nullable id)sender;
- (void)purge:(nullable id)sender;
@end

NS_ASSUME_NONNULL_END
