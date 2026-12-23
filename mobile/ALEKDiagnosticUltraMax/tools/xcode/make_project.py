#!/usr/bin/env python3
"""ALEKDiagnostic.xcodeproj — Xcode 16-ის სინქრონიზებული საქაღალდეებით (ახალი ფაილი თავად ემატება პროექტს).
გაშვება: python3 tools/xcode/make_project.py   (პროექტი უკვე შექმნილია; საჭიროა მხოლოდ პარამეტრების შეცვლისას)"""
import hashlib, os
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
NAME, BUNDLE, VERSION, BUILD = 'ALEKDiagnostic', 'best.alek.diagnosticmobile', '9.3', '930'
def i(k): return hashlib.md5(('alek-' + k).encode()).hexdigest()[:24].upper()
def cfg(d): return '{\n' + ''.join(f'\t\t\t\t{k} = {q(v)};\n' for k, v in sorted(d.items())) + '\t\t\t}'
def q(v):
    if isinstance(v, list): return '(' + ' '.join(q(x) + ',' for x in v) + ')'
    v = str(v)
    return v if v and all(c.isalnum() or c in '_./' for c in v) else '"' + v.replace('"', '\\"') + '"'
O = []
def obj(k, isa, body): O.append((isa, f'\t\t{i(k)} = {{\n\t\t\tisa = {isa};\n{body}\t\t}};\n'))
def configs(k, debug, release):
    for n, d in (('Debug', debug), ('Release', release)): obj(k + n, 'XCBuildConfiguration', f'\t\t\tbuildSettings = {cfg(d)};\n\t\t\tname = {n};\n')
    obj(k + 'list', 'XCConfigurationList', f'\t\t\tbuildConfigurations = ({i(k + "Debug")}, {i(k + "Release")});\n\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n')

base = dict(ALWAYS_SEARCH_USER_PATHS='NO', CLANG_ENABLE_MODULES='YES', CLANG_ENABLE_OBJC_ARC='YES', COPY_PHASE_STRIP='NO', ENABLE_USER_SCRIPT_SANDBOXING='YES', IPHONEOS_DEPLOYMENT_TARGET='17.0', SDKROOT='iphoneos',
            SWIFT_VERSION='5.0', MARKETING_VERSION=VERSION, CURRENT_PROJECT_VERSION=BUILD, GCC_C_LANGUAGE_STANDARD='gnu17', CLANG_WARN_BOOL_CONVERSION='YES', LOCALIZATION_PREFERS_STRING_CATALOGS='YES')
configs('proj', {**base, 'DEBUG_INFORMATION_FORMAT': 'dwarf', 'ENABLE_TESTABILITY': 'YES', 'GCC_OPTIMIZATION_LEVEL': '0', 'ONLY_ACTIVE_ARCH': 'YES', 'SWIFT_ACTIVE_COMPILATION_CONDITIONS': 'DEBUG $(inherited)', 'SWIFT_OPTIMIZATION_LEVEL': '-Onone'},
        {**base, 'DEBUG_INFORMATION_FORMAT': 'dwarf-with-dsym', 'ENABLE_NS_ASSERTIONS': 'NO', 'SWIFT_COMPILATION_MODE': 'wholemodule', 'VALIDATE_PRODUCT': 'YES'})
app = dict(ASSETCATALOG_COMPILER_APPICON_NAME='AppIcon', ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES='AppIconLight', ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME='AccentColor', CODE_SIGN_STYLE='Automatic', DEVELOPMENT_TEAM='',
           GENERATE_INFOPLIST_FILE='NO', INFOPLIST_FILE='App/Info.plist', LD_RUNPATH_SEARCH_PATHS=['$(inherited)', '@executable_path/Frameworks'], PRODUCT_BUNDLE_IDENTIFIER=BUNDLE, PRODUCT_NAME='$(TARGET_NAME)', TARGETED_DEVICE_FAMILY='1,2')
configs('app', app, app)
t = dict(CODE_SIGN_STYLE='Automatic', DEVELOPMENT_TEAM='', GENERATE_INFOPLIST_FILE='YES', PRODUCT_NAME='$(TARGET_NAME)', TARGETED_DEVICE_FAMILY='1,2')
u = {**t, 'PRODUCT_BUNDLE_IDENTIFIER': BUNDLE + '.tests', 'TEST_HOST': f'$(BUILT_PRODUCTS_DIR)/{NAME}.app/{NAME}', 'BUNDLE_LOADER': '$(TEST_HOST)'}
configs('unit', u, u)
x = {**t, 'PRODUCT_BUNDLE_IDENTIFIER': BUNDLE + '.uitests', 'TEST_TARGET_NAME': NAME}
configs('ui', x, x)

for k, p in (('sources', 'App/Sources'), ('resources', 'App/Resources'), ('tests', 'App/Tests'), ('uitests', 'App/UITests')):
    obj(k, 'PBXFileSystemSynchronizedRootGroup', f'\t\t\tpath = {p.split("/")[1]};\n\t\t\tsourceTree = "<group>";\n')
obj('plist', 'PBXFileReference', '\t\t\tlastKnownFileType = text.plist.xml;\n\t\t\tpath = Info.plist;\n\t\t\tsourceTree = "<group>";\n')
obj('appGroup', 'PBXGroup', f'\t\t\tchildren = ({i("sources")}, {i("resources")}, {i("plist")}, {i("tests")}, {i("uitests")});\n\t\t\tpath = App;\n\t\t\tsourceTree = "<group>";\n')
for k, n, ty in (('appProduct', NAME + '.app', 'wrapper.application'), ('unitProduct', 'ALEKUnitTests.xctest', 'wrapper.cfbundle'), ('uiProduct', 'ALEKUITests.xctest', 'wrapper.cfbundle')):
    obj(k, 'PBXFileReference', f'\t\t\texplicitFileType = {ty};\n\t\t\tincludeInIndex = 0;\n\t\t\tpath = {n};\n\t\t\tsourceTree = BUILT_PRODUCTS_DIR;\n')
