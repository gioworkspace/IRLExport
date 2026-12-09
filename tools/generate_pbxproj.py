#!/usr/bin/env python3
"""Generates IRLExport.xcodeproj (project.pbxproj and the shared scheme) from the files on disk.

Run from the repository root after adding or removing Swift files:

    python3 tools/generate_pbxproj.py

Layout rules:
  * IRLExport/**.swift             -> app target
  * IRLExport/Core/**.swift        -> app target AND test target (platform-independent logic)
  * IRLExportTests/**.swift        -> test target
  * IRLExport/*.xcassets           -> app resources (Assets + IRLHardware design kit catalog)
  * IRLExport/Support/Info.plist   -> referenced by INFOPLIST_FILE (not a build-phase file)

Object identifiers are derived from stable keys so the output is deterministic.
"""
import hashlib
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
APP_DIR = "IRLExport"
TEST_DIR = "IRLExportTests"
CORE_PREFIX = "IRLExport/Core/"
BUNDLE_ID = "local.irlexport.app"
DEPLOYMENT_TARGET = "18.0"


def oid(key: str) -> str:
    return hashlib.md5(key.encode("utf-8")).hexdigest()[:24].upper()


def q(value: str) -> str:
    """Quote a pbxproj string when needed."""
    safe = all(c.isalnum() or c in "._/$" for c in value) and value != ""
    return value if safe else '"' + value.replace('"', '\\"') + '"'


def collect(dir_name, ext):
    found = []
    base = os.path.join(ROOT, dir_name)
    for current, dirs, files in os.walk(base):
        dirs[:] = sorted(d for d in dirs if not d.endswith(".xcassets") and not d.startswith("."))
        for name in sorted(files):
            if name.endswith(ext):
                found.append(os.path.relpath(os.path.join(current, name), ROOT).replace(os.sep, "/"))
    return found


app_sources = collect(APP_DIR, ".swift")
test_sources = collect(TEST_DIR, ".swift")
core_sources = [p for p in app_sources if p.startswith(CORE_PREFIX)]
if not app_sources or not test_sources or not core_sources:
    sys.exit("error: expected Swift sources in IRLExport/, IRLExport/Core/ and IRLExportTests/")

asset_catalogs = sorted(
    f"{APP_DIR}/{name}" for name in os.listdir(os.path.join(ROOT, APP_DIR)) if name.endswith(".xcassets")
)
info_plist = f"{APP_DIR}/Support/Info.plist"
if not asset_catalogs:
    sys.exit("error: no asset catalog found")
if not os.path.exists(os.path.join(ROOT, info_plist)):
    sys.exit(f"error: missing {info_plist}")
app_icon_sets = [c for c in asset_catalogs if os.path.isdir(os.path.join(ROOT, c, "AppIcon.appiconset"))]
if len(app_icon_sets) != 1:
    sys.exit(f"error: exactly one AppIcon.appiconset is required, found in {app_icon_sets}")

all_files = app_sources + test_sources + asset_catalogs + [info_plist]

# ---------------------------------------------------------------- objects
objects = {}  # id -> text block
sections = {}  # isa -> list of ids


def add(isa, ident, body):
    objects[ident] = body
    sections.setdefault(isa, []).append(ident)


def file_type(path):
    if path.endswith(".swift"):
        return "sourcecode.swift"
    if path.endswith(".xcassets"):
        return "folder.assetcatalog"
    if path.endswith(".plist"):
        return "text.plist.xml"
    return "text"


file_ref = {}
for path in all_files:
    ident = oid("fileref:" + path)
    file_ref[path] = ident
    name = os.path.basename(path)
    add("PBXFileReference", ident,
        f"{{isa = PBXFileReference; lastKnownFileType = {file_type(path)}; path = {q(name)}; sourceTree = \"<group>\"; }};")

app_product = oid("product:app")
test_product = oid("product:tests")
add("PBXFileReference", app_product,
    "{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = IRLExport.app; sourceTree = BUILT_PRODUCTS_DIR; };")
add("PBXFileReference", test_product,
    "{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = IRLExportTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; };")

