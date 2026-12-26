/*
   Project: Builder
   Module:  DebugHelper

   Copyright (C) 2020-2026 Andres Morales

   Loaded into the programs that are debugged: it gives the debugger the
   description of an object, and a mmap() that it can find. (Since FreeBSD 15 the
   one of libc is only a reference to libsys, and lldb calls the wrong address:
   without this no expression that calls a function can be evaluated.)
   Plain C, without libraries: programs that do not use Objective-C load it too.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

// For RTLD_DEFAULT with the glibc of GNU/Linux.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>

#ifdef __FreeBSD__
#include <sys/syscall.h>
#include <unistd.h>

// Local: the debugger sees it, and the program goes on with its own.
static void *BDMap(void *address, size_t length, int protection, int flags, int file, off_t offset) __asm__("mmap");
__attribute__((used, noinline))
static void *BDMap(void *address, size_t length, int protection, int flags, int file, off_t offset) {
    return (void *)__syscall((quad_t)SYS_mmap, address, length, protection, flags, file, offset);
}
#endif

typedef void *(*Send)(void *, void *);

__attribute__((used, visibility("default")))
const char *BDDescriptionOf(void *object) {
    static char *text;
    if (!object) return "nil";
    Send send = (Send)dlsym(RTLD_DEFAULT, "objc_msgSend");
    void *(*selector)(const char *) = (void *(*)(const char *))dlsym(RTLD_DEFAULT, "sel_registerName");
    void *(*class)(const char *) = (void *(*)(const char *))dlsym(RTLD_DEFAULT, "objc_getClass");
    if (!send || !selector || !class) return "(this program does not use Objective-C)";
    void *pool = send(class("NSAutoreleasePool"), selector("new"));
    void *description = send(object, selector("description"));
    const char *characters = description ? (const char *)send(description, selector("UTF8String")) : NULL;
    free(text);
    text = strdup(characters ? characters : "(null)");
    send(pool, selector("release"));
    return text;
}