obj('products', 'PBXGroup', f'\t\t\tchildren = ({i("appProduct")}, {i("unitProduct")}, {i("uiProduct")});\n\t\t\tname = Products;\n\t\t\tsourceTree = "<group>";\n')
obj('root', 'PBXGroup', f'\t\t\tchildren = ({i("appGroup")}, {i("products")});\n\t\t\tsourceTree = "<group>";\n')
obj('pkg', 'XCLocalSwiftPackageReference', '\t\t\trelativePath = AlekCore;\n')
obj('appCore', 'XCSwiftPackageProductDependency', '\t\t\tproductName = AlekCore;\n')
obj('coreBuild', 'PBXBuildFile', f'\t\t\tproductRef = {i("appCore")};\n')
for k in ('app', 'unit', 'ui'):
    obj(k + 'S', 'PBXSourcesBuildPhase', '\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = ();\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n')
    obj(k + 'F', 'PBXFrameworksBuildPhase', f'\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = ({i("coreBuild") + "," if k == "app" else ""});\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n')
    obj(k + 'R', 'PBXResourcesBuildPhase', '\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = ();\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n')
for k in ('unit', 'ui'):
    obj(k + 'Proxy', 'PBXContainerItemProxy', f'\t\t\tcontainerPortal = {i("project")};\n\t\t\tproxyType = 1;\n\t\t\tremoteGlobalIDString = {i("app")};\n\t\t\tremoteInfo = {NAME};\n')
    obj(k + 'Dep', 'PBXTargetDependency', f'\t\t\ttarget = {i("app")};\n\t\t\ttargetProxy = {i(k + "Proxy")};\n')
def target(k, name, product, ty, groups, deps, pk):
    obj(k, 'PBXNativeTarget', f'\t\t\tbuildConfigurationList = {i(k + "list")};\n\t\t\tbuildPhases = ({i(k + "S")}, {i(k + "F")}, {i(k + "R")});\n\t\t\tbuildRules = ();\n\t\t\tdependencies = ({deps});\n\t\t\tfileSystemSynchronizedGroups = ({", ".join(i(g) for g in groups)});\n'
        f'\t\t\tname = {name};\n\t\t\tpackageProductDependencies = ({pk});\n\t\t\tproductName = {name};\n\t\t\tproductReference = {i(product)};\n\t\t\tproductType = "{ty}";\n')
target('app', NAME, 'appProduct', 'com.apple.product-type.application', ['sources', 'resources'], '', i('appCore'))
target('unit', 'ALEKUnitTests', 'unitProduct', 'com.apple.product-type.bundle.unit-test', ['tests'], i('unitDep'), '')
target('ui', 'ALEKUITests', 'uiProduct', 'com.apple.product-type.bundle.ui-testing', ['uitests'], i('uiDep'), '')
obj('project', 'PBXProject', f'\t\t\tattributes = {{BuildIndependentTargetsInParallel = 1; LastSwiftUpdateCheck = 1640; LastUpgradeCheck = 1640; TargetAttributes = {{{i("unit")} = {{TestTargetID = {i("app")};}}; {i("ui")} = {{TestTargetID = {i("app")};}};}};}};\n'
    f'\t\t\tbuildConfigurationList = {i("projlist")};\n\t\t\tdevelopmentRegion = ka;\n\t\t\thasScannedForEncodings = 0;\n\t\t\tknownRegions = (ka, Base);\n\t\t\tmainGroup = {i("root")};\n\t\t\tminimizedProjectReferenceProxies = 1;\n'
    f'\t\t\tpackageReferences = ({i("pkg")});\n\t\t\tpreferredProjectObjectVersion = 77;\n\t\t\tproductRefGroup = {i("products")};\n\t\t\tprojectDirPath = "";\n\t\t\tprojectRoot = "";\n\t\t\ttargets = ({i("app")}, {i("unit")}, {i("ui")});\n')
out = '// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {};\n\tobjectVersion = 77;\n\tobjects = {\n'
for isa in sorted({a for a, _ in O}): out += f'\n/* Begin {isa} section */\n' + ''.join(b for a, b in sorted(O) if a == isa) + f'/* End {isa} section */\n'
out += f'\t}};\n\trootObject = {i("project")};\n}}\n'
P = os.path.join(ROOT, NAME + '.xcodeproj'); os.makedirs(P + '/xcshareddata/xcschemes', exist_ok=True)
open(P + '/project.pbxproj', 'w').write(out)
ref = lambda k, n: f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{i(k)}" BuildableName="{n}" BlueprintName="{n.split(".")[0]}" ReferencedContainer="container:{NAME}.xcodeproj"/>'
open(P + f'/xcshareddata/xcschemes/{NAME}.xcscheme', 'w').write(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1640" version="1.7">
   <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref("app", NAME + ".app")}</BuildActionEntry></BuildActionEntries></BuildAction>
   <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables>
      <TestableReference skipped="NO">{ref("unit", "ALEKUnitTests.xctest")}</TestableReference>
      <TestableReference skipped="NO">{ref("ui", "ALEKUITests.xctest")}</TestableReference>
   </Testables></TestAction>
   <LaunchAction buildConfiguration="Release" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref("app", NAME + ".app")}</BuildableProductRunnable></LaunchAction>
   <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref("app", NAME + ".app")}</BuildableProductRunnable></ProfileAction>
   <AnalyzeAction buildConfiguration="Debug"/>
   <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''')
print('ok', len(O), 'ობიექტი')