# Build files
app_source_build_files = []
for path in app_sources:
    ident = oid("buildfile:app:" + path)
    app_source_build_files.append(ident)
    add("PBXBuildFile", ident,
        f"{{isa = PBXBuildFile; fileRef = {file_ref[path]} /* {os.path.basename(path)} */; }};")
test_source_build_files = []
for path in core_sources + test_sources:
    ident = oid("buildfile:tests:" + path)
    test_source_build_files.append(ident)
    add("PBXBuildFile", ident,
        f"{{isa = PBXBuildFile; fileRef = {file_ref[path]} /* {os.path.basename(path)} */; }};")
assets_build_files = []
for catalog in asset_catalogs:
    ident = oid("buildfile:app:" + catalog)
    assets_build_files.append(ident)
    add("PBXBuildFile", ident,
        f"{{isa = PBXBuildFile; fileRef = {file_ref[catalog]} /* {os.path.basename(catalog)} */; }};")

# Groups mirror folders
group_children = {}  # group path -> list of (sort key, id)


def ensure_group(path):
    if path in group_children:
        return
    group_children[path] = []
    if path:
        parent = os.path.dirname(path)
        ensure_group(parent)
        group_children[parent].append((("0", os.path.basename(path)), oid("group:" + path)))


for path in all_files:
    parent = os.path.dirname(path)
    ensure_group(parent)
    group_children[parent].append((("1", os.path.basename(path)), file_ref[path]))

products_group = oid("group:Products")
group_children[""].append((("2", "Products"), products_group))
main_group = oid("group:")

for path, children in group_children.items():
    ident = main_group if path == "" else oid("group:" + path)
    ordered = [c for _, c in sorted(children, key=lambda item: item[0])]
    child_text = " ".join(f"{c}," for c in ordered)
    if path == "":
        add("PBXGroup", ident, f"{{isa = PBXGroup; children = ({child_text}); sourceTree = \"<group>\"; }};")
    else:
        add("PBXGroup", ident,
            f"{{isa = PBXGroup; children = ({child_text}); path = {q(os.path.basename(path))}; sourceTree = \"<group>\"; }};")
add("PBXGroup", products_group,
    f"{{isa = PBXGroup; children = ({app_product}, {test_product},); name = Products; sourceTree = \"<group>\"; }};")

# Build phases
app_sources_phase = oid("phase:app:sources")
app_resources_phase = oid("phase:app:resources")
app_frameworks_phase = oid("phase:app:frameworks")
test_sources_phase = oid("phase:tests:sources")
test_frameworks_phase = oid("phase:tests:frameworks")


def phase(isa, ident, files):
    body = " ".join(f"{f}," for f in files)
    add(isa, ident,
        f"{{isa = {isa}; buildActionMask = 2147483647; files = ({body}); runOnlyForDeploymentPostprocessing = 0; }};")


phase("PBXSourcesBuildPhase", app_sources_phase, app_source_build_files)
phase("PBXResourcesBuildPhase", app_resources_phase, assets_build_files)
phase("PBXFrameworksBuildPhase", app_frameworks_phase, [])
phase("PBXSourcesBuildPhase", test_sources_phase, test_source_build_files)
phase("PBXFrameworksBuildPhase", test_frameworks_phase, [])


# Build configurations
def settings_block(settings):
    lines = []
    for key in sorted(settings):
        value = settings[key]
        if isinstance(value, list):
            items = " ".join(f"{q(v)}," for v in value)
            lines.append(f"{key} = ({items});")
        else:
            lines.append(f"{key} = {q(str(value))};")
    return " ".join(lines)


