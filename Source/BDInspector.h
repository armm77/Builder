/*
   Project: Builder
   Module:  BDInspector

   Copyright (C) 2020-2026 Andres Morales

   The Project Inspector: attributes of the build, of the project and of the
   selected file.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDProjectPanel.h"

NS_ASSUME_NONNULL_BEGIN

@interface BDInspector : BDProjectPanel
/// The project or the selected file changed.
- (void)reload;
@end

NS_ASSUME_NONNULL_END
