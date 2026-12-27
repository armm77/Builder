# Builder 0.1.0

Development environment for GNUstep and NEXTSPACE on FreeBSD and GNU/Linux (X11).
It manages the files of a program, edits them, builds them and takes you to the errors, runs the program and debugs it.

This application is intended to be a recreation of **Project Builder** 4.2, created by NeXT Software for [OPENSTEP](https://en.wikipedia.org/wiki/OpenStep). It goes together with **Designer**, which draws the interfaces, as Interface Builder did.

---

## Features

* **Projects:** Application, Framework, Library, Loadable Bundle, Palette, Tool, Component and Aggregate, with subprojects inside other ones. Builder writes the `GNUmakefile` from the project.
* **Browser:** categories, files, and the classes, methods and functions of each file.
* **Editor:** syntax colors, indentation, undo for each file, two views of a file, windows of its own; any font, light and dark themes, line numbers, matching brackets, commands for lines, and saving by time for who wants it.
* **Completion:** names, messages and their arguments, while you type.
* **Checking:** errors and warnings while you type, with the fixes that the compiler proposes.
* **Project Find:** definitions, references, text and regular expressions, with replacing.
* **Index:** click a name to go to its definition, in the project or in the headers of the system, or to its manual page.
* **Build:** list of errors and warnings of each file; click one to go to its line.
* **Launch and debug:** a terminal for the program, options, breakpoints in the margin, stack and values, with `lldb`.
* **Inspector:** attributes of the build, of the project and of each file.
* **Projects of OPENSTEP:** see below.

---

## Platform

* FreeBSD (X11) with NEXTSPACE: developed and tested on it.
* GNU/Linux (X11) with NEXTSPACE: tested on Debian 13 and Fedora 44.

---

## Requirements

| Dependency | Version | Notes |
|---|---|---|
| GNUstep | — | The one of NEXTSPACE: make, base, gui and back |
| DesktopKit | 0.6 | NEXTSPACE — panels, alerts and help |
| SystemKit | 0.3 | NEXTSPACE — required by DesktopKit |
| libobjc2 | ≥ 2.0 | ARC runtime |
| clang | — | The compiler of all the NEXTSPACE applications |
| GNU make | — | `gmake` in FreeBSD, `make` in GNU/Linux |
| lldb | — | Optional, to debug. In FreeBSD, from the `llvm19` package: with the one of FreeBSD 15, Print Object does not work |
| Designer | — | Optional: opens the interfaces |

---

## Building

```sh
# Build (the environment of GNUstep is loaded if it is not)
gmake

# Install to /Applications
sudo gmake install
```

On GNU/Linux type `make` where it says `gmake`.

### Launching

```sh
# From terminal
openapp Builder.app

# From NEXTSPACE Workspace — double-click the application or a PB.project
```

---

## Projects of OPENSTEP

Builder opens the `PB.project` files of Project Builder and keeps in them what belongs to OPENSTEP and Windows.

1. Open the `PB.project`. The `GNUmakefile` of each project and subproject is written when it is built.
2. Double-click each interface (`.nib`) to open it in Designer, and save it: a `.gorm` is made beside it, and the project is built with it.
3. A source with accents is read and saved with the encoding it had: UTF-8, Latin 1 or NEXTSTEP.

The code itself is not changed: what OPENSTEP had and GNUstep does not have to be ported by hand.

---

## Architecture

```
Builder/
├── Source/
│   ├── BDAppDelegate        Application delegate and menus.
│   ├── BDProject            PB.project: reads and writes it, and makes the
│   │                        GNUmakefile of each type of project.
│   ├── BDProjectWindow      Window of a project: tool bar, browser, editor.
│   ├── BDEditor             Editor of a file, with its encoding.
│   ├── BDTheme              Light and dark colors of the text.
│   ├── BDCompiler           Asks clang for problems and completions.
│   ├── BDCompletionList     List of what may be written.
│   ├── BDSource             Symbols, colors and indentation of a source.
│   ├── BDIndex              Index of the project and of the system headers.
│   ├── BDProjectPanel       Base of the panels that belong to a project:
│   │     BDFindPanel, BDInspector, BDLaunchPanel, BDLaunchOptions,
│   │     BDLoadedFilesPanel, BDIndexerPanel, BDTaskInspector
│   ├── BDBuildPanel         Runs gmake and lists the errors.
│   ├── BDTerminal           Pseudo-terminal of the program that runs.
│   ├── BDConsole            Text view for what it writes and reads.
│   ├── BDDebugger           Talks to lldb.
│   ├── BDBreakpoints        Breakpoints of the project.
│   ├── BDPreferences        Preferences panel.
│   └── BDInfoPanel          Info panel.
├── DebugHelper/             Library loaded in the debugged program (see notes).
├── Screenshots/             Images of this file.
├── Resources/               Icon, art of the info panel, project templates.
├── HelpSource/              Text of the help.
└── Help/                    The help, made with `gmake help`.
```

---

## Technical notes

**Memory management — ARC**
Automatic Reference Counting (`-fobjc-arc`) with libobjc2.

**Makefiles**
Do not edit a generated `GNUmakefile`: Builder writes it again. Your own settings go in `GNUmakefile.preamble` and your own rules in `GNUmakefile.postamble`.

**Completion and checking**
`clang` does both, so there is nothing more to install. The options of each file are those that `gmake -n` shows, and the texts not saved are given to it as temporary files. As with a build, the makefiles of the project are read: this begins when a file is changed, not when the project opens.

**Debugging on FreeBSD 15**
`lldb` calls the wrong `mmap` and cannot evaluate expressions. `DebugHelper/helper.c` is loaded in the debugged program to mend it. Another debugger can be chosen:

```sh
defaults write Builder BDDebugger /usr/local/bin/lldb19
```

**Artwork**
The images are in `Resources/`. A TIFF with the same name in `NeXTImages/`, that git ignores, is used in place of the one of `Resources/`. The icon of the application (`appicon.tiff`) must hold one RGBA image: Workspace fails with another kind.

**Help**
Edit `HelpSource/help.txt` and run `gmake help`.

---

## Not done yet

* Undo Region.

---

## Acknowledgments

* **NeXT Software, Inc.**, for Project Builder and for the icon and drawings of its look, which belong to their owners.
* [GNUstep](https://github.com/gnustep): to all the [developers](https://github.com/orgs/gnustep/people) who have contributed to the project and to others who do not appear in the list of members but have still contributed.
* [NEXTSPACE](https://github.com/trunkmaster/nextspace): to [Sergii Stoian](https://github.com/trunkmaster) for his project and recreating the desktop again.

### Examples

![The window of a project](Screenshots/Project.png)

![An error found when building](Screenshots/Build.png)

![A value while debugging](Screenshots/Debug.png)

---

## License

GNU General Public License v2 or later. See `LICENSE`.