common_project = {
    "ALWAYS_SEARCH_USER_PATHS": "NO",
    "CLANG_ANALYZER_NONNULL": "YES",
    "CLANG_CXX_LANGUAGE_STANDARD": "gnu++20",
    "CLANG_ENABLE_MODULES": "YES",
    "CLANG_ENABLE_OBJC_ARC": "YES",
    "CLANG_WARN_DOCUMENTATION_COMMENTS": "YES",
    "COPY_PHASE_STRIP": "NO",
    "ENABLE_STRICT_OBJC_MSGSEND": "YES",
    "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
    "GCC_C_LANGUAGE_STANDARD": "gnu17",
    "GCC_NO_COMMON_BLOCKS": "YES",
    "IPHONEOS_DEPLOYMENT_TARGET": DEPLOYMENT_TARGET,
    "MTL_FAST_MATH": "YES",
    "SDKROOT": "iphoneos",
    "SWIFT_VERSION": "5.0",
    "SWIFT_STRICT_CONCURRENCY": "minimal",
}
debug_project = dict(common_project, **{
    "DEBUG_INFORMATION_FORMAT": "dwarf",
    "ENABLE_TESTABILITY": "YES",
    "GCC_DYNAMIC_NO_PIC": "NO",
    "GCC_OPTIMIZATION_LEVEL": "0",
    "GCC_PREPROCESSOR_DEFINITIONS": ["DEBUG=1", "$(inherited)"],
    "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE",
    "ONLY_ACTIVE_ARCH": "YES",
    "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)",
    "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
})
release_project = dict(common_project, **{
    "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
    "ENABLE_NS_ASSERTIONS": "NO",
    "MTL_ENABLE_DEBUG_INFO": "NO",
    "SWIFT_COMPILATION_MODE": "wholemodule",
    "VALIDATE_PRODUCT": "YES",
})

app_target_settings = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
    "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": "1",
    "DEVELOPMENT_TEAM": "",
    "ENABLE_PREVIEWS": "NO",
    "GENERATE_INFOPLIST_FILE": "NO",
    "INFOPLIST_FILE": info_plist,
    "IPHONEOS_DEPLOYMENT_TARGET": DEPLOYMENT_TARGET,
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
    "MARKETING_VERSION": "1.0",
    "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID,
    "PRODUCT_NAME": "$(TARGET_NAME)",
    "SUPPORTED_PLATFORMS": "iphoneos",
    "SUPPORTS_MACCATALYST": "NO",
    "SWIFT_EMIT_LOC_STRINGS": "NO",
    "TARGETED_DEVICE_FAMILY": "1",
}
test_target_settings = {
    "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": "1",
    "DEVELOPMENT_TEAM": "",
    "GENERATE_INFOPLIST_FILE": "YES",
    "IPHONEOS_DEPLOYMENT_TARGET": DEPLOYMENT_TARGET,
    "MARKETING_VERSION": "1.0",
    "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID + ".tests",
    "PRODUCT_NAME": "$(TARGET_NAME)",
    "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
    "SWIFT_EMIT_LOC_STRINGS": "NO",
    "TARGETED_DEVICE_FAMILY": "1",
}


def config_list(owner, debug, release, default="Release"):
    debug_id = oid(f"config:{owner}:Debug")
    release_id = oid(f"config:{owner}:Release")
    list_id = oid(f"configlist:{owner}")
    add("XCBuildConfiguration", debug_id,
        f"{{isa = XCBuildConfiguration; buildSettings = {{ {settings_block(debug)} }}; name = Debug; }};")
    add("XCBuildConfiguration", release_id,
        f"{{isa = XCBuildConfiguration; buildSettings = {{ {settings_block(release)} }}; name = Release; }};")
    add("XCConfigurationList", list_id,
        f"{{isa = XCConfigurationList; buildConfigurations = ({debug_id}, {release_id},); defaultConfigurationIsVisible = 0; defaultConfigurationName = {default}; }};")
    return list_id


project_configs = config_list("project", debug_project, release_project)
app_configs = config_list("app", app_target_settings, app_target_settings)
test_configs = config_list("tests", test_target_settings, test_target_settings)

app_target = oid("target:app")
test_target = oid("target:tests")
add("PBXNativeTarget", app_target,
    f"{{isa = PBXNativeTarget; buildConfigurationList = {app_configs}; buildPhases = ({app_sources_phase}, {app_frameworks_phase}, {app_resources_phase},); "
    f"buildRules = (); dependencies = (); name = IRLExport; productName = IRLExport; productReference = {app_product}; "
    f"productType = \"com.apple.product-type.application\"; }};")
add("PBXNativeTarget", test_target,
    f"{{isa = PBXNativeTarget; buildConfigurationList = {test_configs}; buildPhases = ({test_sources_phase}, {test_frameworks_phase},); "
    f"buildRules = (); dependencies = (); name = IRLExportTests; productName = IRLExportTests; productReference = {test_product}; "
    f"productType = \"com.apple.product-type.bundle.unit-test\"; }};")

