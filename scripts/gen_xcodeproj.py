"""Собирает ios/Pinator.xcodeproj без Xcode, чтобы проект открывался и собирался в CI."""

from __future__ import annotations

import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / "ios"
PROJECT = IOS / "Pinator.xcodeproj"

APP_SOURCES = [
    "AppModel.swift",
    "FavoritesSheet.swift",
    "MainScreen.swift",
    "Models.swift",
    "MosaicBackground.swift",
    "PinatorApp.swift",
    "QuoteAPI.swift",
    "QuoteCache.swift",
    "QuoteFormatting.swift",
    "SettingsSheet.swift",
    "SupportScreen.swift",
    "SubmitSheet.swift",
]
TEST_SOURCES = ["QuoteFormattingTests.swift"]


def xid(name: str) -> str:
    return hashlib.sha1(f"pinator:{name}".encode()).hexdigest()[:24].upper()


def main() -> None:
    for name in APP_SOURCES:
        if not (IOS / "Pinator" / name).is_file():
            raise SystemExit(f"missing {name}")
    if not (IOS / "Pinator" / "ru.lproj" / "InfoPlist.strings").is_file():
        raise SystemExit("missing ru.lproj/InfoPlist.strings")
    for name in TEST_SOURCES:
        if not (IOS / "PinatorTests" / name).is_file():
            raise SystemExit(f"missing test {name}")

    app_target = xid("target.app")
    test_target = xid("target.tests")
    project_id = xid("project")
    app_product = xid("product.app")
    test_product = xid("product.tests")
    app_sources_phase = xid("phase.app.sources")
    app_resources_phase = xid("phase.app.resources")
    app_frameworks_phase = xid("phase.app.frameworks")
    test_sources_phase = xid("phase.tests.sources")
    test_frameworks_phase = xid("phase.tests.frameworks")
    proxy = xid("proxy.tests")
    dependency = xid("dependency.tests")
    root_group = xid("group.root")
    app_group = xid("group.app")
    test_group = xid("group.tests")
    config_group = xid("group.config")
    products_group = xid("group.products")
    project_list = xid("list.project")
    app_list = xid("list.app")
    test_list = xid("list.tests")
    debug_xc = xid("file.Debug.xcconfig")
    release_xc = xid("file.Release.xcconfig")
    shared_xc = xid("file.Shared.xcconfig")
    info_plist = xid("file.Info.plist")
    privacy = xid("file.PrivacyInfo.xcprivacy")
    assets = xid("file.Assets.xcassets")
    privacy_build = xid("build.PrivacyInfo.xcprivacy")
    assets_build = xid("build.Assets.xcassets")
    # Имя на экране по-русски живёт в ru.lproj/InfoPlist.strings,
    # а в самом Info.plist оно латиницей: Apple не принимает кириллицу
    # в имени App ID при бесплатной подписи (iloader, AltStore, SideStore).
    infoplist_strings = xid("variant.InfoPlist.strings")
    infoplist_strings_ru = xid("file.ru.InfoPlist.strings")
    infoplist_strings_build = xid("build.InfoPlist.strings")

    files: list[tuple[str, str, str, str]] = []
    # file_id, build_id or "", path, kind
    app_file_refs = []
    app_build_files = []
    for name in APP_SOURCES:
        file_id = xid(f"file.app.{name}")
        build_id = xid(f"build.app.{name}")
        app_file_refs.append((file_id, name))
        app_build_files.append((build_id, file_id, name))
        files.append((file_id, name, "sourcecode.swift", "app"))

    test_file_refs = []
    test_build_files = []
    for name in TEST_SOURCES:
        file_id = xid(f"file.test.{name}")
        build_id = xid(f"build.test.{name}")
        test_file_refs.append((file_id, name))
        test_build_files.append((build_id, file_id, name))

    objects: list[str] = []

    def add(text: str) -> None:
        objects.append(text.rstrip() + "\n")

    for build_id, file_id, name in app_build_files + test_build_files:
        add(
            f"""\t\t{build_id} /* {name} in Sources */ = {{
\t\t\tisa = PBXBuildFile;
\t\t\tfileRef = {file_id} /* {name} */;
\t\t}};"""
        )
    add(
        f"""\t\t{assets_build} /* Assets.xcassets in Resources */ = {{
\t\t\tisa = PBXBuildFile;
\t\t\tfileRef = {assets} /* Assets.xcassets */;
\t\t}};"""
    )
    add(
        f"""\t\t{privacy_build} /* PrivacyInfo.xcprivacy in Resources */ = {{
\t\t\tisa = PBXBuildFile;
\t\t\tfileRef = {privacy} /* PrivacyInfo.xcprivacy */;
\t\t}};"""
    )

    add(
        f"""\t\t{infoplist_strings_build} /* InfoPlist.strings in Resources */ = {{
\t\t\tisa = PBXBuildFile;
\t\t\tfileRef = {infoplist_strings} /* InfoPlist.strings */;
\t\t}};"""
    )
    add(
        f"""\t\t{infoplist_strings_ru} /* ru */ = {{
\t\t\tisa = PBXFileReference;
\t\t\tlastKnownFileType = text.plist.strings;
\t\t\tname = ru;
\t\t\tpath = ru.lproj/InfoPlist.strings;
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )
    add(
        f"""\t\t{infoplist_strings} /* InfoPlist.strings */ = {{
\t\t\tisa = PBXVariantGroup;
\t\t\tchildren = (
\t\t\t\t{infoplist_strings_ru} /* ru */,
\t\t\t);
\t\t\tname = InfoPlist.strings;
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )

    for file_id, name in app_file_refs:
        add(
            f"""\t\t{file_id} /* {name} */ = {{
\t\t\tisa = PBXFileReference;
\t\t\tlastKnownFileType = sourcecode.swift;
\t\t\tpath = {name};
\t\t\tsourceTree = "<group>";
\t\t}};"""
        )
    for file_id, name in test_file_refs:
        add(
            f"""\t\t{file_id} /* {name} */ = {{
\t\t\tisa = PBXFileReference;
\t\t\tlastKnownFileType = sourcecode.swift;
\t\t\tpath = {name};
\t\t\tsourceTree = "<group>";
\t\t}};"""
        )
    add(
        f"""\t\t{info_plist} /* Info.plist */ = {{
\t\t\tisa = PBXFileReference;
\t\t\tlastKnownFileType = text.plist.xml;
\t\t\tpath = Info.plist;
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )
    add(
        f"""\t\t{privacy} /* PrivacyInfo.xcprivacy */ = {{
\t\t\tisa = PBXFileReference;
\t\t\tlastKnownFileType = text.xml;
\t\t\tpath = PrivacyInfo.xcprivacy;
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )
    add(
        f"""\t\t{assets} /* Assets.xcassets */ = {{
\t\t\tisa = PBXFileReference;
\t\t\tlastKnownFileType = folder.assetcatalog;
\t\t\tpath = Assets.xcassets;
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )
    for file_id, name in (
        (shared_xc, "Shared.xcconfig"),
        (debug_xc, "Debug.xcconfig"),
        (release_xc, "Release.xcconfig"),
    ):
        add(
            f"""\t\t{file_id} /* {name} */ = {{
\t\t\tisa = PBXFileReference;
\t\t\tlastKnownFileType = text.xcconfig;
\t\t\tpath = {name};
\t\t\tsourceTree = "<group>";
\t\t}};"""
        )
    add(
        f"""\t\t{app_product} /* Pinator.app */ = {{
\t\t\tisa = PBXFileReference;
\t\t\texplicitFileType = wrapper.application;
\t\t\tincludeInIndex = 0;
\t\t\tpath = Pinator.app;
\t\t\tsourceTree = BUILT_PRODUCTS_DIR;
\t\t}};"""
    )
    add(
        f"""\t\t{test_product} /* PinatorTests.xctest */ = {{
\t\t\tisa = PBXFileReference;
\t\t\texplicitFileType = wrapper.cfbundle;
\t\t\tincludeInIndex = 0;
\t\t\tpath = PinatorTests.xctest;
\t\t\tsourceTree = BUILT_PRODUCTS_DIR;
\t\t}};"""
    )

    def phase(phase_id: str, isa: str, comment: str, build_ids: list[tuple[str, str]]) -> None:
        lines = "\n".join(f"\t\t\t\t{build_id} /* {name} */," for build_id, name in build_ids)
        add(
            f"""\t\t{phase_id} /* {comment} */ = {{
\t\t\tisa = {isa};
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
{lines}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};"""
        )

    phase(
        app_sources_phase,
        "PBXSourcesBuildPhase",
        "Sources",
        [(build_id, f"{name} in Sources") for build_id, _, name in app_build_files],
    )
    phase(app_frameworks_phase, "PBXFrameworksBuildPhase", "Frameworks", [])
    phase(
        app_resources_phase,
        "PBXResourcesBuildPhase",
        "Resources",
        [
            (assets_build, "Assets.xcassets in Resources"),
            (privacy_build, "PrivacyInfo.xcprivacy in Resources"),
            (infoplist_strings_build, "InfoPlist.strings in Resources"),
        ],
    )
    phase(
        test_sources_phase,
        "PBXSourcesBuildPhase",
        "Sources",
        [(build_id, f"{name} in Sources") for build_id, _, name in test_build_files],
    )
    phase(test_frameworks_phase, "PBXFrameworksBuildPhase", "Frameworks", [])

    app_children = "\n".join(
        f"\t\t\t\t{file_id} /* {name} */," for file_id, name in app_file_refs
    )
    app_children += f"""
\t\t\t\t{info_plist} /* Info.plist */,
\t\t\t\t{privacy} /* PrivacyInfo.xcprivacy */,
\t\t\t\t{assets} /* Assets.xcassets */,
\t\t\t\t{infoplist_strings} /* InfoPlist.strings */,"""
    add(
        f"""\t\t{app_group} /* Pinator */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
{app_children}
\t\t\t);
\t\t\tpath = Pinator;
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )
    test_children = "\n".join(
        f"\t\t\t\t{file_id} /* {name} */," for file_id, name in test_file_refs
    )
    add(
        f"""\t\t{test_group} /* PinatorTests */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
{test_children}
\t\t\t);
\t\t\tpath = PinatorTests;
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )
    add(
        f"""\t\t{config_group} /* Config */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{shared_xc} /* Shared.xcconfig */,
\t\t\t\t{debug_xc} /* Debug.xcconfig */,
\t\t\t\t{release_xc} /* Release.xcconfig */,
\t\t\t);
\t\t\tpath = Config;
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )
    add(
        f"""\t\t{products_group} /* Products */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{app_product} /* Pinator.app */,
\t\t\t\t{test_product} /* PinatorTests.xctest */,
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )
    add(
        f"""\t\t{root_group} = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{app_group} /* Pinator */,
\t\t\t\t{test_group} /* PinatorTests */,
\t\t\t\t{config_group} /* Config */,
\t\t\t\t{products_group} /* Products */,
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )

    add(
        f"""\t\t{proxy} /* PBXContainerItemProxy */ = {{
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = {project_id} /* Project object */;
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = {app_target};
\t\t\tremoteInfo = Pinator;
\t\t}};"""
    )
    add(
        f"""\t\t{dependency} /* PBXTargetDependency */ = {{
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = {app_target} /* Pinator */;
\t\t\ttargetProxy = {proxy} /* PBXContainerItemProxy */;
\t\t}};"""
    )

    project_common = """
\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;
\t\t\t\tCOPY_PHASE_STRIP = NO;
\t\t\t\tENABLE_USER_SCRIPT_SANDBOXING = YES;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tSWIFT_STRICT_CONCURRENCY = minimal;
\t\t\t\tSWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated;"""

    debug_project = xid("config.project.debug")
    release_project = xid("config.project.release")
    debug_app = xid("config.app.debug")
    release_app = xid("config.app.release")
    debug_test = xid("config.tests.debug")
    release_test = xid("config.tests.release")

    add(
        f"""\t\t{debug_project} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{{project_common}
\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;
\t\t\t\tENABLE_TESTABILITY = YES;
\t\t\t\tGCC_OPTIMIZATION_LEVEL = 0;
\t\t\t\tONLY_ACTIVE_ARCH = YES;
\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t\tMTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
\t\t\t}};
\t\t\tname = Debug;
\t\t}};"""
    )
    add(
        f"""\t\t{release_project} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{{project_common}
\t\t\t\tDEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-O";
\t\t\t\tVALIDATE_PRODUCT = YES;
\t\t\t}};
\t\t\tname = Release;
\t\t}};"""
    )

    app_settings = """
\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 2;
\t\t\t\tENABLE_PREVIEWS = YES;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = Pinator/Info.plist;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0.1;
\t\t\t\tPRODUCT_NAME = Pinator;
\t\t\t\tSUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
\t\t\t\tSUPPORTS_MACCATALYST = NO;
\t\t\t\tSUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = NO;
\t\t\t\tSUPPORTS_XR_DESIGNED_FOR_IPHONE_IPAD = NO;
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = 1;"""

    add(
        f"""\t\t{debug_app} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbaseConfigurationReference = {debug_xc} /* Debug.xcconfig */;
\t\t\tbuildSettings = {{{app_settings}
\t\t\t}};
\t\t\tname = Debug;
\t\t}};"""
    )
    add(
        f"""\t\t{release_app} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbaseConfigurationReference = {release_xc} /* Release.xcconfig */;
\t\t\tbuildSettings = {{{app_settings}
\t\t\t}};
\t\t\tname = Release;
\t\t}};"""
    )

    test_settings = """
\t\t\t\tBUNDLE_LOADER = "$(TEST_HOST)";
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 2;
\t\t\t\tGENERATE_INFOPLIST_FILE = YES;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t\t"@loader_path/Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0.1;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = ru.pskovz.pinator.tests;
\t\t\t\tPRODUCT_NAME = PinatorTests;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = NO;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = 1;
\t\t\t\tTEST_HOST = "$(BUILT_PRODUCTS_DIR)/Pinator.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Pinator";"""

    add(
        f"""\t\t{debug_test} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{{test_settings}
\t\t\t}};
\t\t\tname = Debug;
\t\t}};"""
    )
    add(
        f"""\t\t{release_test} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{{test_settings}
\t\t\t}};
\t\t\tname = Release;
\t\t}};"""
    )

    def config_list(list_id: str, debug_id: str, release_id: str) -> None:
        add(
            f"""\t\t{list_id} = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{debug_id} /* Debug */,
\t\t\t\t{release_id} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};"""
        )

    config_list(project_list, debug_project, release_project)
    config_list(app_list, debug_app, release_app)
    config_list(test_list, debug_test, release_test)

    add(
        f"""\t\t{app_target} /* Pinator */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {app_list};
\t\t\tbuildPhases = (
\t\t\t\t{app_sources_phase} /* Sources */,
\t\t\t\t{app_frameworks_phase} /* Frameworks */,
\t\t\t\t{app_resources_phase} /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tname = Pinator;
\t\t\tproductName = Pinator;
\t\t\tproductReference = {app_product} /* Pinator.app */;
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};"""
    )
    add(
        f"""\t\t{test_target} /* PinatorTests */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {test_list};
\t\t\tbuildPhases = (
\t\t\t\t{test_sources_phase} /* Sources */,
\t\t\t\t{test_frameworks_phase} /* Frameworks */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t\t{dependency} /* PBXTargetDependency */,
\t\t\t);
\t\t\tname = PinatorTests;
\t\t\tproductName = PinatorTests;
\t\t\tproductReference = {test_product} /* PinatorTests.xctest */;
\t\t\tproductType = "com.apple.product-type.bundle.unit-test";
\t\t}};"""
    )

    add(
        f"""\t\t{project_id} /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastUpgradeCheck = 2600;
\t\t\t\tTargetAttributes = {{
\t\t\t\t\t{app_target} = {{
\t\t\t\t\t\tCreatedOnToolsVersion = 26.0;
\t\t\t\t\t}};
\t\t\t\t}};
\t\t\t}};
\t\t\tbuildConfigurationList = {project_list};
\t\t\tcompatibilityVersion = "Xcode 14.0";
\t\t\tdevelopmentRegion = ru;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\tru,
\t\t\t\ten,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = {root_group};
\t\t\tproductRefGroup = {products_group};
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t{app_target} /* Pinator */,
\t\t\t\t{test_target} /* PinatorTests */,
\t\t\t);
\t\t}};"""
    )

    body = "\n".join(objects)
    pbx = f"""// !$*UTF8*$!
{{
\tarchiveVersion = 1;
\tclasses = {{
\t}};
\tobjectVersion = 56;
\tobjects = {{

{body}
\t}};
\trootObject = {project_id} /* Project object */;
}}
"""
    proj_dir = PROJECT
    proj_dir.mkdir(parents=True, exist_ok=True)
    (proj_dir / "project.pbxproj").write_text(pbx, encoding="utf-8")
    workspace = proj_dir / "project.xcworkspace"
    workspace.mkdir(exist_ok=True)
    (workspace / "contents.xcworkspacedata").write_text(
        """<?xml version="1.0" encoding="UTF-8"?>
<Workspace
   version = "1.0">
   <FileRef
      location = "self:">
   </FileRef>
</Workspace>
""",
        encoding="utf-8",
    )
    scheme_dir = proj_dir / "xcshareddata" / "xcschemes"
    scheme_dir.mkdir(parents=True, exist_ok=True)
    (scheme_dir / "Pinator.xcscheme").write_text(
        f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "2600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{app_target}"
               BuildableName = "Pinator.app"
               BlueprintName = "Pinator"
               ReferencedContainer = "container:Pinator.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "NO"
            buildForProfiling = "NO"
            buildForArchiving = "NO"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{test_target}"
               BuildableName = "PinatorTests.xctest"
               BlueprintName = "PinatorTests"
               ReferencedContainer = "container:Pinator.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{test_target}"
               BuildableName = "PinatorTests.xctest"
               BlueprintName = "PinatorTests"
               ReferencedContainer = "container:Pinator.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{app_target}"
            BuildableName = "Pinator.app"
            BlueprintName = "Pinator"
            ReferencedContainer = "container:Pinator.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{app_target}"
            BuildableName = "Pinator.app"
            BlueprintName = "Pinator"
            ReferencedContainer = "container:Pinator.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
""",
        encoding="utf-8",
    )
    print(proj_dir / "project.pbxproj")


if __name__ == "__main__":
    main()
