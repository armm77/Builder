#
# GNUmakefile — Builder
#
# Copyright (C) 2020-2026 Andres Morales
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 2 of the License, or
# (at your option) any later version.
#
# ARC build (Automatic Reference Counting)
#
# Build:        gmake
# Install:      gmake install
# Clean:        gmake clean
#

GNUSTEP_INSTALLATION_DOMAIN = LOCAL

# Without the environment of GNUstep it is loaded (GNUstep.sh) and gmake runs
# again with it.
ifeq ($(GNUSTEP_MAKEFILES),)

# Only once: if it is still empty after GNUstep.sh, gmake must not call itself again.
ifneq ($(GNUSTEP_SH_LOADED),)
  $(error GNUSTEP_MAKEFILES is empty, also after loading GNUstep.sh. Do not give it empty to gmake)
endif

GNUSTEP_SH := $(firstword $(wildcard $(addsuffix /GNUstep.sh,/Developer/Makefiles \
  /usr/NextSpace/Makefiles /usr/local/NextSpace/Makefiles)))
ifeq ($(GNUSTEP_SH),)
  $(error GNUstep was not found. Install NEXTSPACE (https://github.com/trunkmaster/nextspace), \
    or load its GNUstep.sh before gmake)
endif

GOALS := $(if $(MAKECMDGOALS),$(MAKECMDGOALS),all)
.PHONY: $(GOALS) with-gnustep
$(GOALS): with-gnustep ; 
with-gnustep:
	@. $(GNUSTEP_SH) && GNUSTEP_SH_LOADED=yes $(MAKE) --no-print-directory $(MAKECMDGOALS)

else

include $(GNUSTEP_MAKEFILES)/common.make

VERSION      = 0.1.0
PACKAGE_NAME = Builder
APP_NAME     = Builder

Builder_PRINCIPAL_CLASS = NSApplication

Builder_HEADER_FILES = $(wildcard Source/*.h)
Builder_OBJC_FILES   = $(wildcard Source/*.m)

# The application icon, the drawing of the Info Panel and the templates of new
# projects; and optional artwork (not in the repository): NeXTImages/.
# appicon.tiff, the icon of the application, must hold one colour image with alpha (RGBA):
# the published libwraster of NEXTSPACE overruns its memory with another one, and
# Workspace ends when the application is opened with a double click.
Builder_RESOURCE_FILES = $(wildcard Resources/*.tiff) Resources/Templates Help \
	$(filter-out %/appicon.tiff,$(wildcard NeXTImages/*.tiff))
Builder_APPLICATION_ICON = appicon.tiff

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/application.make

-include GNUmakefile.postamble

endif # GNUSTEP_MAKEFILES