project_id = oid("project")
add("PBXProject", project_id,
    f"{{isa = PBXProject; attributes = {{ BuildIndependentTargetsInParallel = 1; LastSwiftUpdateCheck = 1600; LastUpgradeCheck = 1600; "
    f"TargetAttributes = {{ {app_target} = {{ CreatedOnToolsVersion = 16.0; }}; {test_target} = {{ CreatedOnToolsVersion = 16.0; }}; }}; }}; "
    f"buildConfigurationList = {project_configs}; compatibilityVersion = \"Xcode 14.0\"; developmentRegion = en; hasScannedForEncodings = 0; "
    f"knownRegions = (en, Base,); mainGroup = {main_group}; productRefGroup = {products_group}; projectDirPath = \"\"; projectRoot = \"\"; "
    f"targets = ({app_target}, {test_target},); }};")

# ---------------------------------------------------------------- write
order = ["PBXBuildFile", "PBXFileReference", "PBXFrameworksBuildPhase", "PBXGroup", "PBXNativeTarget",
         "PBXProject", "PBXResourcesBuildPhase", "PBXSourcesBuildPhase", "XCBuildConfiguration", "XCConfigurationList"]
out = ["// !$*UTF8*$!", "{", "\tarchiveVersion = 1;", "\tclasses = {", "\t};", "\tobjectVersion = 56;", "\tobjects = {", ""]
for isa in order:
    out.append(f"/* Begin {isa} section */")
    for ident in sorted(sections.get(isa, [])):
        out.append(f"\t\t{ident} = {objects[ident]}")
    out.append(f"/* End {isa} section */")
    out.append("")
out += ["\t};", f"\trootObject = {project_id} /* Project object */;", "}", ""]

project_dir = os.path.join(ROOT, "IRLExport.xcodeproj")
os.makedirs(project_dir, exist_ok=True)
with open(os.path.join(project_dir, "project.pbxproj"), "w", encoding="utf-8", newline="\n") as handle:
    handle.write("\n".join(out))

# ---------------------------------------------------------------- shared scheme
def buildable(target, product):
    return (f'            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{target}" '
            f'BuildableName = "{product}" BlueprintName = "{product.split(".")[0]}" '
            f'ReferencedContainer = "container:IRLExport.xcodeproj"></BuildableReference>')


scheme = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "NO" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
{buildable(app_target, "IRLExport.app")}
         </BuildActionEntry>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "NO" buildForProfiling = "NO" buildForArchiving = "NO" buildForAnalyzing = "NO">
{buildable(test_target, "IRLExportTests.xctest")}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference skipped = "NO">
{buildable(test_target, "IRLExportTests.xctest")}
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
{buildable(app_target, "IRLExport.app")}
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
{buildable(app_target, "IRLExport.app")}
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug"></AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"></ArchiveAction>
</Scheme>
"""
scheme_dir = os.path.join(project_dir, "xcshareddata", "xcschemes")
os.makedirs(scheme_dir, exist_ok=True)
with open(os.path.join(scheme_dir, "IRLExport.xcscheme"), "w", encoding="utf-8", newline="\n") as handle:
    handle.write(scheme)

# Test-only scheme: the app target is device-only, so a scheme containing it offers no simulator
# destination. This scheme builds and runs just the unit-test bundle on the iOS Simulator.
test_scheme = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "NO" buildForProfiling = "NO" buildForArchiving = "NO" buildForAnalyzing = "NO">
{buildable(test_target, "IRLExportTests.xctest")}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference skipped = "NO">
{buildable(test_target, "IRLExportTests.xctest")}
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" allowLocationSimulation = "YES"></LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES"></ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug"></AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"></ArchiveAction>
</Scheme>
"""
with open(os.path.join(scheme_dir, "IRLExportTests.xcscheme"), "w", encoding="utf-8", newline="\n") as handle:
    handle.write(test_scheme)

print(f"app sources: {len(app_sources)}  test sources: {len(test_sources)} (+{len(core_sources)} shared core)")
print(f"project: {app_target} app, {test_target} tests, root {project_id}")
