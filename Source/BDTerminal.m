/*
   Project: Builder
   Module:  BDTerminal

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDTerminal.h"
#include <fcntl.h>
#include <termios.h>
#include <unistd.h>
#ifdef __FreeBSD__
#include <libutil.h>
#else
#include <pty.h>
#endif

@implementation BDTerminal {
    NSFileHandle *_master;
    NSMutableData *_rest;    // half a character
}

+ (BDTerminal *)terminal {
    int master, slave;
    char name[1024];
    struct termios mode;
    if (openpty(&master, &slave, name, NULL, NULL)) return nil;
    fcntl(master, F_SETFD, FD_CLOEXEC);
    fcntl(slave, F_SETFD, FD_CLOEXEC);
    if (!tcgetattr(slave, &mode)) {
        mode.c_lflag &= ~ECHO;
        mode.c_oflag &= ~OPOST;
        tcsetattr(slave, TCSANOW, &mode);
    }
    BDTerminal *terminal = [[BDTerminal alloc] init];
    terminal->_path = @(name);
    // Kept open here: the terminal goes on when a program ends.
    terminal->_side = [[NSFileHandle alloc] initWithFileDescriptor:slave closeOnDealloc:YES];
    terminal->_master = [[NSFileHandle alloc] initWithFileDescriptor:master closeOnDealloc:YES];
    terminal->_rest = [NSMutableData data];
    [[NSNotificationCenter defaultCenter] addObserver:terminal selector:@selector(_read:)
                                                 name:NSFileHandleReadCompletionNotification object:terminal->_master];
    [terminal->_master readInBackgroundAndNotify];
    return terminal;
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)_read:(NSNotification *)note {
    NSData *data = [note userInfo][NSFileHandleNotificationDataItem];
    if (![data length]) return;
    [_rest appendData:data];
    // The bytes of a character may come in two times.
    const unsigned char *bytes = [_rest bytes];
    NSUInteger length = [_rest length], start = length;
    while (start > 0 && length - start < 3 && (bytes[start - 1] & 0xC0) == 0x80) start--;
    if (start > 0 && bytes[start - 1] >= 0xC0) {
        NSUInteger size = bytes[start - 1] >= 0xF0 ? 4 : bytes[start - 1] >= 0xE0 ? 3 : 2;
        if (length - start + 1 < size) length = start - 1;
    }
    NSData *whole = [_rest subdataWithRange:NSMakeRange(0, length)];
    [_rest replaceBytesInRange:NSMakeRange(0, length) withBytes:NULL length:0];
    NSString *text = [[NSString alloc] initWithData:whole encoding:NSUTF8StringEncoding]
        ?: [[NSString alloc] initWithData:whole encoding:NSISOLatin1StringEncoding];
    if ([text length] && _written) _written(text);
    [_master readInBackgroundAndNotify];
}

- (void)type:(NSString *)line {
    NSData *data = [[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
    const char *bytes = [data bytes];
    NSUInteger left = [data length];
    while (left) {
        ssize_t n = write([_master fileDescriptor], bytes, left);
        if (n <= 0) return;
        bytes += n;
        left -= n;
    }
}

@end
