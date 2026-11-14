#!/usr/bin/env python3
"""Deterministic Xcode project; no third-party generator or dependency manager."""
from pathlib import Path
import hashlib
import json
import sys
stage = int(sys.argv[1]) if len(sys.argv) > 1 else 6
root = Path(__file__).resolve().parents[1]
objects = {}
def uid(name): return hashlib.sha1(name.encode()).hexdigest()[:24].upper()
def add(name, text):
    key = uid(name)
    objects[key] = text
    return key
def quoted(text): return json.dumps(str(text))
def ids(values): return '(' + ', '.join(values) + (',' if values else '') + ')'
app_sources, test_sources, resources, test_resources, groups = [], [], [], [], {}
for folder in ['OKMoment', 'Tests']:
    refs = []
    for path in sorted((root / folder).rglob('*')):
        # A Core ML package is one Xcode resource, not a collection of files.
        if any(parent.suffix == '.mlpackage' for parent in path.parents): continue
        if not path.is_file() and path.suffix != '.mlpackage': continue
        if folder == 'Tests' and stage < 6: continue
        if 'Pipeline' in path.parts and stage < 2: continue
        if 'Storage' in path.parts and stage < 4: continue
        if path.name == 'PreferenceStore.swift' and stage < 6: continue
        relative = path.relative_to(root).as_posix()
        ext = path.suffix
        filetype = {'.swift':'sourcecode.swift','.plist':'text.plist.xml','.json':'text.json','.cube':'text','.xcprivacy':'text.xml','.mlpackage':'folder.mlpackage'}.get(ext, 'file')
        ref = add(relative, f'{{isa = PBXFileReference; lastKnownFileType = {filetype}; path = {quoted(relative)}; sourceTree = SOURCE_ROOT; }}')
        refs.append(ref)
        if ext == '.swift':
            build = add('build:'+relative, f'{{isa = PBXBuildFile; fileRef = {ref}; }}')
            (test_sources if folder == 'Tests' else app_sources).append(build)
        elif folder == 'OKMoment' and path.name != 'Info.plist':
            build = add('build:'+relative, f'{{isa = PBXBuildFile; fileRef = {ref}; }}')
            resources.append(build)
        elif folder == 'Tests':
            build = add('build:'+relative, f'{{isa = PBXBuildFile; fileRef = {ref}; }}')
            test_resources.append(build)
    groups[folder] = add('group:'+folder, f'{{isa = PBXGroup; children = {ids(refs)}; name = {folder}; sourceTree = "<group>"; }}')
app_product = add('app-product','{isa = PBXFileReference; explicitFileType = wrapper.application; path = OKMoment.app; sourceTree = BUILT_PRODUCTS_DIR; }')
test_product = add('test-product','{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = OKMomentTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }')
products = add('products',f'{{isa = PBXGroup; children = {ids([app_product,test_product])}; name = Products; sourceTree = "<group>"; }}')
main_group = add('main-group',f'{{isa = PBXGroup; children = {ids([*groups.values(), products])}; sourceTree = "<group>"; }}')
def phase(name, isa, files): return add(name,f'{{isa = {isa}; buildActionMask = 2147483647; files = {ids(files)}; runOnlyForDeploymentPostprocessing = 0; }}')
app_phases = [phase('app-sources','PBXSourcesBuildPhase', app_sources),phase('app-frameworks','PBXFrameworksBuildPhase',[]),phase('app-resources','PBXResourcesBuildPhase',resources)]
test_phases = [phase('test-sources','PBXSourcesBuildPhase',test_sources),phase('test-frameworks','PBXFrameworksBuildPhase',[]),phase('test-resources','PBXResourcesBuildPhase',test_resources)]
def configs(prefix, settings):
    entries=[]
    for mode in ['Debug','Release']:
        values=dict(settings)
        values['SWIFT_OPTIMIZATION_LEVEL'] = '-Onone' if mode=='Debug' else '-O'
        if mode=='Debug': values['SWIFT_ACTIVE_COMPILATION_CONDITIONS']='DEBUG'; values['ENABLE_TESTABILITY']='YES'
        content=' '.join(k+' = '+quoted(v)+';' for k,v in values.items())
        entries.append(add(prefix+mode,f'{{isa = XCBuildConfiguration; buildSettings = {{{content}}}; name = {mode}; }}'))
    return add(prefix+'configs',f'{{isa = XCConfigurationList; buildConfigurations = {ids(entries)}; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }}')
