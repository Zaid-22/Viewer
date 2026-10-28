#!/usr/bin/env python3
"""Generate a conventional Xcode project using only Python's standard library."""
from pathlib import Path
import hashlib
import json
root=Path(__file__).resolve().parents[1]
objects={}
def uid(key): return hashlib.sha1(key.encode()).hexdigest()[:24].upper()
def add(key, value):
    identifier=uid(key); objects[identifier]=value; return identifier
class Ref(str): pass
def ref(key): return Ref(uid(key))
def q(value):
    if isinstance(value,Ref):return str(value)
    if isinstance(value,dict):return '{ '+ ' '.join(f'{k} = {q(v)};' for k,v in value.items())+' }'
    if isinstance(value,list):return '( '+', '.join(q(v) for v in value)+', )' if value else '( )'
    return json.dumps(str(value))
sources=sorted((root/'Sources/Folio').rglob('*.swift'))
tests=sorted((root/'Tests/FolioTests').glob('*.swift'))
source_refs=[];test_refs=[]
for path in sources+tests:
    relative=str(path.relative_to(root)); key='file:'+relative
    add(key,{'isa':'PBXFileReference','lastKnownFileType':'sourcecode.swift','path':relative,'sourceTree':'SOURCE_ROOT'})
    add('build:'+relative,{'isa':'PBXBuildFile','fileRef':ref(key)})
    (source_refs if path in sources else test_refs).append(ref(key))
configs=[]
for name in ['Info.plist','Folio.entitlements','AppIcon.icns']:
    key='config:'+name; configs.append(ref(key))
    add(key,{'isa':'PBXFileReference','lastKnownFileType':'image.icns' if name.endswith('icns') else 'text.plist.xml','path':'Configuration/'+name,'sourceTree':'SOURCE_ROOT'})
add('icon-build',{'isa':'PBXBuildFile','fileRef':ref('config:AppIcon.icns')})
add('fixtures',{'isa':'PBXFileReference','lastKnownFileType':'folder','path':'Fixtures','sourceTree':'SOURCE_ROOT'})
add('fixtures-build',{'isa':'PBXBuildFile','fileRef':ref('fixtures')})
add('app-product',{'isa':'PBXFileReference','explicitFileType':'wrapper.application','path':'Viewer.app','sourceTree':'BUILT_PRODUCTS_DIR'})
add('test-product',{'isa':'PBXFileReference','explicitFileType':'wrapper.cfbundle','path':'FolioTests.xctest','sourceTree':'BUILT_PRODUCTS_DIR'})
add('sources-group',{'isa':'PBXGroup','name':'Viewer','children':source_refs,'sourceTree':'<group>'})
add('tests-group',{'isa':'PBXGroup','name':'Tests','children':test_refs+[ref('fixtures')],'sourceTree':'<group>'})
add('config-group',{'isa':'PBXGroup','name':'Configuration','children':configs,'sourceTree':'<group>'})
add('products',{'isa':'PBXGroup','name':'Products','children':[ref('app-product'),ref('test-product')],'sourceTree':'<group>'})
add('main-group',{'isa':'PBXGroup','children':[ref('sources-group'),ref('tests-group'),ref('config-group'),ref('products')],'sourceTree':'<group>'})
for target,files in [('app',sources),('test',tests)]:
    add(target+'-sources',{'isa':'PBXSourcesBuildPhase','buildActionMask':2147483647,'files':[ref('build:'+str(p.relative_to(root))) for p in files],'runOnlyForDeploymentPostprocessing':0})
    add(target+'-frameworks',{'isa':'PBXFrameworksBuildPhase','buildActionMask':2147483647,'files':[],'runOnlyForDeploymentPostprocessing':0})
    add(target+'-resources',{'isa':'PBXResourcesBuildPhase','buildActionMask':2147483647,'files':[ref('icon-build')] if target=='app' else [ref('fixtures-build')],'runOnlyForDeploymentPostprocessing':0})
