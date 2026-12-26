/*
   Project: Builder
   Module:  BDTaskWatch

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDTaskWatch.h"

@interface BDTaskWatch : NSObject
@end

@implementation BDTaskWatch {
    NSTask *_task;
    int _left;    // turns of the run loop the notification needs once it ended
}

- (instancetype)initWithTask:(NSTask *)task {
    if ((self = [super init])) {
        _task = task;
        _left = 3;
    }
    return self;
}

- (void)_look:(NSTimer *)timer {
    // To ask is what makes the task notice its end.
    if (![_task isRunning] && --_left < 0) [timer invalidate];
}

@end

void BDWatchTask(NSTask *task) {
    // The timer keeps the watch until the task ends.
    [NSTimer scheduledTimerWithTimeInterval:0.2 target:[[BDTaskWatch alloc] initWithTask:task]
                                   selector:@selector(_look:) userInfo:nil repeats:YES];
}
