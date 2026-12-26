/*
   Project: Builder
   Module:  BDTaskWatch

   Copyright (C) 2020-2026 Andres Morales

   Has the end of a task told when it happens. GNUstep finds out only when
   something else, as the mouse, wakes the run loop.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// For a task just launched. NSTaskDidTerminateNotification is posted as usual.
void BDWatchTask(NSTask *task);

NS_ASSUME_NONNULL_END