common={'IPHONEOS_DEPLOYMENT_TARGET':'17.0','SDKROOT':'iphoneos','SWIFT_VERSION':'5.0','CLANG_ENABLE_MODULES':'YES','CLANG_ENABLE_OBJC_ARC':'YES','GCC_C_LANGUAGE_STANDARD':'gnu17','SWIFT_STRICT_CONCURRENCY':'targeted'}
project_configs=configs('project',common)
app_configs=configs('app',{'PRODUCT_BUNDLE_IDENTIFIER':'com.khyronlu.okmoment','PRODUCT_NAME':'$(TARGET_NAME)','INFOPLIST_FILE':'OKMoment/Info.plist','CODE_SIGN_STYLE':'Automatic','TARGETED_DEVICE_FAMILY':'1','SUPPORTED_PLATFORMS':'iphoneos iphonesimulator','SUPPORTS_MACCATALYST':'NO','LD_RUNPATH_SEARCH_PATHS':'$(inherited) @executable_path/Frameworks'})
test_configs=configs('test',{'PRODUCT_BUNDLE_IDENTIFIER':'com.khyronlu.okmoment.tests','PRODUCT_NAME':'$(TARGET_NAME)','GENERATE_INFOPLIST_FILE':'YES','CODE_SIGN_STYLE':'Automatic','TARGETED_DEVICE_FAMILY':'1','TEST_HOST':'$(BUILT_PRODUCTS_DIR)/OKMoment.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/OKMoment','BUNDLE_LOADER':'$(TEST_HOST)','LD_RUNPATH_SEARCH_PATHS':'$(inherited) @executable_path/Frameworks @loader_path/Frameworks'})
app_id=uid('app-target'); project_id=uid('project')
proxy=add('proxy',f'{{isa = PBXContainerItemProxy; containerPortal = {project_id}; proxyType = 1; remoteGlobalIDString = {app_id}; remoteInfo = OKMoment; }}')
dependency=add('dependency',f'{{isa = PBXTargetDependency; target = {app_id}; targetProxy = {proxy}; }}')
add('app-target',f'{{isa = PBXNativeTarget; buildConfigurationList = {app_configs}; buildPhases = {ids(app_phases)}; buildRules = (); dependencies = (); name = OKMoment; productName = OKMoment; productReference = {app_product}; productType = "com.apple.product-type.application"; }}')
test_id=add('test-target',f'{{isa = PBXNativeTarget; buildConfigurationList = {test_configs}; buildPhases = {ids(test_phases)}; buildRules = (); dependencies = {ids([dependency])}; name = OKMomentTests; productName = OKMomentTests; productReference = {test_product}; productType = "com.apple.product-type.bundle.unit-test"; }}')
add('project',f'{{isa = PBXProject; attributes = {{BuildIndependentTargetsInParallel = YES; LastSwiftUpdateCheck = 1640; LastUpgradeCheck = 1640; TargetAttributes = {{{app_id} = {{CreatedOnToolsVersion = 16.4; }}; {test_id} = {{CreatedOnToolsVersion = 16.4; TestTargetID = {app_id}; }}; }}; }}; buildConfigurationList = {project_configs}; compatibilityVersion = "Xcode 14.0"; developmentRegion = zh-Hans; hasScannedForEncodings = 0; knownRegions = (en, Base, "zh-Hans"); mainGroup = {main_group}; productRefGroup = {products}; projectDirPath = ""; projectRoot = ""; targets = {ids([app_id,test_id])}; }}')
project = '// !$*UTF8*$!\n{ archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n'
project += '\n'.join(k+' = '+v+';' for k,v in objects.items())
project += '\n}; rootObject = '+project_id+'; }\n'
(root/'OKMoment.xcodeproj/project.pbxproj').write_text(project)
def ref(identifier,name): return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{identifier}" BuildableName="{name}" BlueprintName="{name.split(chr(46))[0]}" ReferencedContainer="container:OKMoment.xcodeproj"/>'
app_ref=ref(app_id,'OKMoment.app'); test_ref=ref(test_id,'OKMomentTests.xctest')
scheme=f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1640" version="1.3">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{app_ref}</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO">{test_ref}</TestableReference></Testables></TestAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{app_ref}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{app_ref}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>'''
(root/'OKMoment.xcodeproj/xcshareddata/xcschemes/OKMoment.xcscheme').write_text(scheme)
print('Generated Xcode project:',len(app_sources),'app sources,',len(test_sources),'tests')