add('dependency-proxy',{'isa':'PBXContainerItemProxy','containerPortal':ref('project'),'proxyType':1,'remoteGlobalIDString':ref('app'),'remoteInfo':'Viewer'})
add('dependency',{'isa':'PBXTargetDependency','target':ref('app'),'targetProxy':ref('dependency-proxy')})
for target in ['project','app','test']:
    for configuration in ['Debug','Release']:
        settings={}
        if target=='project':
            settings={'MACOSX_DEPLOYMENT_TARGET':'14.0','SDKROOT':'macosx','SWIFT_VERSION':'5.0','CLANG_ENABLE_MODULES':'YES','CLANG_ENABLE_OBJC_ARC':'YES','SWIFT_OPTIMIZATION_LEVEL':'-Onone' if configuration=='Debug' else '-O','DEBUG_INFORMATION_FORMAT':'dwarf' if configuration=='Debug' else 'dwarf-with-dsym','SWIFT_ACTIVE_COMPILATION_CONDITIONS':'DEBUG' if configuration=='Debug' else '', 'ENABLE_TESTABILITY':'YES' if configuration=='Debug' else 'NO'}
        elif target=='app':
            settings={'PRODUCT_NAME':'Viewer','PRODUCT_MODULE_NAME':'Folio','PRODUCT_BUNDLE_IDENTIFIER':'com.zaid.Folio','INFOPLIST_FILE':'Configuration/Info.plist','CODE_SIGN_ENTITLEMENTS':'Configuration/Folio.entitlements','CODE_SIGN_STYLE':'Automatic','ENABLE_APP_SANDBOX':'YES','ENABLE_HARDENED_RUNTIME':'YES','OTHER_LDFLAGS':['$(inherited)','-lz'],'LD_RUNPATH_SEARCH_PATHS':['$(inherited)','@executable_path/../Frameworks'],'SWIFT_EMIT_LOC_STRINGS':'YES'}
        else:
            settings={'PRODUCT_NAME':'FolioTests','PRODUCT_BUNDLE_IDENTIFIER':'com.zaid.FolioTests','GENERATE_INFOPLIST_FILE':'YES','TEST_HOST':'$(BUILT_PRODUCTS_DIR)/Viewer.app/Contents/MacOS/Viewer','BUNDLE_LOADER':'$(TEST_HOST)','CODE_SIGN_STYLE':'Automatic','LD_RUNPATH_SEARCH_PATHS':['$(inherited)','@executable_path/../Frameworks','@loader_path/../Frameworks']}
        add(target+'-'+configuration,{'isa':'XCBuildConfiguration','buildSettings':settings,'name':configuration})
    add(target+'-configs',{'isa':'XCConfigurationList','buildConfigurations':[ref(target+'-Debug'),ref(target+'-Release')],'defaultConfigurationIsVisible':0,'defaultConfigurationName':'Release'})
for target,name,product in [('app','Viewer','com.apple.product-type.application'),('test','FolioTests','com.apple.product-type.bundle.unit-test')]:
    add(target,{'isa':'PBXNativeTarget','name':name,'productName':name,'productType':product,'productReference':ref(target+'-product'),'buildConfigurationList':ref(target+'-configs'),'buildPhases':[ref(target+'-sources'),ref(target+'-frameworks'),ref(target+'-resources')],'buildRules':[],'dependencies':[ref('dependency')] if target=='test' else []})
add('project',{'isa':'PBXProject','attributes':{'LastUpgradeCheck':'1600','BuildIndependentTargetsInParallel':'YES'},'buildConfigurationList':ref('project-configs'),'compatibilityVersion':'Xcode 14.0','developmentRegion':'en','knownRegions':['en','Base'],'mainGroup':ref('main-group'),'productRefGroup':ref('products'),'projectDirPath':'','projectRoot':'','targets':[ref('app'),ref('test')]})
project=root/'Viewer.xcodeproj'; project.mkdir(exist_ok=True)
(project/'project.pbxproj').write_text('// !$*UTF8*$!\n'+q({'archiveVersion':1,'classes':{},'objectVersion':56,'objects':objects,'rootObject':ref('project')})+'\n')
scheme_dir=project/'xcshareddata/xcschemes'; scheme_dir.mkdir(parents=True,exist_ok=True)
def buildref(target,name):return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{uid(target)}" BuildableName="{name}" BlueprintName="{name.split(".")[0]}" ReferencedContainer="container:Viewer.xcodeproj"/>'
(scheme_dir/'Viewer.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3"><BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{buildref('app','Viewer.app')}</BuildActionEntry></BuildActionEntries></BuildAction><TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO">{buildref('test','FolioTests.xctest')}</TestableReference></Testables></TestAction><LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{buildref('app','Viewer.app')}</BuildableProductRunnable></LaunchAction><ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{buildref('app','Viewer.app')}</BuildableProductRunnable></ProfileAction><AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/></Scheme>''')
print('Generated Viewer.xcodeproj')
