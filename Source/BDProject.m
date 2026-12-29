/*
   Project: Builder
   Module:  BDProject

   Copyright (C) 2020-2026 Andres Morales

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#import "BDProject.h"

NSString *const BDProjectDidChangeNotification = @"BDProjectDidChangeNotification";

@implementation BDProject {
    NSString *_folder;
    NSMutableDictionary *_attributes;
    NSMutableDictionary<NSString *, BDProject *> *_subprojects;    // those read, by folder
}

#pragma mark Types and categories

+ (NSArray *)types {
    return @[ @"Aggregate", @"Application", @"Framework", @"Library", @"Loadable Bundle", @"Palette", @"Tool" ];
}

// The objects of a component are linked into the project that has it.
+ (NSArray *)subprojectTypes {
    return @[ @"Aggregate", @"Application", @"Component", @"Framework", @"Library", @"Loadable Bundle",
              @"Palette", @"Tool" ];
}

// Key, title, icon and extensions.
static NSArray *BDCategoryTable(void) {
    static NSArray *table;
    if (!table) {
        table = @[
            @[ @"CLASSES", @"Classes", @"classSuitcase", @"m mm" ],
            @[ @"H_FILES", @"Headers", @"headerSuitcase", @"h hh hpp" ],
            @[ @"OTHER_LINKED", @"Other Sources", @"genericSuitcase", @"c cc cpp cxx s" ],
            @[ @"INTERFACES", @"Interfaces", @"nibSuitcase", @"gorm nib xib" ],
            @[ @"IMAGES", @"Images", @"iconSuitcase", @"tiff tif png jpg jpeg gif eps ico" ],
            @[ @"OTHER_RESOURCES", @"Other Resources", @"otherSuitcase",
               @"strings plist rtf rtfd wav snd aiff au" ],
            @[ @"SUBPROJECTS", @"Subprojects", @"subprojectSuitcase", @"subproj" ],
            @[ @"HELP_RESOURCES", @"Context Help", @"helpSuitcase", @"" ],
            @[ @"OTHER_SOURCES", @"Supporting Files", @"genericSuitcase", @"" ],
            @[ @"OTHER_LIBS", @"Libraries", @"librarySuitcase", @"a so" ],
            @[ @"FRAMEWORKS", @"Frameworks", @"librarySuitcase", @"framework" ],
        ];
    }
    return table;
}

static NSArray *BDCategoryRow(NSString *category) {
    for (NSArray *row in BDCategoryTable()) {
        if ([row[0] isEqualToString:category]) return row;
    }
    return nil;
}

+ (NSArray *)categories {
    static NSMutableArray *keys;
    if (!keys) {
        keys = [NSMutableArray array];
        for (NSArray *row in BDCategoryTable()) [keys addObject:row[0]];
    }
    return keys;
}

+ (NSString *)titleOfCategory:(NSString *)category { return BDCategoryRow(category)[1] ?: category; }
+ (NSString *)suitcaseOfCategory:(NSString *)category { return BDCategoryRow(category)[2]; }

+ (NSString *)categoryForFile:(NSString *)name {
    NSString *extension = [[name pathExtension] lowercaseString];
    if ([[name lastPathComponent] hasSuffix:@"main.m"]) return @"OTHER_LINKED";
    if ([extension length]) {
        for (NSArray *row in BDCategoryTable()) {
            if ([[row[3] componentsSeparatedByString:@" "] containsObject:extension]) return row[0];
        }
    }
    return @"OTHER_SOURCES";
}

#pragma mark Opening

- (instancetype)_initWithFolder:(NSString *)folder attributes:(NSDictionary *)attributes {
    if ((self = [super init])) {
        _folder = [folder copy];
        _subprojects = [NSMutableDictionary dictionary];
        _attributes = [attributes mutableCopy];
        // The tables may be changed.
        NSMutableDictionary *files = [NSMutableDictionary dictionary];
        NSDictionary *table = attributes[@"FILESTABLE"];
        if ([table isKindOfClass:[NSDictionary class]]) {
            for (NSString *key in table) {
                if ([table[key] isKindOfClass:[NSArray class]]) files[key] = [table[key] mutableCopy];
            }
        }
        _attributes[@"FILESTABLE"] = files;
        NSDictionary *localizable = attributes[@"LOCALIZABLE_FILES"];
        _attributes[@"LOCALIZABLE_FILES"] =
            [localizable isKindOfClass:[NSDictionary class]] ? [localizable mutableCopy]
                                                             : [NSMutableDictionary dictionary];
    }
    return self;
}

+ (BDProject *)projectWithPath:(NSString *)path error:(NSString **)error {
    BOOL isFolder = NO;
    path = [[path stringByStandardizingPath] stringByResolvingSymlinksInPath];
    if ([[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isFolder] && isFolder) {
        path = [path stringByAppendingPathComponent:@"PB.project"];
    }
    NSDictionary *attributes = nil;
    @try {
        attributes = [NSDictionary dictionaryWithContentsOfFile:path];
    } @catch (NSException *exception) {
        attributes = nil;
    }
    if (!attributes[@"PROJECTNAME"]) {
        *error = [NSString stringWithFormat:@"%@ is not a project.", path];
        return nil;
    }
    return [[self alloc] _initWithFolder:[path stringByDeletingLastPathComponent]
                              attributes:attributes];
}

#pragma mark New projects

// The title of the main menu, in the archive of the template: the number of
// characters twice and the characters, of 16 bits. It gets the project's name.
static void BDSetMenuTitle(NSString *gorm, NSString *name) {
    NSString *path = [gorm stringByAppendingPathComponent:@"objects.gorm"];
    NSMutableData *data = [NSMutableData dataWithContentsOfFile:path];
    NSData *(^archived)(NSString *) = ^(NSString *text) {
        uint32_t count = NSSwapHostIntToBig((uint32_t)[text length]);
        NSMutableData *bytes = [NSMutableData dataWithBytes:"\x26" length:1];
        [bytes appendBytes:&count length:4];
        [bytes appendBytes:"\x25\0\0\0\x0a\x15" length:6];
        [bytes appendBytes:&count length:4];
        [bytes appendBytes:"\x04" length:1];
        [bytes appendData:[text dataUsingEncoding:NSUTF16BigEndianStringEncoding]];
        return bytes;
    };
    NSRange r = [data rangeOfData:archived(@"NewApplication") options:0 range:NSMakeRange(0, [data length])];
    if (!r.length) return;
    NSData *title = archived(name);
    [data replaceBytesInRange:r withBytes:[title bytes] length:[title length]];
    [data writeToFile:path atomically:YES];
}

static BOOL BDWrite(NSString *text, NSString *path) {
    return [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}

+ (BDProject *)createProjectAtPath:(NSString *)folder type:(NSString *)type error:(NSString **)error {
    NSFileManager *manager = [NSFileManager defaultManager];
    NSString *name = [folder lastPathComponent];
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-+"];
    if (![name length] || [name rangeOfCharacterFromSet:[allowed invertedSet]].length) {
        *error = @"The name of a project may have only letters, digits, and the signs _ - +.";
        return nil;
    }
    if ([manager fileExistsAtPath:folder]) {
        *error = [NSString stringWithFormat:@"%@ already exists.", folder];
        return nil;
    }
    if (![manager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]) {
        *error = [NSString stringWithFormat:@"The folder %@ could not be created.", folder];
        return nil;
    }
    BOOL application = [type isEqualToString:@"Application"];
    BOOL tool = [type isEqualToString:@"Tool"];
    BOOL aggregate = [type isEqualToString:@"Aggregate"], palette = [type isEqualToString:@"Palette"];
    NSMutableDictionary *files = [NSMutableDictionary dictionary];
    files[@"OTHER_SOURCES"] = [@[ @"GNUmakefile.preamble", @"GNUmakefile", @"GNUmakefile.postamble" ] mutableCopy];
    BOOL graphic = application || palette || [@[ @"Loadable Bundle", @"Component" ] containsObject:type];
    if (!aggregate) {
        files[@"FRAMEWORKS"] = [(graphic ? @[ @"AppKit.framework", @"Foundation.framework" ]
                                         : @[ @"Foundation.framework" ]) mutableCopy];
    }
    NSMutableDictionary *attributes = [@{
        @"PROJECTNAME" : name, @"PROJECTTYPE" : type, @"PROJECTVERSION" : @"2.6",
        @"LANGUAGE" : @"English", @"FILESTABLE" : files, @"GNUSTEP_BUILDTOOL" : @"gmake",
    } mutableCopy];
    NSString *(^at)(NSString *) = ^(NSString *file) { return [folder stringByAppendingPathComponent:file]; };

    BDWrite(@"#\n# GNUmakefile.preamble: your settings, read before those of gnustep-make.\n#\n\n"
             "ADDITIONAL_OBJCFLAGS += -Wall\n", at(@"GNUmakefile.preamble"));
    BDWrite(@"#\n# GNUmakefile.postamble: your rules, read after those of gnustep-make.\n#\n",
            at(@"GNUmakefile.postamble"));

    if (application || tool) {
        NSString *main = [name stringByAppendingString:@"_main.m"];
        BDWrite(application ? @"#import <AppKit/AppKit.h>\n\n"
                               "int main(int argc, const char *argv[]) {\n"
                               "    return NSApplicationMain(argc, argv);\n}\n"
                            : @"#import <Foundation/Foundation.h>\n\n"
                               "int main(int argc, const char *argv[]) {\n"
                               "    @autoreleasepool {\n"
                               "        NSLog(@\"Hello, World!\");\n"
                               "    }\n"
                               "    return 0;\n}\n", at(main));
        files[@"OTHER_LINKED"] = [@[ main ] mutableCopy];
    }
    if (application) {
        attributes[@"APPCLASS"] = @"NSApplication";
        NSString *gorm = [name stringByAppendingPathExtension:@"gorm"];
        NSString *template = [[NSBundle mainBundle] pathForResource:@"Application" ofType:@"gorm"
                                                        inDirectory:@"Templates"];
        NSString *language = at(@"English.lproj");
        [manager createDirectoryAtPath:language withIntermediateDirectories:YES attributes:nil error:NULL];
        if (template && [manager copyItemAtPath:template
                                         toPath:[language stringByAppendingPathComponent:gorm] error:NULL]) {
            BDSetMenuTitle([language stringByAppendingPathComponent:gorm], name);
            files[@"INTERFACES"] = [@[ gorm ] mutableCopy];
            attributes[@"LOCALIZABLE_FILES"] = @{ gorm : gorm };
            attributes[@"GNUSTEP_MAINNIB"] = gorm;
        }
    }
    BDProject *project = [[self alloc] _initWithFolder:folder attributes:attributes];
    if (palette) {
        // The class that Designer asks for the objects of the palette: the class
        // methods of its DSPaletteProvider protocol.
        BDWrite([NSString stringWithFormat:@"#import <AppKit/AppKit.h>\n\n"
                                            "// Designer asks this class for the objects of the palette.\n"
                                            "@interface %@ : NSObject\n\n"
                                            "+ (NSString *)paletteName;\n"
                                            "+ (NSArray *)paletteItems;\n"
                                            "// The palette is 300 x 200, from its bottom left corner.\n"
                                            "+ (NSRect)frameForPaletteItem:(NSString *)item;\n"
                                            "+ (NSView *)createViewForPaletteItem:(NSString *)item;\n\n@end\n", name],
                at([name stringByAppendingString:@".h"]));
        BDWrite([NSString stringWithFormat:@"#import \"%@.h\"\n\n@implementation %@\n\n"
                                            "+ (NSString *)paletteName { return @\"%@\"; }\n"
                                            "+ (NSArray *)paletteItems { return [NSArray arrayWithObject:@\"Button\"]; }\n\n"
                                            "+ (NSRect)frameForPaletteItem:(NSString *)item {\n"
                                            "    return NSMakeRect(100, 88, 100, 24);\n}\n\n"
                                            "+ (NSView *)createViewForPaletteItem:(NSString *)item {\n"
                                            "    NSButton *button = [[NSButton alloc] initWithFrame:[self frameForPaletteItem:item]];\n"
                                            "    [button setTitle:item];\n"
                                            "    return [button autorelease];\n}\n\n@end\n",
                                           name, name, name], at([name stringByAppendingString:@".m"]));
        [project _insertFile:[name stringByAppendingString:@".h"] category:@"H_FILES"];
        [project _insertFile:[name stringByAppendingString:@".m"] category:@"CLASSES"];
    }
    if (!application && !tool && !aggregate && !palette) {
        [project createFileNamed:[name stringByAppendingString:@".m"] withHeader:YES error:error];
        if (![type hasSuffix:@"Bundle"] && ![type isEqualToString:@"Component"]) {
            [project setAttribute:@[ [name stringByAppendingString:@".h"] ] forKey:@"PUBLIC_HEADERS"];
        }
    }
    if (![project save]) {
        *error = [NSString stringWithFormat:@"The project could not be written in %@.", folder];
        return nil;
    }
    return project;
}

#pragma mark Building

+ (NSString *)makefilesFolder {
    NSString *known = [[NSProcessInfo processInfo] environment][@"GNUSTEP_MAKEFILES"];
    if ([known length]) return known;
    for (NSString *folder in @[ @"/Developer/Makefiles", @"/usr/NextSpace/Makefiles", @"/usr/local/NextSpace/Makefiles" ]) {
        if ([[NSFileManager defaultManager] fileExistsAtPath:[folder stringByAppendingPathComponent:@"common.make"]]) return folder;
    }
    return nil;
}

+ (NSString *)pathOfBuildTool:(NSString *)tool {
    NSFileManager *manager = [NSFileManager defaultManager];
    if ([tool isAbsolutePath]) return [manager isExecutableFileAtPath:tool] ? tool : nil;
    NSString *path = [[[NSProcessInfo processInfo] environment][@"PATH"] ?: @""
        stringByAppendingString:@":/usr/local/bin:/usr/bin:/bin"];
    NSArray *names = @[ tool ];
#ifdef __linux__
    // There make is GNU make, and gmake may not be installed.
    if ([tool isEqualToString:@"gmake"]) names = @[ tool, @"make" ];
#endif
    for (NSString *name in names) {
        for (NSString *folder in [path componentsSeparatedByString:@":"]) {
            NSString *candidate = [folder stringByAppendingPathComponent:name];
            if ([folder length] && [manager isExecutableFileAtPath:candidate]) return candidate;
        }
    }
    return nil;
}

#pragma mark Attributes

- (NSString *)folder { return _folder; }
- (NSMutableDictionary *)attributes { return _attributes; }
- (NSString *)name { return _attributes[@"PROJECTNAME"]; }
- (NSString *)type { return _attributes[@"PROJECTTYPE"] ?: @"Application"; }
- (NSString *)buildTool {
    NSString *tool = _attributes[@"GNUSTEP_BUILDTOOL"];
    return [tool length] ? tool : @"gmake";
}

// The type in gnustep-make: variable, makefile and extension of the product.
- (NSArray *)_makeType {
    NSString *type = [self type];
    if ([type isEqualToString:@"Tool"]) return @[ @"TOOL_NAME", @"tool.make", @"" ];
    if ([type isEqualToString:@"Framework"]) return @[ @"FRAMEWORK_NAME", @"framework.make", @"framework" ];
    if ([type isEqualToString:@"Library"]) return @[ @"LIBRARY_NAME", @"library.make", @"" ];
    if ([type isEqualToString:@"Aggregate"]) return @[ @"", @"aggregate.make", @"" ];
    if ([type isEqualToString:@"Component"]) return @[ @"SUBPROJECT_NAME", @"subproject.make", @"" ];
    if ([type isEqualToString:@"Palette"]) return @[ @"PALETTE_NAME", @"palette.make", @"palette" ];
    if ([type hasSuffix:@"Bundle"]) return @[ @"BUNDLE_NAME", @"bundle.make", @"bundle" ];
    return @[ @"APP_NAME", @"application.make", @"app" ];
}

- (NSString *)productName {
    NSString *extension = [self _makeType][2];
    if ([[self type] isEqualToString:@"Library"]) return [@"lib" stringByAppendingString:[self name]];
    return [extension length] ? [[self name] stringByAppendingPathExtension:extension] : [self name];
}

- (NSString *)_buildFolder {
    NSString *folder = [_attributes[@"GNUSTEP_BUILDDIR"] stringByExpandingTildeInPath];
    if (![folder length]) return _folder;
    return [folder isAbsolutePath] ? folder : [_folder stringByAppendingPathComponent:folder];
}

- (NSString *)executablePath {
    NSString *type = [self type], *name = [self name];
    if ([type isEqualToString:@"Tool"]) {
        return [[[self _buildFolder] stringByAppendingPathComponent:@"obj"] stringByAppendingPathComponent:name];
    }
    if (![type isEqualToString:@"Application"]) return nil;
    return [[[self _buildFolder] stringByAppendingPathComponent:[self productName]] stringByAppendingPathComponent:name];
}

- (NSString *)libraryFolder {
    if ([[self type] isEqualToString:@"Library"]) return [[self _buildFolder] stringByAppendingPathComponent:@"obj"];
    if (![[self type] isEqualToString:@"Framework"]) return nil;
    return [[[self _buildFolder] stringByAppendingPathComponent:[self productName]]
        stringByAppendingPathComponent:@"Versions/Current"];
}

- (NSArray *)categories {
    return [[self type] isEqualToString:@"Aggregate"] ? @[ @"SUBPROJECTS", @"OTHER_SOURCES" ] : [BDProject categories];
}

#pragma mark Subprojects

- (BDProject *)root { return _parent ? _parent.root : self; }

- (BDProject *)subprojectNamed:(NSString *)name {
    if (!_subprojects[name]) {
        NSString *problem = nil;
        BDProject *project = [BDProject projectWithPath:[_folder stringByAppendingPathComponent:name] error:&problem];
        // A link to one of those that have it would never end.
        for (BDProject *above = self; above && project; above = above.parent) {
            if ([above.folder isEqualToString:project.folder]) project = nil;
        }
        if (!project) return nil;
        project->_parent = self;
        _subprojects[name] = project;
    }
    return _subprojects[name];
}

- (NSString *)nameOfSubproject:(BDProject *)project {
    for (NSString *name in [self filesInCategory:@"SUBPROJECTS"]) {
        if ([self subprojectNamed:name] == project) return name;
    }
    return nil;
}

- (NSArray *)subprojects {
    NSMutableArray *projects = [NSMutableArray array];
    for (NSString *name in [self filesInCategory:@"SUBPROJECTS"]) {
        BDProject *project = [self subprojectNamed:name];
        if (project) [projects addObject:project];
    }
    return projects;
}

- (NSArray *)family {
    NSMutableArray *projects = [NSMutableArray arrayWithObject:self];
    for (BDProject *project in [self subprojects]) [projects addObjectsFromArray:project.family];
    return projects;
}

- (BDProject *)createSubprojectNamed:(NSString *)name type:(NSString *)type error:(NSString **)error {
    if (![BDProject createProjectAtPath:[_folder stringByAppendingPathComponent:name] type:type error:error]) return nil;
    [self _insertFile:name category:@"SUBPROJECTS"];
    [self _changed];
    return [self subprojectNamed:name];
}

- (BDProject *)addSubprojectAtPath:(NSString *)path error:(NSString **)error {
    path = [[path stringByStandardizingPath] stringByResolvingSymlinksInPath];
    if ([[path lastPathComponent] isEqualToString:@"PB.project"]) path = [path stringByDeletingLastPathComponent];
    if (![BDProject projectWithPath:path error:error]) return nil;
    NSString *inside = [_folder stringByAppendingString:@"/"], *name = [path lastPathComponent];
    if ([path hasPrefix:inside]) name = [path substringFromIndex:[inside length]];
    else {
        if ([_folder isEqualToString:path] || [inside hasPrefix:[path stringByAppendingString:@"/"]]) {
            *error = [NSString stringWithFormat:@"%@ cannot be inside itself.", name];
            return nil;
        }
        NSString *target = [_folder stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] fileExistsAtPath:target]) {
            *error = [NSString stringWithFormat:@"The project folder already has a file named %@.", name];
            return nil;
        }
        if (![[NSFileManager defaultManager] copyItemAtPath:path toPath:target error:NULL]) {
            *error = [NSString stringWithFormat:@"%@ could not be copied into the project.", name];
            return nil;
        }
    }
    [self _insertFile:name category:@"SUBPROJECTS"];
    [self _changed];
    return [self subprojectNamed:name];
}

#pragma mark Files

- (NSArray *)filesInCategory:(NSString *)category {
    return _attributes[@"FILESTABLE"][category] ?: @[];
}

- (NSString *)pathOfFile:(NSString *)file {
    if ([file isAbsolutePath]) return file;
    NSString *path = [_folder stringByAppendingPathComponent:file];
    if (_attributes[@"LOCALIZABLE_FILES"][file]) {
        NSString *language = [_attributes[@"LANGUAGE"] ?: @"English" stringByAppendingPathExtension:@"lproj"];
        path = [[_folder stringByAppendingPathComponent:language] stringByAppendingPathComponent:file];
    }
    return path;
}

- (NSString *)categoryOfFile:(NSString *)file {
    for (NSString *category in [BDProject categories]) {
        if ([[self filesInCategory:category] containsObject:file]) return category;
    }
    return nil;
}

- (void)_changed {
    [self save];
    [[NSNotificationCenter defaultCenter] postNotificationName:BDProjectDidChangeNotification object:self];
}

- (void)_insertFile:(NSString *)file category:(NSString *)category {
    NSMutableDictionary *table = _attributes[@"FILESTABLE"];
    if (!table[category]) table[category] = [NSMutableArray array];
    if (![table[category] containsObject:file]) [table[category] addObject:file];
}

- (NSString *)addFileAtPath:(NSString *)path error:(NSString **)error {
    return [self addFileAtPath:path category:nil error:error];
}

- (NSString *)addFileAtPath:(NSString *)path category:(NSString *)suggested error:(NSString **)error {
    NSString *category = [BDProject categoryForFile:path];
    // A page or a text can be a resource or not: the person says it by selecting where it goes.
    NSArray *loose = @[ @"OTHER_RESOURCES", @"HELP_RESOURCES", @"OTHER_SOURCES" ];
    if ([loose containsObject:category] && [loose containsObject:suggested ?: @""]) category = suggested;
    NSString *name = [path lastPathComponent];
    if ([category isEqualToString:@"FRAMEWORKS"] || [category isEqualToString:@"OTHER_LIBS"]) {
        [self _insertFile:name category:category];
        [self _changed];
        return name;
    }
    path = [[path stringByStandardizingPath] stringByResolvingSymlinksInPath];
    NSString *inside = [_folder stringByAppendingString:@"/"];
    if ([path hasPrefix:inside]) {
        name = [path substringFromIndex:[inside length]];
        NSString *language = [[_attributes[@"LANGUAGE"] ?: @"English" stringByAppendingPathExtension:@"lproj"]
            stringByAppendingString:@"/"];
        if ([name hasPrefix:language]) {
            name = [name substringFromIndex:[language length]];
            _attributes[@"LOCALIZABLE_FILES"][name] = name;
        }
    } else {
        NSString *target = [_folder stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] fileExistsAtPath:target]) {
            *error = [NSString stringWithFormat:@"The project folder already has a file named %@.", name];
            return nil;
        }
        if (![[NSFileManager defaultManager] copyItemAtPath:path toPath:target error:NULL]) {
            *error = [NSString stringWithFormat:@"%@ could not be copied into the project.", name];
            return nil;
        }
    }
    [self _insertFile:name category:category];
    [self _changed];
    return name;
}

static NSArray *BDFileLists(void) { return @[ @"PUBLIC_HEADERS", @"PROJECT_HEADERS", @"PRECOMPILED_HEADERS" ]; }

- (void)removeFile:(NSString *)file {
    for (NSMutableArray *files in [_attributes[@"FILESTABLE"] allValues]) [files removeObject:file];
    for (NSString *list in BDFileLists()) [self _setFile:file isIn:list to:NO];
    [_subprojects removeObjectForKey:file];
    [_attributes[@"LOCALIZABLE_FILES"] removeObjectForKey:file];
    [self _changed];
}

- (void)setAttribute:(id)value forKey:(NSString *)key {
    BOOL empty = !value || ([value respondsToSelector:@selector(length)] && ![value length]);
    if (empty ? !_attributes[key] : [value isEqual:_attributes[key]]) return;
    if (empty) [_attributes removeObjectForKey:key];
    else _attributes[key] = value;
    [self _changed];
}

- (BOOL)file:(NSString *)file isIn:(NSString *)list {
    return [_attributes[list] isKindOfClass:[NSArray class]] && [_attributes[list] containsObject:file];
}

- (void)_setFile:(NSString *)file isIn:(NSString *)list to:(BOOL)isIn {
    if ([self file:file isIn:list] == isIn) return;
    NSMutableArray *files = [_attributes[list] mutableCopy] ?: [NSMutableArray array];
    if (isIn) [files addObject:file];
    else [files removeObject:file];
    _attributes[list] = files;
}

- (void)setFile:(NSString *)file isIn:(NSString *)list to:(BOOL)isIn {
    [self _setFile:file isIn:list to:isIn];
    [self _changed];
}

- (BOOL)isLocalizable:(NSString *)file { return _attributes[@"LOCALIZABLE_FILES"][file] != nil; }

- (BOOL)setLocalizable:(BOOL)localizable file:(NSString *)file error:(NSString **)error {
    if ([self isLocalizable:file] == localizable) return YES;
    NSFileManager *manager = [NSFileManager defaultManager];
    NSString *from = [self pathOfFile:file];
    NSMutableDictionary *table = _attributes[@"LOCALIZABLE_FILES"];
    if (localizable) table[file] = file;
    else [table removeObjectForKey:file];
    NSString *to = [self pathOfFile:file];
    [manager createDirectoryAtPath:[to stringByDeletingLastPathComponent] withIntermediateDirectories:YES
                        attributes:nil error:NULL];
    if ([manager fileExistsAtPath:to] || ![manager moveItemAtPath:from toPath:to error:NULL]) {
        if (localizable) [table removeObjectForKey:file];
        else table[file] = file;
        *error = [NSString stringWithFormat:@"%@ could not be moved to %@.", file, [to stringByDeletingLastPathComponent]];
        return NO;
    }
    [self _changed];
    return YES;
}

- (NSString *)renameFile:(NSString *)file to:(NSString *)name error:(NSString **)error {
    NSFileManager *manager = [NSFileManager defaultManager];
    NSString *renamed = [[file stringByDeletingLastPathComponent] stringByAppendingPathComponent:name];
    NSString *from = [self pathOfFile:file];
    NSString *to = [[from stringByDeletingLastPathComponent] stringByAppendingPathComponent:name];
    if (![name length] || [name rangeOfString:@"/"].length) {
        *error = @"The name of a file may not be empty nor have a slash.";
        return nil;
    }
    if ([manager fileExistsAtPath:to]) {
        *error = [NSString stringWithFormat:@"%@ already exists.", name];
        return nil;
    }
    if (![manager moveItemAtPath:from toPath:to error:NULL]) {
        *error = [NSString stringWithFormat:@"%@ could not be renamed.", file];
        return nil;
    }
    NSString *category = [self categoryOfFile:file];
    NSMutableArray *files = _attributes[@"FILESTABLE"][category];
    NSUInteger place = [files indexOfObject:file];
    if ([[BDProject categoryForFile:name] isEqualToString:category]) files[place] = renamed;
    else {
        [files removeObjectAtIndex:place];
        [self _insertFile:renamed category:[BDProject categoryForFile:name]];
    }
    if ([self isLocalizable:file]) {
        [_attributes[@"LOCALIZABLE_FILES"] removeObjectForKey:file];
        _attributes[@"LOCALIZABLE_FILES"][renamed] = renamed;
    }
    for (NSString *list in BDFileLists()) {
        if (![self file:file isIn:list]) continue;
        [self _setFile:file isIn:list to:NO];
        [self _setFile:renamed isIn:list to:YES];
    }
    for (NSString *key in @[ @"GNUSTEP_MAINNIB", @"GNUSTEP_APPICON", @"GNUSTEP_HELPFILE" ]) {
        if ([_attributes[key] isEqual:file]) _attributes[key] = renamed;
    }
    [self _changed];
    return renamed;
}

- (NSString *)createFileNamed:(NSString *)name withHeader:(BOOL)header error:(NSString **)error {
    NSFileManager *manager = [NSFileManager defaultManager];
    NSString *base = [[name lastPathComponent] stringByDeletingPathExtension];
    NSString *extension = [name pathExtension];
    NSMutableDictionary *contents = [NSMutableDictionary dictionary];
    if ([extension isEqualToString:@"m"] && header) {
        contents[name] = [NSString stringWithFormat:@"#import \"%@.h\"\n\n@implementation %@\n\n@end\n", base, base];
        contents[[[name stringByDeletingPathExtension] stringByAppendingPathExtension:@"h"]] =
            [NSString stringWithFormat:@"#import <%@>\n\n@interface %@ : NSObject\n{\n}\n\n@end\n",
                [[self filesInCategory:@"FRAMEWORKS"] containsObject:@"AppKit.framework"]
                    ? @"AppKit/AppKit.h" : @"Foundation/Foundation.h", base];
    } else {
        contents[name] = @"";
    }
    for (NSString *file in contents) {
        if ([manager fileExistsAtPath:[_folder stringByAppendingPathComponent:file]]) {
            *error = [NSString stringWithFormat:@"%@ already exists.", file];
            return nil;
        }
    }
    for (NSString *file in contents) {
        if (!BDWrite(contents[file], [_folder stringByAppendingPathComponent:file])) {
            *error = [NSString stringWithFormat:@"%@ could not be written.", file];
            return nil;
        }
        [self _insertFile:file category:[BDProject categoryForFile:file]];
    }
    [self _changed];
    return name;
}

#pragma mark Saving

// A property list as Project Builder writes it, with the keys in order, so
// that a version control system shows only what changed.
static NSString *BDQuoted(NSString *text) {
    static NSCharacterSet *special;
    if (!special) {
        special = [[NSCharacterSet characterSetWithCharactersInString:
            @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_./"] invertedSet];
    }
    if ([text length] && ![text rangeOfCharacterFromSet:special].length) return text;
    NSMutableString *quoted = [text mutableCopy];
    for (NSArray *pair in @[ @[ @"\\", @"\\\\" ], @[ @"\"", @"\\\"" ], @[ @"\n", @"\\n" ] ]) {
        [quoted replaceOccurrencesOfString:pair[0] withString:pair[1] options:0
                                     range:NSMakeRange(0, [quoted length])];
    }
    return [NSString stringWithFormat:@"\"%@\"", quoted];
}

static NSString *BDSerialized(id object, NSString *indent) {
    if ([object isKindOfClass:[NSDictionary class]]) {
        NSMutableString *text = [NSMutableString stringWithString:@"{\n"];
        NSString *inner = [indent stringByAppendingString:@"    "];
        for (NSString *key in [[object allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
            [text appendFormat:@"%@%@ = %@; \n", inner, BDQuoted(key), BDSerialized(object[key], inner)];
        }
        [text appendFormat:@"%@}", indent];
        return text;
    }
    if ([object isKindOfClass:[NSArray class]]) {
        NSMutableArray *items = [NSMutableArray array];
        for (id item in object) [items addObject:BDSerialized(item, indent)];
        return [NSString stringWithFormat:@"(%@)", [items componentsJoinedByString:@", "]];
    }
    return BDQuoted([object description]);
}

static void BDVariable(NSMutableString *text, NSString *name, NSArray *values) {
    if (![values count]) return;
    [text appendFormat:@"%@ = \\\n\t%@\n\n", name, [values componentsJoinedByString:@" \\\n\t"]];
}

- (NSArray *)_filesWithExtensions:(NSArray *)extensions {
    NSMutableArray *files = [NSMutableArray array];
    for (NSString *category in @[ @"CLASSES", @"OTHER_LINKED" ]) {
        for (NSString *file in [self filesInCategory:category]) {
            if ([extensions containsObject:[file pathExtension]]) [files addObject:file];
        }
    }
    return files;
}

- (NSString *)_makefile {
    NSArray *type = [self _makeType];
    BOOL application = [type[0] isEqualToString:@"APP_NAME"], component = [type[0] isEqualToString:@"SUBPROJECT_NAME"];
    NSString *name = [[self type] isEqualToString:@"Library"] ? [@"lib" stringByAppendingString:[self name]]
                                                              : [self name];
    NSString *(^own)(NSString *) = ^(NSString *variable) {
        return [NSString stringWithFormat:@"%@_%@", name, variable];
    };
    NSMutableString *text = [NSMutableString stringWithString:
        @"#\n# Generated by Builder.\n#\n"
         "# NOTE: Do NOT change this file -- Builder maintains it.\n#\n"
         "# Put your customizations in GNUmakefile.preamble and GNUmakefile.postamble\n"
         "# (both optional): this file includes them.\n#\n\n"];
    if ([_attributes[@"GNUSTEP_BUILDDIR"] length]) {
        [text appendFormat:@"GNUSTEP_BUILD_DIR = %@\n", _attributes[@"GNUSTEP_BUILDDIR"]];
    }
    [text appendString:@"ifeq ($(GNUSTEP_MAKEFILES),)\n"
         "  $(error Load GNUstep.sh before gmake: . /Developer/Makefiles/GNUstep.sh)\n"
         "endif\n"];
    [text appendString:@"include $(GNUSTEP_MAKEFILES)/common.make\n\n"];
    [text appendFormat:@"PACKAGE_NAME = %@\n", [self name]];
    if ([type[0] length]) [text appendFormat:@"%@ = %@\n", type[0], name];
    [text appendString:@"\n"];

    // The components are linked here; the others are built before this one.
    NSMutableArray *components = [NSMutableArray array], *before = [NSMutableArray array];
    NSMutableArray *places = [NSMutableArray array], *libraries = [NSMutableArray array];
    for (NSString *folder in [self filesInCategory:@"SUBPROJECTS"]) {
        BDProject *part = [self subprojectNamed:folder];
        if (!part) continue;
        BOOL component = [part.type isEqualToString:@"Component"];
        [component ? components : before addObject:folder];
        BOOL framework = [part.type isEqualToString:@"Framework"], library = [part.type isEqualToString:@"Library"];
        if (component || framework || library) [places addObject:[NSString stringWithFormat:@"ADDITIONAL_INCLUDE_DIRS += -I%@\n", folder]];
        if (!framework && !library) continue;
        NSString *build = [part.attributes[@"GNUSTEP_BUILDDIR"] length] ? part.attributes[@"GNUSTEP_BUILDDIR"] : @".";
        if (![build isAbsolutePath]) build = [build isEqualToString:@"."] ? folder : [folder stringByAppendingPathComponent:build];
        [places addObject:framework
            ? [NSString stringWithFormat:@"ADDITIONAL_LIB_DIRS += -L%@/%@.framework/Versions/Current/$(GNUSTEP_TARGET_LDIR)\n", build, part.name]
            : [NSString stringWithFormat:@"ADDITIONAL_LIB_DIRS += -L%@/obj\n", build]];
        [libraries addObject:[@"-l" stringByAppendingString:part.name]];
    }
    if ([type[0] length]) BDVariable(text, own(@"SUBPROJECTS"), components);
    BDVariable(text, @"SUBPROJECTS", [type[0] length] ? before : [before arrayByAddingObjectsFromArray:components]);

    BDVariable(text, own(@"OBJC_FILES"), [self _filesWithExtensions:@[ @"m" ]]);
    BDVariable(text, own(@"OBJCC_FILES"), [self _filesWithExtensions:@[ @"mm" ]]);
    BDVariable(text, own(@"C_FILES"), [self _filesWithExtensions:@[ @"c" ]]);
    BDVariable(text, own(@"CC_FILES"), [self _filesWithExtensions:@[ @"cc", @"cpp", @"cxx" ]]);
    // Those that are installed; in a project that does not say it, all.
    BDVariable(text, own(@"HEADER_FILES"), _attributes[@"PUBLIC_HEADERS"] ?: [self filesInCategory:@"H_FILES"]);
    BDVariable(text, own(@"OBJC_PRECOMPILED_HEADERS"), _attributes[@"PRECOMPILED_HEADERS"]);
    for (NSArray *pair in @[ @[ @"GNUSTEP_INSTALLDIR", @"INSTALL_DIR" ],
                             @[ @"GNUSTEP_PUBLICHEADERSDIR", @"HEADER_FILES_INSTALL_DIR" ] ]) {
        if ([_attributes[pair[0]] length]) [text appendFormat:@"%@ = %@\n\n", own(pair[1]), _attributes[pair[0]]];
    }

    NSMutableArray *resources = [NSMutableArray array], *localized = [NSMutableArray array];
    for (NSString *category in @[ @"INTERFACES", @"IMAGES", @"OTHER_RESOURCES", @"HELP_RESOURCES" ]) {
        for (NSString *file in [self filesInCategory:category]) {
            [(_attributes[@"LOCALIZABLE_FILES"][file] ? localized : resources) addObject:[self _builtInterface:file]];
        }
    }
    BDVariable(text, own(@"RESOURCE_FILES"), resources);
    if ([localized count]) {
        [text appendFormat:@"%@ = %@\n", own(@"LANGUAGES"), _attributes[@"LANGUAGE"] ?: @"English"];
        BDVariable(text, own(@"LOCALIZED_RESOURCE_FILES"), localized);
    }
    if (application) {
        [text appendFormat:@"%@ = %@\n", own(@"PRINCIPAL_CLASS"), _attributes[@"APPCLASS"] ?: @"NSApplication"];
        if ([self _mainInterface]) {
            [text appendFormat:@"%@ = %@\n", own(@"MAIN_MODEL_FILE"), [self _mainInterface]];
        }
        if ([_attributes[@"GNUSTEP_APPICON"] length]) {
            [text appendFormat:@"%@ = %@\n", own(@"APPLICATION_ICON"), _attributes[@"GNUSTEP_APPICON"]];
        }
        [text appendString:@"\n"];
    }

    if ([type[0] isEqualToString:@"PALETTE_NAME"]) {
        [text appendFormat:@"%@ = %@\n", own(@"PRINCIPAL_CLASS"), _attributes[@"APPCLASS"] ?: [self name]];
        if ([self _mainInterface]) {
            [text appendFormat:@"%@ = %@\n", own(@"MAIN_MODEL_FILE"), [self _mainInterface]];
        }
        [text appendString:@"\n"];
    }

    // Foundation is always linked, and AppKit in an application.

    for (NSString *framework in [self filesInCategory:@"FRAMEWORKS"]) {
        NSString *library = [framework stringByDeletingPathExtension];
        if ([library isEqualToString:@"Foundation"]) continue;
        if ([library isEqualToString:@"AppKit"]) {
            if (!application && !component) [libraries addObject:@"$(GUI_LIBS)"];
        } else {
            [libraries addObject:[@"-l" stringByAppendingString:library]];
        }
    }
    for (NSString *file in [self filesInCategory:@"OTHER_LIBS"]) {
        NSString *library = [[file lastPathComponent] stringByDeletingPathExtension];
        if ([file hasPrefix:@"-l"]) library = file;
        else library = [@"-l" stringByAppendingString:[library hasPrefix:@"lib"] ? [library substringFromIndex:3]
                                                                                 : library];
        [libraries addObject:library];
    }
    if ([libraries count] && [type[0] length] && !component) {
        NSString *variable = application ? @"ADDITIONAL_GUI_LIBS"
            : [type[0] isEqualToString:@"TOOL_NAME"] ? @"ADDITIONAL_TOOL_LIBS" : own(@"LIBRARIES_DEPEND_UPON");
        [text appendFormat:@"%@ += %@\n", variable, [libraries componentsJoinedByString:@" "]];
    }
    for (NSArray *pair in @[ @[ @"GNUSTEP_COMPILEROPTIONS", @"ADDITIONAL_OBJCFLAGS" ],
                             @[ @"GNUSTEP_COMPILEROPTIONS", @"ADDITIONAL_CFLAGS" ],
                             @[ @"GNUSTEP_LINKEROPTIONS", @"ADDITIONAL_LDFLAGS" ] ]) {
        if ([_attributes[pair[0]] length]) [text appendFormat:@"%@ += %@\n", pair[1], _attributes[pair[0]]];
    }
    for (NSString *folder in _attributes[@"FRAMEWORKSEARCH"]) {
        [text appendFormat:@"ADDITIONAL_OBJCFLAGS += -F%@\n", folder];
        for (NSString *framework in [self filesInCategory:@"FRAMEWORKS"]) {
            if ([@[ @"AppKit.framework", @"Foundation.framework" ] containsObject:framework]) continue;
            [text appendFormat:@"ADDITIONAL_LIB_DIRS += -L%@/%@\n", folder, framework];
        }
    }
    for (NSString *folder in _attributes[@"HEADERSEARCH"]) [text appendFormat:@"ADDITIONAL_INCLUDE_DIRS += -I%@\n", folder];
    for (NSString *folder in _attributes[@"LIBRARYSEARCH"]) [text appendFormat:@"ADDITIONAL_LIB_DIRS += -L%@\n", folder];
    for (NSString *place in places) [text appendString:place];
    [text appendString:@"\n-include GNUmakefile.preamble\n\n"];
    if ([before count] && [type[0] length]) [text appendString:@"include $(GNUSTEP_MAKEFILES)/aggregate.make\n"];
    [text appendFormat:@"include $(GNUSTEP_MAKEFILES)/%@\n\n-include GNUmakefile.postamble\n", type[1]];
    return text;
}

// gnustep-make adds NameInfo.plist to the Info.plist of the product. Only the
// icons of the documents and the help file are written here; the rest is kept.
- (void)_saveInfo {
    NSArray *icons = _attributes[@"GNUSTEP_DOCICONS"];
    NSString *help = _attributes[@"GNUSTEP_HELPFILE"];
    NSString *path = [_folder stringByAppendingPathComponent:[[self name] stringByAppendingString:@"Info.plist"]];
    if (!icons && !help) return;
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithContentsOfFile:path] ?: [NSMutableDictionary dictionary];
    NSDictionary *before = [info copy];
    if (icons) {
        NSMutableArray *types = [NSMutableArray array];
        for (NSDictionary *icon in icons) {
            NSString *extension = icon[@"Extension"];
            if (![extension length]) continue;
            NSMutableDictionary *type = nil;
            for (NSDictionary *old in info[@"NSTypes"]) {
                if ([old[@"NSUnixExtensions"] containsObject:extension]) type = [old mutableCopy];
            }
            if (!type) {
                type = [@{ @"NSName" : extension, @"NSHumanReadableName" : extension, @"NSRole" : @"Editor",
                           @"NSUnixExtensions" : @[ extension ] } mutableCopy];
            }
            if ([icon[@"IconName"] length]) type[@"NSIcon"] = icon[@"IconName"];
            [types addObject:type];
        }
        if ([types count]) info[@"NSTypes"] = types;
        else [info removeObjectForKey:@"NSTypes"];
    }
    if (help) info[@"GSHelpContentsFile"] = help;
    if (![info isEqual:before]) BDWrite([BDSerialized(info, @"") stringByAppendingString:@"\n"], path);
}

- (NSString *)convertedInterfaceOfFile:(NSString *)file {
    if (![[file pathExtension] isEqualToString:@"nib"]) return nil;
    NSString *gorm = [[[self pathOfFile:file] stringByDeletingPathExtension] stringByAppendingPathExtension:@"gorm"];
    return [[NSFileManager defaultManager] fileExistsAtPath:gorm] ? gorm : nil;
}

// GNUstep does not read the interfaces of OPENSTEP: what is built has the
// .gorm that Designer made of each.
- (NSString *)_builtInterface:(NSString *)file {
    return [self convertedInterfaceOfFile:file]
        ? [[file stringByDeletingPathExtension] stringByAppendingPathExtension:@"gorm"] : file;
}

- (NSString *)_mainInterface {
    NSString *file = _attributes[@"GNUSTEP_MAINNIB"];
    if (![file length]) file = _attributes[@"NEXTSTEP_MAINNIB"];
    return [file length] ? [self _builtInterface:file] : nil;
}

- (BOOL)updateMakefiles {
    BOOL saved = YES;
    for (BDProject *project in self.family) {
        NSString *path = [project.folder stringByAppendingPathComponent:@"GNUmakefile"];
        NSString *old = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
        if (old && ![old hasPrefix:@"#\n# Generated by Builder."]) continue;
        if (!old && [[NSFileManager defaultManager] fileExistsAtPath:path]) continue;
        NSString *text = [project _makefile];
        if (![text isEqualToString:old]) saved = BDWrite(text, path) && saved;
    }
    return saved;
}

- (BOOL)save {
    [self _saveInfo];
    NSString *list = [BDSerialized(_attributes, @"") stringByAppendingString:@"\n"];
    return BDWrite(list, [_folder stringByAppendingPathComponent:@"PB.project"]) &&
           BDWrite([self _makefile], [_folder stringByAppendingPathComponent:@"GNUmakefile"]);
}

@end
