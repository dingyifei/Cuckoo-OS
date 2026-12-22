import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {validateHost,validateOptions,validateResearchPair,entitlementsFor,locationUsageFor} from './package.mjs';
import {inspectedHost} from './host-compatibility.mjs';
import {inspectMachO,addEmbeddedLoad} from './macho-embed.mjs';
import {patch,verifyRoute} from './patch-route.mjs';
// The stock 1.0.21/1 app, the only host. The 1.0.7/230 and 1.0.11/259 identities stay here only as hosts that must be refused.
const info={CFBundleIdentifier:'com.rayneo.venus.pub',CFBundleExecutable:'Runner',CFBundleShortVersionString:'1.0.21',CFBundleVersion:'1'};
const uuid1021='74da0780dcf0384f9e841ac12f56cdf5';
const old107={info:{...info,CFBundleShortVersionString:'1.0.7',CFBundleVersion:'230'},uuid:'410defdbf93739eaacf2f616abff9d0b'};
const old1011={info:{...info,CFBundleShortVersionString:'1.0.11',CFBundleVersion:'259'},uuid:'22724c972ef9388d8e6a6e051855a555'};
const options={app:'/example/Runner.app',addon:'/example/addon.dylib',profile:'/example/profile.mobileprovision',out:'/example/new-ios1021-package',identity:'A'.repeat(40),device:'TEST-DEVICE-01',bundle:'com.rayneo.venus.pub',firmware:'/example/TMG12.zip','stock-firmware':'/example/stock.zip',host:'ios1021',release:'c39'};
test('exact version, build and UUID of the inspected hosts; mismatches and old hosts rejected',()=>{
 assert.ok(inspectedHost(info,uuid1021));
 assert.equal(inspectedHost({...info,CFBundleVersion:'2'},uuid1021),null);
 assert.equal(inspectedHost(info,old1011.uuid),null);
 // 1.0.37/557 is known as download-only; neither host's image passes under the other's version or build.
 const info1037={...info,CFBundleShortVersionString:'1.0.37',CFBundleVersion:'557'},uuid1037='539482cdeb3c3a17b4f2620f527df8a0',h=inspectedHost(info1037,uuid1037);
 assert.equal(h.profile,'ios1037-download');assert.equal(h.downloadOnly,true);assert.equal(h.staleSignature,true);
 assert.equal(inspectedHost(info,uuid1037),null);assert.equal(inspectedHost(info1037,uuid1021),null);
 for(const bad of [{CFBundleVersion:'556'},{CFBundleVersion:'558'},{CFBundleShortVersionString:'1.0.36'},{CFBundleIdentifier:'example.other'},{CFBundleExecutable:'Other'}])assert.equal(inspectedHost({...info1037,...bad},uuid1037),null);
 const nat=fs.readFileSync(new URL('./HostCompatibility.h',import.meta.url),'utf8').match(/"1\.0\.37"\]&&\[build isEqual:@"557"\]\)return @"([0-9A-F-]{36})"/);
 assert.ok(nat);assert.equal(nat[1].replaceAll('-','').toLowerCase(),uuid1037);
 // An old real host (1.0.2 to 1.0.11) is unknown now, so macho-embed refuses it like any unsupported app.
 for(const old of [old107,old1011,{info:{...info,CFBundleShortVersionString:'1.0.5',CFBundleVersion:'201'},uuid:'748fd301da603095a2449bd0558faca5'}])assert.equal(inspectedHost(old.info,old.uuid),null);
});
// There is no default host: a packaging without --host, or with a removed host, is refused.
test('--host is required; the removed 1.0.7 and 1.0.11 hosts are unknown; other candidates rejected',()=>{
 const {host,...noHost}=options;
 validateOptions(options); // each refusal below is about the one thing it changes
 assert.throws(()=>validateOptions(noHost),/host_required/);
 for(const removed of ['ios107','ios1011','ios1011-download','1011','107',''])assert.throws(()=>validateOptions({...options,host:removed}),/unknown_host_profile/,removed);
 for(const flag of ['TMG11','TMG9','TMG8','TMG7','TMG6','TMG5','TMG4','TMG3','TMG2','TMIG1','enabled',''])assert.throws(()=>validateOptions({...options,'experimental-ota':flag}));
 assert.throws(()=>validateOptions({...options,firmware:undefined}));
 // The release lists a stock package: its ZIP is required, as an absolute path.
 assert.throws(()=>validateOptions({...options,'stock-firmware':undefined}),/stock_firmware_resource_required/);
 assert.throws(()=>validateOptions({...options,'stock-firmware':'relative/stock.zip'}),/stock_firmware_resource_required/);
 assert.throws(()=>validateOptions({...options,bundle:'example.other'}));
});
test('entitlements restricted to existing profile grants',()=>{
 const p={certs:[options.identity],devices:[options.device],expires:'2099-01-01T00:00:00Z',entitlements:{'application-identifier':'EXAMPLE.*'}};
 assert.equal(entitlementsFor(p,options)['aps-environment'],undefined);
 assert.throws(()=>entitlementsFor({...p,devices:[]},options));
 assert.throws(()=>entitlementsFor({...p,expires:'2000-01-01T00:00:00Z'},options));
});
test('location prompt follows the linked navigation provider',()=>{
 assert.match(locationUsageFor('_x OBJC_CLASS_$_TIOMapKitNavigationPanel _y'),/turn-by-turn/);
 assert.equal(locationUsageFor('_x'),null);
 assert.equal(locationUsageFor('_TIOMenuLayoutController OBJC_CLASS_$_TIORoadMap'),null);
});
test('unknown original image bytes and private markers rejected',()=>{
 for(const profile of ['ios1021','ios1021-download']){
  assert.throws(()=>validateHost({...info,TIOPackagingRevision:'private'},Buffer.alloc(32),Buffer.alloc(32),profile),/requires_original_ios1021_1/);
  assert.throws(()=>validateHost({...info,CFBundleShortVersionString:'1.0.6'},Buffer.alloc(32),Buffer.alloc(32),profile),/requires_original_ios1021_1/);
  assert.throws(()=>validateHost(info,Buffer.alloc(32),Buffer.alloc(32),profile),/thin arm64 Mach-O/); // not a pinned image
 }
 // No default profile.
 assert.throws(()=>validateHost(info,Buffer.alloc(32),Buffer.alloc(32)),/unknown_host_profile/);
});
test('phone gates require exact host, healthy source and inspected new offsets',()=>{
 const s=fs.readFileSync(new URL('./ExperimentalOTAFlash.m',import.meta.url),'utf8');
 // The full host takes the one flash gate in every build: the download-only refusal first, then the full-host
 // check, then the flash-build return for any other app, where a flash build passes only the empty version query.
 const snapshot=s.slice(s.indexOf('BOOL TIOOTAFlashBlockCallSnapshot('),s.indexOf('BOOL TIOOTAFlashAuthorize('));
 assert.ok(snapshot.indexOf('if(TIOOTADownloadOnlyHost())return DownloadOnlyBlock(')>0);
 assert.ok(snapshot.indexOf('if(TIOOTADownloadOnlyHost())return DownloadOnlyBlock(')<snapshot.indexOf('BOOL full=TIOOTAFullHost();'));
 assert.ok(snapshot.indexOf('BOOL full=TIOOTAFullHost();')<snapshot.indexOf('if(!full&&!TIOOTAFlashBuild())return NO;'));
 assert.match(snapshot,/if\(!full\)return !TIOOTAIsEmptyVersionQuery\(data\);\n\s*NSUInteger grant=\[Current\(\) grant\];[^\n]*\n\s*if\(StartStopped\(data\)\|\|StartOnOtherGround\(data\)\)return YES;\n\s*return !\[Current\(\) allows:data device:args\[@"deviceId"\] uptime:Elapsed\(\) grant:grant\];/);
 assert.match(s,/static NSTimeInterval Elapsed\(void\)\{return clock_gettime_nsec_np\(CLOCK_MONOTONIC\)\/1e9;\}/);assert.doesNotMatch(s,/systemUptime/); // the 15 minutes go on while the phone sleeps
 // The gate never asks the local server, whose status takes the process lock: code holding that lock asks the gate (a deadlock).
 const gateClass=s.slice(s.indexOf('@implementation TIOOTAFlashGate{'),s.indexOf('BOOL TIOOTAFlashBuild(void){'));assert.ok(gateClass.length>2000);assert.doesNotMatch(gateClass,/TIOExperimentalOTAFeed|RequestStop|StartStopped|NSProcessInfo/);
 // No per-frame host check: the exact host and its pinned image are checked once, first thing in TIOOTAFlashAuthorize.
 assert.doesNotMatch(snapshot,/TIOOTA1021HostMatches|TIOHostFullImageMatches|TIOOTAHostMatches/);
 assert.match(s,/BOOL TIOOTAFlashAuthorize\(NSError \*\*error\)\{\n[^\n]*\n(?:\s*\/\/[^\n]*\n)*\s*if\(!TIOOTAHostMatches\(info\)\|\|!TIOHostFullImageMatches\(TIOHostMainImage\(\),info\)\)\{Error\(error,TIOText\(@"ota\.authorize\.host"\)\);return NO;\}/);
 // No arm step, no routing marker and no raw-JSON key check remain.
 assert.doesNotMatch(s,/FlashArm|Disarm|ArmRequired|QueryRouting|ROUTING_MARKER|RawJSON/);
 assert.doesNotMatch(fs.readFileSync(new URL('./OTAHost.h',import.meta.url),'utf8'),/QueryRouting|ROUTING_MARKER|ArmHost/);
 assert.match(s,/bootstrapEligible[\s\S]*?healthPassed/);
 assert.match(fs.readFileSync(new URL('./ExperimentalOTAFeed.m',import.meta.url),'utf8'),/TIOOTAHostProfile\(bundle\.infoDictionary\)[\s\S]*?TIOHostFullImageMatches\(TIOHostMainImage\(\),bundle\.infoDictionary\)[\s\S]*?TIOOTARouteFileMatches\(file,profile\)/);
 assert.equal(fs.existsSync(new URL('./patch-ios106-route.mjs',import.meta.url)),false);
});
// The release ZIP (the gate passes the first release's checked ZIP, C39's TMG26) against that release's pins.
test('exact firmware resource, not a flash authorization',async t=>{
 const p=process.env.TIO_TEST_RELEASE_ZIP;if(!p)return t.skip('set TIO_TEST_RELEASE_ZIP');
 const {releasePins}=await import('./package.mjs');const c39=releasePins('c39'),name=c39.name;
 const b=fs.readFileSync(p),sym='_TIOMenuLayoutController OBJC_CLASS_$_TIORoadMap';
 validateResearchPair(sym,name,b,c39);const bad=Buffer.from(b);bad[bad.length-1]^=1;
 assert.throws(()=>validateResearchPair(sym,name,bad,c39),/navs3_firmware_identity_mismatch/);
 assert.throws(()=>validateResearchPair('',name,b,c39),/addon_required/);
 assert.throws(()=>validateResearchPair(sym,'TMG9',b,c39),/addon_required/);
});
// The stock package (the gate passes the release's checked stock ZIP): accepted only as the stock package, and the
// TMG ZIP or a changed stock ZIP is refused before bundling.
test('stock package ZIP verified before bundling; a wrong second ZIP refused',async t=>{
 const p=process.env.TIO_TEST_STOCK_ZIP;if(!p)return t.skip('set TIO_TEST_STOCK_ZIP');
 const m=await import('./package.mjs');const c39=m.releasePins('c39');const b=fs.readFileSync(p);
 assert.ok(m.validateStockPackage(b,c39));
 const bad=Buffer.from(b);bad[bad.length-1]^=1;assert.throws(()=>m.validateStockPackage(bad,c39),/stock_firmware_identity_mismatch/);
 assert.throws(()=>m.validateStockPackage(b.subarray(1),c39),/stock_firmware_identity_mismatch/);
 assert.throws(()=>validateResearchPair('_TIOMenuLayoutController OBJC_CLASS_$_TIORoadMap',c39.name,b,c39),/navs3_firmware_identity_mismatch/);
 const tmg=process.env.TIO_TEST_RELEASE_ZIP;if(tmg)assert.throws(()=>m.validateStockPackage(fs.readFileSync(tmg),c39),/stock_firmware_identity_mismatch/);
});
// C40's one ZIP, RayNeo's own 1.0.7.22: accepted only as C40's stock package and as its first ZIP, as C41's stock package (never as
// its TMG build), never for C39.
test('C40: the official 1.0.7.22 ZIP is verified before bundling; any other ZIP is refused',async t=>{
 const p=process.env.TIO_TEST_STOCK1722_ZIP;if(!p)return t.skip('set TIO_TEST_STOCK1722_ZIP');
 const m=await import('./package.mjs'),c40=m.releasePins('c40'),c39=m.releasePins('c39'),b=fs.readFileSync(p),sym='_TIOMenuLayoutController OBJC_CLASS_$_TIORoadMap';
 assert.ok(m.validateStockPackage(b,c40));m.validateResearchPair(sym,c40.name,b,c40);
 const bad=Buffer.from(b);bad[bad.length-1]^=1;
 for(const other of [bad,b.subarray(1),undefined,...[process.env.TIO_TEST_RELEASE_ZIP,process.env.TIO_TEST_STOCK_ZIP].filter(Boolean).map(f=>fs.readFileSync(f))]){
  assert.throws(()=>m.validateStockPackage(other,c40),/stock_firmware_identity_mismatch/);assert.throws(()=>m.validateResearchPair(sym,c40.name,other,c40),/navs3_firmware_identity_mismatch/);}
 assert.throws(()=>m.validateStockPackage(b,c39),/stock_firmware_identity_mismatch/);assert.throws(()=>m.validateResearchPair(sym,c39.name,b,c39),/navs3_firmware_identity_mismatch/);
 const c41=m.releasePins('c41');assert.ok(m.validateStockPackage(b,c41));assert.throws(()=>m.validateResearchPair(sym,c41.name,b,c41),/navs3_firmware_identity_mismatch/);
});
import {usageDescriptions,applyUsageDescriptions} from './package.mjs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {execFileSync as runFixtureCommand} from 'node:child_process';
const packageTestDirectory=path.dirname(fileURLToPath(import.meta.url));
function permissionFixture(){
 const root=fs.mkdtempSync(path.join(packageTestDirectory,'build','wp1-permission-'));
 const app=path.join(root,'Runner.app');fs.mkdirSync(app,{recursive:true});
 const info=path.join(app,'Info.plist');
 const base={CFBundleIdentifier:'fixture',NSCameraUsageDescription:'Old base camera.',NSPhotoLibraryAddUsageDescription:'Old base photo add.',NSPhotoLibraryUsageDescription:'Host base photo-library access.',NSMicrophoneUsageDescription:'Host microphone remains unchanged.'};
 const xml='<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>'+Object.entries(base).map(([k,v])=>`<key>${k}</key><string>${v}</string>`).join('')+'</dict></plist>';
 fs.writeFileSync(info,xml);runFixtureCommand('plutil',['-convert','binary1',info]);
 const localizedFiles=[];
 for(const directory of ['zh-Hans-CN.lproj','zh-HK.lproj','zh-TW.lproj']){
  const lproj=path.join(app,directory);fs.mkdirSync(lproj);const strings=path.join(lproj,'InfoPlist.strings');
  fs.writeFileSync(strings,'"NSCameraUsageDescription" = "Host avatar camera.";\n"NSMicrophoneUsageDescription" = "Host voice assistant microphone.";\n"NSPhotoLibraryUsageDescription" = "Host photo library access.";\n');
  runFixtureCommand('plutil',['-convert','binary1',strings]);localizedFiles.push(strings);
 }
 return {root,app,info,strings:localizedFiles[0],hant:localizedFiles.slice(1)};
}
function plistJSON(file){return JSON.parse(runFixtureCommand('plutil',['-convert','json','-o','-',file],{encoding:'utf8'}));}
test('permission usage description variants stay in their allowed languages and write lists',()=>{
 for(const resources of [null,{}]){
  const values=usageDescriptions(resources);
  assert.doesNotMatch(Object.values(values.base).join(' '),/[㐀-鿿]/);
  assert.match(values.zhHans.NSCameraUsageDescription,/[㐀-鿿]/);assert.match(values.zhHans.NSPhotoLibraryAddUsageDescription,/[㐀-鿿]/);
  assert.match(values.zhHant.NSCameraUsageDescription,/[㐀-鿿]/);assert.match(values.zhHant.NSPhotoLibraryAddUsageDescription,/[㐀-鿿]/);
  assert.equal(Object.hasOwn(values.base,'NSMicrophoneUsageDescription'),false);
  assert.deepEqual(values.lproj,['NSCameraUsageDescription','NSPhotoLibraryAddUsageDescription']);
  assert.equal(values.lproj.includes('NSMicrophoneUsageDescription'),false);assert.equal(values.lproj.includes('NSPhotoLibraryUsageDescription'),false);
 }
});
test('applyUsageDescriptions updates only camera and photo-add keys in binary base and lproj files',()=>{
 const f=permissionFixture();try{applyUsageDescriptions(f.app,null);
  const base=plistJSON(f.info),localized=plistJSON(f.strings);
  assert.equal(base.NSCameraUsageDescription,usageDescriptions(null).base.NSCameraUsageDescription);
  assert.equal(base.NSPhotoLibraryAddUsageDescription,usageDescriptions(null).base.NSPhotoLibraryAddUsageDescription);
  assert.equal(base.NSMicrophoneUsageDescription,'Host microphone remains unchanged.');
  assert.equal(base.NSPhotoLibraryUsageDescription,'Host base photo-library access.');
  assert.equal(localized.NSCameraUsageDescription,usageDescriptions(null).zhHans.NSCameraUsageDescription);
  assert.equal(localized.NSPhotoLibraryAddUsageDescription,usageDescriptions(null).zhHans.NSPhotoLibraryAddUsageDescription);
  assert.equal(localized.NSMicrophoneUsageDescription,'Host voice assistant microphone.');
  assert.equal(localized.NSPhotoLibraryUsageDescription,'Host photo library access.');
  for(const file of f.hant){const hant=plistJSON(file);assert.equal(hant.NSCameraUsageDescription,usageDescriptions(null).zhHant.NSCameraUsageDescription);assert.equal(hant.NSPhotoLibraryAddUsageDescription,usageDescriptions(null).zhHant.NSPhotoLibraryAddUsageDescription);assert.equal(hant.NSMicrophoneUsageDescription,'Host voice assistant microphone.');assert.equal(hant.NSPhotoLibraryUsageDescription,'Host photo library access.');}
 }finally{fs.rmSync(f.root,{recursive:true,force:true});}
});
test('translationResources argument does not expand the helper write lists or alter host permission values',()=>{
 const f=permissionFixture();try{applyUsageDescriptions(f.app,{});const base=plistJSON(f.info),localized=plistJSON(f.strings);
  assert.equal(Object.hasOwn(usageDescriptions({}).base,'NSMicrophoneUsageDescription'),false);
  assert.equal(base.NSMicrophoneUsageDescription,'Host microphone remains unchanged.');
  assert.equal(base.NSPhotoLibraryUsageDescription,'Host base photo-library access.');
  assert.equal(localized.NSMicrophoneUsageDescription,'Host voice assistant microphone.');
  assert.equal(localized.NSPhotoLibraryUsageDescription,'Host photo library access.');
 }finally{fs.rmSync(f.root,{recursive:true,force:true});}
});

test('music packaging has no NetEase leftovers or URL-scheme registration',()=>{const s=fs.readFileSync(new URL('./package.mjs',import.meta.url),'utf8');assert.doesNotMatch(s,/B[e]ans|UIBackgroundModes|const music|CFBundleURLTypes/);});
test('firmware candidate keeps the shared resource filename',()=>{const s=fs.readFileSync(new URL('./package.mjs',import.meta.url),'utf8');assert.doesNotMatch(s,/TurboNavigationCandidate/);assert.equal(leakGuard.CANDIDATE_RESOURCE,'TurboWeReadCandidate.zip');assert.match(s,/path\.join\(app,CANDIDATE_RESOURCE\)/);});
test('package does not ship decorative art',()=>{assert.ok(!fs.readFileSync(new URL('./package.mjs',import.meta.url),'utf8').includes('TurboIOArt'));});

// WP7 opt-in wrapper contract: no signing, packaging, or device operations.
import {execFileSync as appleExec} from 'node:child_process';
test('Apple AI wrapper leaves flag-off package argv unchanged',()=>{
 const wrapper=fs.readFileSync(new URL('../scripts/turbo-package.sh',import.meta.url),'utf8');
 assert.match(wrapper,/apple_args=\(\)/);
 assert.match(wrapper,/if \[\[ -n "\$apple_ai_out" \]\]/);
 // The Apple AI flag set feeds the one fresh addon build every package run makes.
 assert.match(wrapper,/build_flags=\(TIO_APPLE_AI=1 [^)]*\)/);
 assert.match(wrapper,/env -i [^\n]*"\$\{build_flags\[@\]\}" bash "\$ED\/build.sh" embedded/);
 assert.match(wrapper,/python3 "\$ED\/apple-ai\/build.py" --out "\$apple_ai_out"/);
 const empty=appleExec('bash',['-c','apple_args=(); set -- existing ${apple_args[@]+"${apple_args[@]}"}; printf "%s\\n" "$@"'],{encoding:'utf8'});
 assert.equal(empty,'existing\n');
 const on=appleExec('bash',['-c','apple_args=(--apple-ai-dylib "/synthetic/module dir/TurboAppleAI.dylib"); set -- existing ${apple_args[@]+"${apple_args[@]}"}; printf "%s\\n" "$@"'],{encoding:'utf8'});
 assert.equal(on,'existing\n--apple-ai-dylib\n/synthetic/module dir/TurboAppleAI.dylib\n');
});

import * as leakGuard from './package.mjs';
import os from 'node:os';
test('private files are rejected by name pattern',()=>{
 assert.equal(typeof leakGuard.privateBundleNames,'function');
 const root=fs.mkdtempSync(path.join(os.tmpdir(),'turbo-leak-guard-'));
 try{
  for(const name of ['TurboIOPrivateTTSBootstrap.json','TurboRideSandboxPrivate.plist','TurboIOPrivateBootstrap.json','TIOAMapPrivate.json','TurboMusicCookieImport.txt','TurboIOKnowledgeConnection.json']){
   fs.writeFileSync(path.join(root,name),'fixture');
   assert.deepEqual(leakGuard.privateBundleNames(root),[name]);
   fs.unlinkSync(path.join(root,name));
  }
  for(const name of ['PrivacyInfo.xcprivacy','Info.plist'])fs.writeFileSync(path.join(root,name),'fixture');
  fs.mkdirSync(path.join(root,'permission_handler_apple_privacy.bundle'));
  assert.deepEqual(leakGuard.privateBundleNames(root),[]);
  fs.writeFileSync(path.join(root,'TurboIOPrivatePreparation.json'),'fixture');
  assert.deepEqual(leakGuard.privateBundleNames(root),['TurboIOPrivatePreparation.json']);
  assert.deepEqual(leakGuard.privateBundleNames(root,leakGuard.ALLOWED_BUNDLE_PRIVATE),[]);
  assert.deepEqual(leakGuard.privateArchiveNames(['Payload/Runner.app/Frameworks/TurboIOPrivateAddon.dylib','Payload/Runner.app/TurboIOPrivatePreparation.json','Payload/Runner.app/']),[]);
  assert.deepEqual(leakGuard.privateArchiveNames(['Payload/Runner.app/TurboRideSandboxPrivate.plist']),['Payload/Runner.app/TurboRideSandboxPrivate.plist']);
  assert.deepEqual(leakGuard.privateArchiveNames(['Payload/Runner.app/Frameworks/TurboIOPrivateTTSBootstrap.json']),['Payload/Runner.app/Frameworks/TurboIOPrivateTTSBootstrap.json']);
  assert.ok(!fs.readFileSync(new URL('./package.mjs',import.meta.url),'utf8').includes('TurboIOPrivateTTS.json'));
 }finally{fs.rmSync(root,{recursive:true,force:true});}
});

test('packaging is self-contained',()=>{
 const source=fs.readFileSync(new URL('./package.mjs',import.meta.url),'utf8');
 assert.doesNotMatch(source,/from ['"]\.\.\//);
 assert.doesNotMatch(source,/['"]\.\.\//);
 assert.ok(!source.includes('focusEdition'));
 // The wizard reads each package's ZIP from the bundle by its fixed resource name (FirmwarePins.h, phone_pins.py),
 // which is the name the packager writes it under.
 const ui=fs.readFileSync(new URL('./ExperimentalOTAUI.m',import.meta.url),'utf8');
 assert.match(ui,/NSString \*resource=package\[@"resource"\];/);assert.doesNotMatch(ui,/@"Turbo[A-Za-z]*Candidate"/);
 const pins=JSON.parse(fs.readFileSync(new URL('./firmware-pins-c39.json',import.meta.url),'utf8'));
 assert.deepEqual(pins.packages.map(e=>e.resource),[leakGuard.CANDIDATE_RESOURCE,leakGuard.STOCK_RESOURCE]);
 assert.equal(leakGuard.STOCK_RESOURCE,'TurboStockFirmware.zip');
 assert.equal([...source.matchAll(/fs\.writeFileSync\(path\.join\(app,CANDIDATE_RESOURCE\),firmware/g)].length,1);
 assert.equal([...source.matchAll(/fs\.writeFileSync\(path\.join\(app,STOCK_RESOURCE\),stockFirmware,\{flag:'wx'\}\)/g)].length,1);
 assert.ok(source.indexOf('validateStockPackage(stockFirmware,release)')<source.indexOf('fs.mkdirSync(destination'),'the stock ZIP is verified before anything is bundled');
 assert.doesNotMatch(source,/path\.join\(app,["\x27][^"\x27]*Candidate\.zip/);
});


test('nested private resources are rejected before signing',()=>{
 const root=fs.mkdtempSync(path.join(os.tmpdir(),'turbo-nested-leak-'));
 try{
  const forbidden=['Frameworks/TurboIOPrivateTTSBootstrap.json','Resources/TurboRideSandboxPrivate.plist','TurboCaptionLicenses/LicensePrivate.txt','Resources/TurboMusicCookieImport.txt','Resources/TurboIOKnowledgeConnection.json','Resources/TurboIOPrivatePreparation.json','Resources/TurboIOPrivateAddon.dylib'];
  for(const name of forbidden){fs.mkdirSync(path.dirname(path.join(root,name)),{recursive:true});fs.writeFileSync(path.join(root,name),'harmless fixture');}
  assert.deepEqual(leakGuard.privateBundleNames(root),[...forbidden].sort());
  assert.deepEqual(leakGuard.privateBundleNames(root,leakGuard.ALLOWED_BUNDLE_PRIVATE),[...forbidden].sort());
 }finally{fs.rmSync(root,{recursive:true,force:true});}
});

test('bundle private allowances match exact regular-file paths',()=>{
 const root=fs.mkdtempSync(path.join(os.tmpdir(),'turbo-private-allowance-'));
 try{
  fs.mkdirSync(path.join(root,'Frameworks'));
  fs.writeFileSync(path.join(root,'Frameworks/TurboIOPrivateAddon.dylib'),'fixture');
  fs.writeFileSync(path.join(root,'TurboIOPrivatePreparation.json'),'fixture');
  assert.deepEqual(leakGuard.privateBundleNames(root),['Frameworks/TurboIOPrivateAddon.dylib','TurboIOPrivatePreparation.json']);
  assert.deepEqual(leakGuard.privateBundleNames(root,leakGuard.ALLOWED_BUNDLE_PRIVATE),[]);
  fs.unlinkSync(path.join(root,'Frameworks/TurboIOPrivateAddon.dylib'));
  fs.mkdirSync(path.join(root,'Frameworks/TurboIOPrivateAddon.dylib'));
  fs.writeFileSync(path.join(root,'Frameworks/TurboIOPrivateAddon.dylib/secret.json'),'fixture');
  assert.deepEqual(leakGuard.privateBundleNames(root,leakGuard.ALLOWED_BUNDLE_PRIVATE),['Frameworks/TurboIOPrivateAddon.dylib','Frameworks/TurboIOPrivateAddon.dylib/secret.json']);
 }finally{fs.rmSync(root,{recursive:true,force:true});}
});

// Download-only 1.0.21/1 profile (C19): stock App.framework, no route patch, no ZIP, no flash marker.
import {HOST_PROFILES,hostProfile,verifyStockApp,verifySignedStockApp} from './package.mjs';
import * as packaging from './package.mjs';
import {stripCodeSignature} from './macho-embed.mjs';
import {createHash} from 'node:crypto';
const optionsDL={app:'/example/Runner.app',addon:'/example/addon.dylib',profile:'/example/profile.mobileprovision',out:'/example/new-ios1021-download-package',identity:'A'.repeat(40),device:'TEST-DEVICE-01',bundle:'com.rayneo.venus.pub',host:'ios1021-download'};
const sha256=b=>createHash('sha256').update(b).digest('hex');
test('host profile table: the two 1.0.21 rows and the full 1.0.37 row only; ios1021-download has no route patch and no firmware',()=>{
 assert.deepEqual(Object.keys(HOST_PROFILES).sort(),['ios1021','ios1021-download','ios1037']);
 assert.throws(()=>hostProfile(),/unknown_host_profile/);
 for(const bad of ['ios107','ios1011','ios1011-download','ios1011-full','IOS1021','1021','__proto__'])assert.throws(()=>hostProfile(bad),/unknown_host_profile/,bad);
 // C19: the download-only 1.0.21/1 row keeps its own pins; no route patch, no firmware. C20 left it exactly as
 // C19 committed it (the snapshot below), and added the separate full row ios1021.
 assert.deepEqual(JSON.parse(JSON.stringify(HOST_PROFILES['ios1021-download'])),{name:'ios1021-download',version:'1.0.21',build:'1',uuid:'74da0780dcf0384f9e841ac12f56cdf5',hostError:'requires_original_ios1021_1',
  acceptedPairs:[['9a226b80d3e32b1ec496f45cd51d46bdf5251650225cec99824d9a897f1dd1f2','0a78cf75acdaf7b9d999cf27edd4ba7424640811e77cd309fc4c27fcb8c49273']],
  frameworks:{'RayneoNet.framework/RayneoNet':'d8befe5f3144d21e4725bc27791c55954a210ee11e5738c197dbb1c18350bfa3','Flutter.framework/Flutter':'4c16499adee04bf904f7795f98e983b9fb593fb93b607ca7941761c2949f0e9a'},
  routes:[['/xrlauncherapi/v1/signApi/gray/upgrade',46796656],['/xrlauncherhwapi/v1/signApi/gray/upgrade',37435136]],
  sourceIPASHA256:'7cecd8847944e118c24beba8d9ae7cb5d42387047e8570feb184dca7f60b8f4a',
  routePatch:false,firmware:false,stripStaleSignature:true,runtimeMarker:'ios1021-download',packagingRevision:'APP1021-DOWNLOAD-ONLY-01'});
 const n=HOST_PROFILES['ios1021-download'];
 assert.equal(n.routeProfile,undefined);assert.equal(n.fullHost,undefined);
 // The packager pin, the JS host matrix and the native header name the same UUID.
 const nat=fs.readFileSync(new URL('./HostCompatibility.h',import.meta.url),'utf8').match(/"1\.0\.21"\]&&\[build isEqual:@"1"\]\)return @"([0-9A-F-]{36})"/);
 assert.ok(nat);assert.equal(nat[1].replaceAll('-','').toLowerCase(),n.uuid);
 const h=inspectedHost(info,n.uuid);
 assert.equal(h.profile,'ios1021-download');assert.equal(h.downloadOnly,true);assert.equal(h.staleSignature,true);
 assert.equal(inspectedHost({...info,CFBundleVersion:'2'},n.uuid),null);assert.equal(inspectedHost(old1011.info,n.uuid),null);
});
// Whether a feature runs on a host is one line of FeatureList.h, asked by name. The image check serves the OTA feed, the flash
// authorization and the one reader that takes a pointer out of the app's image.
test('features ask by name, never for the host; the full 1.0.37 host takes the one flash gate',()=>{
 const src=f=>fs.readFileSync(new URL('./'+f,import.meta.url),'utf8');
 const here=new URL('.',import.meta.url),users=[];
 for(const f of fs.readdirSync(here,{recursive:true}))if(/\.(m|h|inc|mm)$/.test(f)&&!/^build\/|Tests?\.m$|^tests\/|^HostCompatibility\.h$/.test(f)){
  const t=src(f);if(/TIOHostFull(ImageMatches|ExpectedUUID|MarkerProfile)\(/.test(t))users.push(f);assert.doesNotMatch(t,/TIOHostFeature|VersionMatches/,f);
 }
 assert.deepEqual(users.sort(),['AlwaysOnAudioNative.m','ExperimentalOTAFeed.m','ExperimentalOTAFlash.m']);
 assert.match(src('AlwaysOnAudioNative.m'),/BOOL valid=TIOFeatureOn\(TIOFeature_alwaysOn\)&&TIOHostFullImageMatches\(/);assert.match(src('ProtocolContext.m'),/!TIOFeatureOn\(TIOFeature_captions\)\)return nil;/);
 // The marked 1.0.37 host takes the one flash gate: download-only is decided by the download-only profiles alone, and first.
 const flash=src('ExperimentalOTAFlash.m'),refusing=flash.slice(flash.indexOf('BOOL TIOOTADownloadOnlyHost(void){'),flash.indexOf('static BOOL DownloadOnlyBlock('));
 assert.match(refusing,/return TIOHostProfileIsDownloadOnly\(profile\)\|\|TIOHostProfileIsDownloadOnly\(marker\);/);assert.doesNotMatch(refusing,/_FULL/);
 const fullHost=flash.slice(flash.indexOf('BOOL TIOOTAFullHost(void){'),flash.indexOf('BOOL TIOOTARayNeoHost(void)'));
 assert.match(src('Addon.m'),/if\(\[TIOHostProfile\(\) isEqual:TIO_HOST_PROFILE_1037_FULL\]\)\[loadInfo appendString:@"this build: RayNeo AI 1\.0\.37 with the flash gate on; not download-only\\n"\];/); // the load file
 assert.match(fullHost,/^BOOL TIOOTAFullHost\(void\)\{\n    if\(TIOOTADownloadOnlyHost\(\)\)return NO;\n/);assert.match(fullHost,/@\[TIO_HOST_PROFILE_1021_FULL,TIO_HOST_PROFILE_1037_FULL\]/);
 assert.match(flash,/BOOL TIOOTAFlashProtected\(void\)\{[\s\S]{0,400}?if\(TIOOTADownloadOnlyHost\(\)\)return NO;/);
});
test('download-only options take no firmware, candidate flag, release or product',()=>{
 validateOptions(optionsDL);
 for(const extra of [{firmware:'/example/TMG22.zip'},{product:'iPhone17,1'},{'experimental-ota':'TMG22'},{bundle:'example.other'},{release:'c39'}])assert.throws(()=>validateOptions({...optionsDL,...extra}));
 assert.throws(()=>validateOptions({...optionsDL,host:'ios1021',release:'c39'}),/exact_host_and_firmware_resource_required/);
 assert.throws(()=>validateOptions({...options,host:'ios1021-download',release:undefined}),/download_only_host_takes_no_firmware_or_product/);
});
test('download-only host gate rejects other versions, TIO markers and unknown bytes',()=>{
 for(const bad of [old107.info,old1011.info,{...info,CFBundleVersion:'2'},{...info,TIOHostProfile:'ios1021-download'},{...info,CFBundleIdentifier:'example.other'}])
  assert.throws(()=>validateHost(bad,Buffer.alloc(32),Buffer.alloc(32),'ios1021-download'),/requires_original_ios1021_1/);
 assert.throws(()=>validateHost(info,Buffer.alloc(32),Buffer.alloc(32),'ios1021-download'),/thin arm64 Mach-O/); // not a pinned image
 assert.throws(()=>verifyStockApp(Buffer.alloc(64),'ios1021-download'),/download_only_app_changed/);
 // The full profile patches its route records, so it is never a stock-app profile; no default profile either.
 assert.throws(()=>verifyStockApp(Buffer.alloc(64),'ios1021'),/download_only_app_changed/);assert.throws(()=>verifyStockApp(Buffer.alloc(64)),/unknown_host_profile/);
});
test('packager source keeps the download-only path free of route patch, ZIP and flash marker',()=>{
 const s=fs.readFileSync(new URL('./package.mjs',import.meta.url),'utf8');
 const branch=s.slice(s.indexOf('if(!host.routePatch){'),s.indexOf('}else{',s.indexOf('if(!host.routePatch){')));
 assert.ok(branch.includes('verifyStockApp('));assert.ok(branch.includes("'TIOHostProfile'"));
 for(const forbidden of ['patchOTARoute','TIOExperimentalOTAQueryRouting','TIOExperimentalOTABuild','CANDIDATE_RESOURCE','UISupportedDevices','NSAllowsLocalNetworking'])assert.ok(!branch.includes(forbidden),forbidden);
 assert.match(s,/if\(host\.routePatch\)verifyRoute\(/);assert.match(s,/else verifySignedStockApp\(/);
 assert.match(s,/host\.stripStaleSignature\?\['--strip-stale-signature'\]:\[\]/);
 // No device-model list is ever written: no host takes a product.
 assert.doesNotMatch(s,/UISupportedDevices\.0/);
});
test('real 1.0.21 input: pins, unpatched routes and deterministic signature strip',t=>{
 const p=process.env.IOS1021_TEST_APP;if(!p)return t.skip('set IOS1021_TEST_APP');
 const r=fs.readFileSync(p+'/Runner'),a=fs.readFileSync(p+'/Frameworks/App.framework/App');
 const frameworks={'RayneoNet.framework/RayneoNet':fs.readFileSync(p+'/Frameworks/RayneoNet.framework/RayneoNet'),'Flutter.framework/Flutter':fs.readFileSync(p+'/Frameworks/Flutter.framework/Flutter')};
 const plist=JSON.parse(runFixtureCommand('plutil',['-convert','json','-o','-',p+'/Info.plist'],{encoding:'utf8'}));
 validateHost(plist,r,a,'ios1021-download',frameworks);assert.ok(inspectedHost(plist,inspectMachO(r).uuid).downloadOnly);
 assert.throws(()=>validateHost(plist,r,a,'ios1021-download'),/host_framework_identity_mismatch/);
 const badNet=Buffer.from(frameworks['RayneoNet.framework/RayneoNet']);badNet[4096]^=1;assert.throws(()=>validateHost(plist,r,a,'ios1021-download',{...frameworks,'RayneoNet.framework/RayneoNet':badNet}));
 const badApp=Buffer.from(a);badApp[4096]^=1;assert.throws(()=>validateHost(plist,r,badApp,'ios1021-download',frameworks));assert.throws(()=>verifyStockApp(badApp,'ios1021-download'));
 const badRunner=Buffer.from(r);badRunner[4096]^=1;assert.throws(()=>validateHost(plist,badRunner,a,'ios1021-download',frameworks));
 assert.ok(verifyStockApp(a,'ios1021-download'));assert.throws(()=>patch(a));
 for(const [route,offset] of HOST_PROFILES['ios1021-download'].routes){const moved=Buffer.from(a);moved[offset]^=1;assert.throws(()=>verifyStockApp(moved,'ios1021-download'));}
 // Strip: deterministic, idempotent, removes exactly LC_CODE_SIGNATURE and its blob.
 const h=inspectMachO(r),one=stripCodeSignature(r),two=stripCodeSignature(r);
 assert.equal(one.stripped,true);assert.ok(one.output.equals(two.output));assert.equal(stripCodeSignature(one.output).stripped,false);
 assert.equal(sha256(one.output),'3a5f9cd1f90ffe15557a7e9ec044c9350b5e9c3754b3a52002a11116757670b4');
 const u=inspectMachO(one.output);assert.equal(u.uuid,h.uuid);assert.equal(u.count,h.count-1);assert.equal(u.encrypted,false);assert.equal(one.output.length,77280000);
 const embedded=inspectMachO(addEmbeddedLoad(one.output));assert.equal(embedded.uuid,h.uuid);assert.equal(embedded.count,h.count);
 assert.deepEqual(embedded.dependencies.filter(x=>!inspectMachO(r).dependencies.includes(x)),['@executable_path/Frameworks/TurboIOPrivateAddon.dylib']);
 assert.equal(sha256(r),HOST_PROFILES['ios1021-download'].acceptedPairs[0][0]); // input untouched
 // After signing only the signature may differ: same stripped bytes, same route records.
 assert.ok(verifySignedStockApp(a,a,'ios1021-download'));assert.throws(()=>verifySignedStockApp(badApp,a,'ios1021-download'));
 // Simulated re-sign (no codesign): replace the signature blob with one of another size,
 // as codesign_allocate lays it out. A smaller blob keeps __LINKEDIT vmsize, a larger one grows it.
 const layout=b=>{let p=32,sig,link;for(let i=0;i<b.readUInt32LE(16);i++){const c=b.readUInt32LE(p);if(c===0x1d)sig=p;if(c===0x19&&b.toString('latin1',p+8,p+24).startsWith('__LINKEDIT'))link=p;p+=b.readUInt32LE(p+4);}return {sig,link};};
 const resign=(b,size,vmsize)=>{const {sig,link}=layout(b),dataoff=b.readUInt32LE(sig+8),out=Buffer.concat([b.subarray(0,dataoff),Buffer.alloc(size,0xfa)]);
  out.writeUInt32LE(size,sig+12);const filesize=BigInt(out.length)-out.readBigUInt64LE(link+40);out.writeBigUInt64LE(filesize,link+48);
  out.writeBigUInt64LE(vmsize??((filesize+0x3fffn)&~0x3fffn),link+32);return out;};
 const keepVm=b=>b.readBigUInt64LE(layout(b).link+32);
 // The stock 1.0.21 App's own blob is 1404576 bytes, so 1700000 is past its __LINKEDIT slack.
 const smaller=resign(a,400000,keepVm(a)),larger=resign(a,1700000);
 assert.notEqual(keepVm(larger),keepVm(a));
 assert.ok(verifySignedStockApp(smaller,a,'ios1021-download'));assert.ok(verifySignedStockApp(larger,a,'ios1021-download'));
 const flipped=Buffer.from(larger);flipped[4096]^=1;assert.throws(()=>verifySignedStockApp(flipped,a,'ios1021-download'),/changed_after_signing/);
 assert.throws(()=>verifySignedStockApp(resign(a,1700000,keepVm(a)),a,'ios1021-download'),/changed_after_signing/); // vmsize below filesize
});
test('real 1.0.21 input: unsigned preparation leaves App.framework byte-identical to stock',t=>{
 const p=process.env.IOS1021_TEST_APP,addon=path.join(packageTestDirectory,'build/mapkit/TurboIOPrivateAddon.dylib');
 if(!p)return t.skip('set IOS1021_TEST_APP');if(!fs.existsSync(addon))return t.skip('build the embedded addon first');
 const root=fs.mkdtempSync(path.join(packageTestDirectory,'build','h1021-prepare-'));
 try{
  // Minimal fixture copied from the real input: Info.plist, Runner, App.framework and the stale seal.
  const src=path.join(root,'src/Runner.app');fs.mkdirSync(path.join(src,'Frameworks/App.framework'),{recursive:true});fs.mkdirSync(path.join(src,'_CodeSignature'));
  for(const f of ['Info.plist','Runner','Frameworks/App.framework/App','Frameworks/App.framework/Info.plist','_CodeSignature/CodeResources'])fs.copyFileSync(path.join(p,f),path.join(src,f));
  const embed=path.join(packageTestDirectory,'macho-embed.mjs');
  assert.throws(()=>runFixtureCommand(process.execPath,[embed,src,path.join(root,'plain/Runner.app'),addon,'com.rayneo.venus.pub'],{stdio:'pipe'}),e=>/require --strip-stale-signature/.test(String(e.stderr)));
  assert.equal(fs.existsSync(path.join(root,'plain')),false);
  const out=path.join(root,'out/Runner.app');
  runFixtureCommand(process.execPath,[embed,src,out,addon,'com.rayneo.venus.pub','--strip-stale-signature'],{stdio:'pipe'});
  const app=fs.readFileSync(path.join(out,'Frameworks/App.framework/App'));
  assert.equal(sha256(app),'0a78cf75acdaf7b9d999cf27edd4ba7424640811e77cd309fc4c27fcb8c49273');assert.ok(verifyStockApp(app,'ios1021-download'));
  assert.equal(fs.existsSync(path.join(out,'_CodeSignature')),false);assert.ok(fs.existsSync(path.join(src,'_CodeSignature/CodeResources')));
  const runner=fs.readFileSync(path.join(out,'Runner')),report=JSON.parse(fs.readFileSync(path.join(out,'TurboIOPrivatePreparation.json'),'utf8'));
  assert.equal(stripCodeSignature(runner).stripped,false);assert.equal(inspectMachO(runner).uuid,uuid1021);
  assert.equal(report.hostImage,'1.0.21/1');assert.equal(report.hostProfile,undefined);assert.equal(report.staleSignatureRemoved,true);
  assert.equal(report.originalExecutableSHA256,'9a226b80d3e32b1ec496f45cd51d46bdf5251650225cec99824d9a897f1dd1f2');
  assert.equal(report.unsignedExecutableSHA256,'3a5f9cd1f90ffe15557a7e9ec044c9350b5e9c3754b3a52002a11116757670b4');
  assert.equal(report.preparedExecutableSHA256,sha256(runner));
  const plist=plistJSON(path.join(out,'Info.plist'));
  for(const k of ['TIOExperimentalOTAQueryRouting','TIOExperimentalOTABuild','UISupportedDevices','TIOHostProfile'])assert.equal(plist[k],undefined,k);
  assert.equal(fs.existsSync(path.join(out,leakGuard.CANDIDATE_RESOURCE)),false);
 }finally{fs.rmSync(root,{recursive:true,force:true});}
});
test('wrappers: --host is required and is 1021 or 1021-full; --host 1021 packages without firmware or product; the gate has no 1.0.11 stage',()=>{
 const wrapper=fs.readFileSync(new URL('../scripts/turbo-package.sh',import.meta.url),'utf8');
 assert.match(wrapper,/\nhost=''\n/);
 assert.match(wrapper,/\[\[ -n \$host \]\] \|\| \{ echo 'PACKAGE FAIL: --host is required[^\n]*exit 2; \}/);
 assert.match(wrapper,/1021\|1021-full\) host=\$2; shift 2 ;;/);
 assert.match(wrapper,/107\|1011\|1011-full\) printf 'PACKAGE FAIL: --host %s is no longer supported[^\n]*exit 2 ;;/);
 const branch=wrapper.slice(wrapper.indexOf('if [[ $host == 1021 ]]; then\npkg_host'),wrapper.indexOf('\nelse\n# The full 1.0.21 host'));
 assert.ok(branch.length>0);
 assert.match(branch,/pkg_host=ios1021-download; pkg_app=\$TURBO_APP1021/);
 assert.match(branch,/--host "\$pkg_host" --app "\$pkg_app"/);
 assert.doesNotMatch(branch,/--firmware|--product|TURBO_APP107|TURBO_APP1011/);
 assert.match(branch,/report\['hostProfile'\]=='ios1021-download'/);
 assert.match(wrapper,/\nunset TURBO_PROFILE TURBO_SIGN_ID TURBO_DEVICE TURBO_APP1021\n/);
 assert.match(wrapper,/\nrequired=\(TURBO_PROFILE TURBO_SIGN_ID TURBO_DEVICE TURBO_APP1021\)\n/);
 // The 1.0.7 and 1.0.11 inputs are never read.
 assert.doesNotMatch(wrapper,/TURBO_APP107|TURBO_PATCHED_APP|TURBO_APP1011|TURBO_PRODUCT|TURBO_FIRMWARE/);
 const gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8');
 assert.doesNotMatch(gate,/host1011|TURBO_APP107|TURBO_PATCHED_APP|TURBO_APP1011|TURBO_PRODUCT|TURBO_FIRMWARE|IOS107_TEST|IOS1011_TEST|--app107|--patched-app|--app1011/);
 // One test stage: test.py once, for the newest release. The stages run in lanes: host1037 after package-test in one lane (it rebuilds
 // build/mapkit, which package-test reads), and test once.
 assert.match(gate,/\n    lane package package-test:package_test_stage host1037:host1037_stage\n/);
 // A stage that is left out is always named as skipped.
 assert.equal([...gate.matchAll(/for name in [^;]*\bhost1037\b[^;]*;/g)].length,4);
 assert.equal(gate.match(/test:test_stage/g).length,1);assert.match(gate,/\n    lane test test:test_stage\n/);assert.doesNotMatch(gate,/release_stage|host1021|--host 1021|--host 1011-full/);
 {const body=gate.slice(gate.indexOf('package_test_stage() {'),gate.indexOf('\n}\n',gate.indexOf('package_test_stage() {')));assert.match(body,/^[^\n]*\n  require_app1021\n/);}
 assert.match(gate,/IOS1021_TEST_APP="\$TURBO_APP1021" IOS1037_TEST_APP="\$TURBO_APP1037" node --test package\.test\.mjs/);
});
test('gate: a release for 1037-full needs the real 1.0.37 app; other releases do not; every test.py call gets it',()=>{
 const gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8');
 const from=gate.indexOf('releases_for_host() {'),to=gate.indexOf('# The stock 1.0.21/1 app, for the stages');assert.ok(from>0&&to>from);
 assert.ok(from>gate.indexOf('TURBO_APP1037=${TURBO_APP1037:-$inherited_app1037}')); // after package.env is read
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'gate-1037-')),app=path.join(dir,'Runner.app');fs.mkdirSync(app);
 const own=fs.readFileSync(new URL('./releases.json',import.meta.url),'utf8'),made=(...hosts)=>JSON.stringify({schema:1,releases:Object.fromEntries(hosts.map((h,i)=>['c'+(38+i),{hosts:h}]))});
 const run=(releases,env,firmwareOnly='0')=>{
  if(releases===null)fs.rmSync(path.join(dir,'releases.json'),{force:true});else fs.writeFileSync(path.join(dir,'releases.json'),releases);
  return spawnSync('bash',['-c','set -euo pipefail\nED=$1 firmware_only=$2 TURBO_APP1037=$3\n'+gate.slice(from,to)+'\necho "args:${app1037_args[*]+${app1037_args[*]}}"','gate',dir,firmwareOnly,env],{encoding:'utf8'});};
 try{
  let r=run(made(['1037-full']),'');assert.equal(r.status,1);assert.match(r.stderr,/release c38 is made for 1037-full: .*TURBO_APP1037/);assert.equal(r.stdout,'');
  r=run(made(['1021-full'],['1021-full','1037-full']),'');assert.equal(r.status,1);assert.match(r.stderr,/release c39 is made/); // also as the second release
  r=run(made(['1037-full']),path.join(dir,'missing.app'));assert.equal(r.status,1);assert.match(r.stderr,/not a directory/);
  r=run(made(['1037-full']),app);assert.equal(r.status,0,r.stderr);assert.equal(r.stdout,'args:--app1037 '+app+'\n');
  r=run(own,'');assert.equal(r.status,1);assert.match(r.stderr,/release c40 c41 is made for 1037-full: /);r=run(own,app);assert.equal(r.status,0,r.stderr); // this tree's own list
  for(const releases of [made(['1021-full']),made(['1037'],['x1037-full'])]){r=run(releases,'');assert.equal(r.status,0,r.stderr);assert.equal(r.stdout,'args:\n');} // as before
  assert.equal(run(null,'').status,1);assert.equal(run('not json','').status,1); // an unreadable list is no pass
  assert.equal(run(made(['1037-full']),'','1').status,0); // the firmware-only gate reads no app
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
 const calls=gate.split('\n').filter(l=>/^\s*python3 test\.py /.test(l)&&!l.includes('--firmware-only'));assert.equal(calls.length,1);
 for(const call of calls)assert.ok(call.includes('${app1037_args[@]+"${app1037_args[@]}"}'),call);
});
// The 1.0.37 package path in the gate, run with a stand-in for turbo-package.sh.
test('gate: the newest release is built for 1037-full with the wire log; a failing build fails the stage',()=>{
 const gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8'),part=(a,b)=>{const i=gate.indexOf(a),n=gate.indexOf(b,i);assert.ok(i>=0&&n>i,a);return gate.slice(i,n);};
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'gate-host1037-'));fs.mkdirSync(path.join(dir,'scripts'));
 fs.writeFileSync(path.join(dir,'scripts/turbo-package.sh'),'echo "$TURBO_APP1037 $*"; [[ $* != *c100* ]]\n');
 const run=(...releases)=>{fs.writeFileSync(path.join(dir,'releases.json'),JSON.stringify({releases:Object.fromEntries(releases.map(n=>[n,{}]))}));
  return spawnSync('bash',['-c','set -euo pipefail\nREPO=$1 ED=$1 TURBO_APP1037=/app37\n'+part('newest_release() {','# The first release in')+part('host1037_stage() {','source_audit_stage() {')+'\nhost1037_stage','gate',dir],{encoding:'utf8'});};
 const line=n=>`/app37 --host 1037-full --wire-log --release ${n} --build-only gate-1037-full-${n}\n`;
 try{
  let r=run('c39','c41','c40');assert.equal(r.status,0,r.stderr);assert.equal(r.stdout,line('c41'));
  r=run('c100','c99');assert.notEqual(r.status,0);assert.equal(r.stdout,line('c100')); // the highest number, not the last word in the alphabet
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
// The full host's export panel model is pure and tested (DownloadOnlySafetyTests); pin the UI's call so
// the guard row's green still needs the installed hook and a stock call seen in this launch.
test('full host: the export panel passes the hook state and stock traffic to the guard row model',()=>{
 const ui=fs.readFileSync(new URL('./FirmwareExportUI.m',import.meta.url),'utf8');
 const model=ui.slice(ui.indexOf('static NSDictionary *SafetyModel(void){'),ui.indexOf('NSString *TIOFirmwareExportHubStatus(void){'));
 const full=model.slice(model.indexOf('if([TIOHostProfile() isEqual:TIO_HOST_PROFILE_1021_FULL]||[TIOHostProfile() isEqual:TIO_HOST_PROFILE_1037_FULL]){'),model.indexOf('\n    }\n'));
 assert.ok(model.indexOf('if([TIOHostProfile() isEqual:TIO_HOST_PROFILE_1021_FULL]||[TIOHostProfile() isEqual:TIO_HOST_PROFILE_1037_FULL]){')>0);
 assert.equal([...model.matchAll(/TIOFirmwareExportSafetyModelFull\(/g)].length,1);
 assert.match(full,/return TIOFirmwareExportSafetyModelFull\(TIOGlassesChannelHookInstalled\(\)&&\[TIOOTAGuardStatus\(\)\[@"transportHookReady"\] boolValue\]&&TIOOTAFullHost\(\),\s*TIOGlassesChannelStockTrafficSeen\(\),\[TIOOTAFlashStatus\(\)\[@"authorized"\] boolValue\],NSUserDefaults\.standardUserDefaults\.dictionaryRepresentation\);/);
 assert.match(fs.readFileSync(new URL('./DownloadOnlySafety.h',import.meta.url),'utf8'),/TIOFirmwareExportSafetyModelFull\(BOOL gateReady, BOOL stockTrafficSeen, BOOL authorized, NSDictionary \*_Nullable preferences\);/);
});
// The full host's flash gate lives in the same rayneonet hook. Load must install it
// on the full host, not only when the voice/AlwaysOn signatures match, and the
// install must be idempotent (the valid path may already have installed it).
test('full host: Load installs the gate hook on the full host',()=>{
 const src=f=>fs.readFileSync(new URL('./'+f,import.meta.url),'utf8');
 const addon=src('Addon.m'),load=addon.slice(addon.indexOf('static void Load(void)'));
 const valid=load.indexOf('if(valid){TIOInstallGlassesChannelHook();if(TIOFeatureOn(TIOFeature_todoList))TIOInstallTodoRuntime();}');
 const full=load.indexOf('\n            if(TIOOTAFullHost())TIOInstallGlassesChannelHook();\n');
 assert.ok(valid>0&&full>valid,'full-host hook install missing or before the feature hooks');
 // Unconditional on the feature checks: the line is not part of an if/else chain on valid.
 const between=load.slice(valid,full);assert.doesNotMatch(between.split('\n').slice(-1)[0],/else/);
 assert.ok(full<load.indexOf('TCCameraReportLoaded();'),'the hook must be installed before setup reports loaded');
 assert.match(load,/if\(TIOOTAFullHost\(\)\)\[loadInfo appendFormat:@"fullHost=1\\n%@\\n",TIOOTAFullHostGuardMarker\];/);
 assert.match(load,/if\(TIOOTAFullHost\(\)&&!TIOGlassesChannelHookInstalled\(\)\)\[loadInfo appendFormat:@"FLASH GATE NOT ACTIVE:/);
 const hook=src('GlassesChannelHook.m');
 assert.match(hook,/BOOL TIOInstallGlassesChannelHook\(void\)\{if\(Installed\)return YES;/);
 assert.match(hook,/Installed=YES;InstallFailure=nil;TIOOTARecordTransportHookReady\(\);/);
});
// What starts by itself at launch asks for its feature's name. No host test links Addon.m, so the shape is pinned here: each
// starter, the private start values and the two self-tests stand once in the file, behind their name. The feed, the hook, the wire
// log and the entry button do not ask: every host needs them.
test('no starter, hook or private start value runs without its name',()=>{
 const src=f=>fs.readFileSync(new URL('./'+f,import.meta.url),'utf8');
 const addon=src('Addon.m'),load=addon.slice(addon.indexOf('static void Load(void)'));
 const guarded={'TIOLanguageFlagStart()':'glassesLanguage','TIOMediaStart()':'music','TIOGlassesLockStart()':'stayUnlocked','TIOChargeLimitStart()':'chargeLimit','TIOBatteryLevelsStart()':'battery',
  '[Hermes() restore]':'voice','TIOClenchLabInstallRecovery()':'clench','TCCameraReportLoaded()':'camera'};
 for(const [call,name] of Object.entries(guarded)){
  assert.equal(addon.replace(/static void \w+\(void\)\s*\{/g,'').split(call).length,2,'once: '+call);
  assert.ok(load.includes(`\n            if(TIOFeatureOn(TIOFeature_${name}))${call};`),call);
 }
 // The Hermes page reads its connection file too, so this call stands twice; a launch reads it after the stored tasks are back.
 assert.ok(load.includes('if(TIOFeatureOn(TIOFeature_voice))[Hermes() restore];\n            // After them: a file with another address ends them.\n            if(TIOFeatureOn(TIOFeature_voice))HermesImport();'));
 // The questions that wait for Hermes go out again when the app comes to the front, behind the same name.
 assert.ok(load.includes('addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){AddEntry();if(TIOFeatureOn(TIOFeature_voice))[Hermes() tryWaiting];}];'));
 assert.equal(addon.split('[Hermes() tryWaiting]').length,2);
 // They stand in one file, outside Documents and readable only after the first unlock, and in no log.
 assert.ok(addon.includes('NSURL *library=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;\n        client.waitingFile=[library URLByAppendingPathComponent:@"TurboIOPrivateAddon/hermes-waiting.json"];'));
 assert.equal(addon.split('waitingFile').length,2);
 const client=src('HermesClient.m');
 assert.ok(client.includes('[data writeToURL:_waitingFile options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil]'));
 assert.equal(client.split('writeToURL:').length,2);
 for(const f of ['HermesTurn.c','HermesWire.m','HermesClient.m','HermesUI.m'])assert.doesNotMatch(src(f),/NSLog|os_log|printf|TIOWireLogNativeNote/,f);
 // C41: the teleprompter list hold (C34) is gone: nothing of it starts, and nothing holds a call back.
 assert.doesNotMatch(addon,/TIOListHold|ListHold\.h/);
 assert.equal(addon.split('TIOCaptionRunFixedProbeIfRequested()').length,2);assert.match(load,/\n            if\(TIOFeatureOn\(TIOFeature_captions\)\)dispatch_after\([^\n]*TIOCaptionRunFixedProbeIfRequested\(\);\}\);\n/);
 // The voice hooks stand behind `valid`, which starts with their name; what hangs on them asks for its own name too.
 assert.match(load,/BOOL valid=TIOFeatureOn\(TIOFeature_voice\)&&/);
 for(const s of ['if(valid&&VoiceExitReady&&TIOFeatureOn(TIOFeature_assistantAudio))TIOAssistantAudioInstall();','if(valid&&VoiceExitReady&&TIOFeatureOn(TIOFeature_noNetwork))TIONoNetworkInstall(',
  'if(valid){TIOInstallGlassesChannelHook();if(TIOFeatureOn(TIOFeature_todoList))TIOInstallTodoRuntime();}','VoiceExitReady=valid&&','if(TIOFeatureOn(TIOFeature_alwaysOn))OriginalAlwaysOn='])assert.equal(load.split(s).length,2,s);
 // The tray bridge starts only where the tray is on (1.0.21). On 1.0.37 the floating button lives in its own window (C40's
 // c40(9) and c40(10), OwnWindow.h), which hides it only over a host alert; the bridge never runs there.
 assert.equal(addon.split('TIOStartHomeTabBridge(').length,2);assert.match(addon,/\n    if\(TIOFeatureOn\(TIOFeature_tray\)\)TIOStartHomeTabBridge\(Entry,/);
 // What the assistant may use beside the model: the to-do tool is never offered while its name is off.
 assert.equal(addon.split('createTodo=').length,2);assert.match(addon,/\n        if\(TIOFeatureOn\(TIOFeature_todoCreate\)\)_request\.createTodo=\^/);
 assert.match(addon,/NSString \*searchKey=TIOFeatureOn\(TIOFeature_webSearch\)&&/);assert.match(addon,/if\(TIOFeatureOn\(TIOFeature_knowledge\)&&TIOKnowledgeEnabled\(\)\)\{TIOKnowledgeClient/);
 // Any other start call that Load gains has to be decided here.
 const starts=[...load.matchAll(/\b(TIO\w*?(?:Start|Install)\w*)\(/g)].map(m=>m[1]).filter(n=>!/Installed|InstallState/.test(n));
 assert.deepEqual([...new Set(starts)].sort(),['TIOAssistantAudioInstall','TIOBatteryLevelsStart','TIOChargeLimitStart','TIOClenchLabInstallRecovery','TIOGlassesLockStart','TIOInstallGlassesChannelHook','TIOInstallTodoRuntime','TIOLanguageFlagStart','TIOMediaStart','TIONoNetworkInstall','TIORemindersStart','TIOStartExperimentalOTAFeedIfMarked']);
 assert.match(load,/\n            TIOStartExperimentalOTAFeedIfMarked\(\);\n/);assert.match(load,/\n            PollEntry\(50\);\n/);
 assert.match(load,/appendFormat:@"features=%@; cuckooCalls=%@; unknownCalls=%@\\n",TIOFeatureNamesOn\(\),traffic\[@"cuckooCalls"\],traffic\[@"unknownCalls"\]\]/);
});
// No host test links AssistantAudio.m (AVAudioSession); its rules are in AssistantAudioTests.m. The order of the release, the
// two ways out of a speech that finds no audio route and the host of all volume-key parts are pinned here: 1.0.37 alone.
test('a released assistant session goes back to SoloAmbient, and a running volume-key driver keeps its session, on 1.0.37 alone',()=>{
 const audio=fs.readFileSync(new URL('./AssistantAudio.m',import.meta.url),'utf8');
 assert.match(audio,/\nstatic BOOL KeysGiveUp\(void\) \{return \[TIOHostProfile\(\) isEqual:TIO_HOST_PROFILE_1037_FULL\];\}\n/);
 const at=audio.indexOf('\nstatic void Fire(void) {'),fire=audio.slice(at,audio.indexOf('\n}\n',at));assert.ok(at>0);
 const release=fire.indexOf('[session setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation'),rest=fire.indexOf('BOOL rest=KeysGiveUp()&&TIOAARests(fire,Uptime()-atomic_load(&LastPlayerEvent),Snapshot(session))&&\n        [session setCategory:AVAudioSessionCategorySoloAmbient mode:AVAudioSessionModeDefault options:0 error:nil];');
 assert.ok(release>0&&rest>release);assert.equal(audio.split('AVAudioSessionCategorySoloAmbient').length,2);
 assert.equal(audio.split('atomic_load(&CallActive),VolumeKeysOn(),').length,3); // the stock player and our own speech
 assert.ok(audio.includes('Class keys=KeysGiveUp()?NSClassFromString(@"Runner.VolumeKeyInterceptor"):Nil;'));assert.ok(audio.includes('\n    if(listen)OriginalKeyListen='));
 const from=audio.indexOf('\nTIOAssistantSpeech TIOAssistantAudioSpeechBegin('),speech=audio.slice(from,audio.indexOf('\n}\n',from));assert.ok(from>0);
 const found=speech.indexOf('NSString *category=session.category,*mode=session.mode;AVAudioSessionCategoryOptions options=session.categoryOptions;'),set=speech.indexOf('if(took&&!SetOurs(session,&categoryError))');
 assert.ok(found>0&&set>found);assert.ok(speech.includes('NSUInteger generation=took?++PutBackGeneration:0;\n        if(took&&KeysGiveUp())dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{\n            if(generation==PutBackGeneration&&TIOAAPutsBack(took,Turn.owned,Uptime()-atomic_load(&LastPlayerEvent),Snapshot(session)))\n                [session setCategory:category mode:mode options:options error:nil];\n        });'));
 assert.equal(speech.split('return noAudio();').length,3);assert.equal(speech.split('return TIOAssistantSpeechNoAudio;').length,2); // both ways out
});
// C40: a host with one flat list (download-only, 1.0.37) has no way to a page that is not in it. ResearchCatalogTests.m pins the list;
// here: the panel asks for it, and opening by key checks it before any screen is made.
test('flat list hosts: no tiles, no gear, and only a row of the list opens',()=>{
 const addon=fs.readFileSync(new URL('./Addon.m',import.meta.url),'utf8');
 assert.match(addon,/\nstatic BOOL FlatHub\(void\)\{return TIOHubIsFlat\(TIOHostProfile\(\)\);\}\n/);
 assert.match(addon,/\n- \(BOOL\)home \{return !self\.page\.length&&!FlatHub\(\);\}\n/);assert.match(addon,/\n    if \(!TIOProtocolDevice\(\)\.length\|\|FlatHub\(\)\) return info;\n/);
 const open=addon.slice(addon.indexOf('\n- (void)openKey:(NSString *)key {'),addon.indexOf('\n- (void)chooseAnswerMode {'));
 const check=open.indexOf('\n    if (!TIOHubPageOfKey(key,TIOHostProfile())) return;\n');assert.ok(check>0);
 const ask=open.indexOf('\n    if (TIOHubKeyUsesGlasses(key)) {[self askBefore:^{[weak showKey:key];}];return;}\n    [self showKey:key];\n}\n');assert.ok(ask>check);
 const cards=open.indexOf('\n    if (CardsRefused(key)) return;   // E3: glasses on 1.0.7.22 take no card (GlassesVersion.h)\n');assert.ok(cards>check&&ask>cards);   // C41: the card pages stay shut on 1.0.7.22
 assert.equal(addon.split('showKey:key]').length,3);   // no way to a page around the two checks
 for(const first of ['TIOFirmwareExportController()','TIOExperimentalOTAController()','TDDiagnosticsController()','TIOWireLogController()','performKey:key'])assert.ok(open.indexOf(first)>ask,first);
 const apple=open.indexOf('TIOAppleAIController()');assert.ok(apple<0||apple>check);
});
// C41: glasses that are connected but not asked yet. No host test links these pages; NavigationReconnectTests.m runs the trip's side.
test('the hub and the Navigation page put the same question to glasses that are not asked yet',()=>{
 const src=f=>fs.readFileSync(new URL('./'+f,import.meta.url),'utf8'),addon=src('Addon.m');
 assert.match(addon,/\nBOOL TIOGlassesUnasked\(void\) \{return !TIOGlassesOpen\(\)&&TIOProtocolConnectedDevice\(\)\.length>0;\}\n/);
 assert.match(addon,/\n- \(void\)askBefore:\(dispatch_block_t\)open \{\n    if \(!TIOGlassesUnasked\(\)\) \{open\(\);return;\}\n/);
 assert.match(addon,/\nvoid TIOAskGlasses\(UIViewController \*page\) \{\n    if \(!TIOGlassesUnasked\(\)\) return;\n[^}]*TIOText\(@"hub\.ask\.title"\),TIOText\(@"hub\.ask\.message"\),TIOText\(@"hub\.ask\.ask"\),NO,\^\{\[panel askGlasses:\^\{\} from:page\];\}\);\n\}\n/);
 assert.ok(src('NavigationService.m').includes('s.glassesUnasked=^BOOL{return TIOGlassesUnasked();};'));
 assert.ok(src('MapKitNavigationUI.m').includes('if([pending[0] isEqual:TIOText(@"hub.ask.title")])TIOAskGlasses(self);else [self alert:'));
});
// The list of the glasses' map requests hangs on these lines, which only the iOS build has. Without one of them it stays empty or loses a reason, and says
// that a missing request never reached Cuckoo OS. NavigationNearbyTests.m and FeaturesOffHookTests.m run what they connect.
test('the app connects the list of the glasses\' map requests',()=>{
 const src=f=>fs.readFileSync(new URL('./'+f,import.meta.url),'utf8'),service=src('NavigationService.m');
 assert.ok(service.includes('\n    s.requests=TIOMapRequests.shared;\n'));
 assert.ok(service.includes('\n    s.glassesRefusal=^NSString *{return TDPPhoneNavigationRefusal();};\n'));
 assert.match(service,/\n    \[NSNotificationCenter\.defaultCenter addObserverForName:TIONavigationAskDroppedName [^\n]*\{\[TIOMapRequests\.shared noteIn:AppState\(\) why:n\.object\];\}\];/);
 assert.ok(src('DisplayPhoneUI.m').includes('\n if(NavFeed.active||Session.busy)return @"display-busy";\n'));   // no host test has a display session
});
// The download-only guard depends on Load() installing the rayneonet hook on the
// download-only host; no host test links Addon.m, so pin the source shape here.
test('download-only host: Load installs only the guard hook and sends nothing on its own',()=>{
 const src=f=>fs.readFileSync(new URL('./'+f,import.meta.url),'utf8');
 const addon=src('Addon.m'),load=addon.slice(addon.indexOf('static void Load(void)'));
 assert.match(load,/BOOL downloadOnly=TIOHostProfileIsDownloadOnly\(TIOHostProfile\(\)\);/);
 // The profile uses the refusal's own host test (image OR packager marker) before the image-only
 // lookup, so Load installs the hook and the hub hides the full catalog whenever the refusal applies.
 const profile=addon.match(/NSString \*TIOHostProfile\(void\) \{([\s\S]*?)\n\}/);assert.ok(profile);
 assert.ok(profile[1].indexOf('if(TIOOTADownloadOnlyHost())return TIOHostDownloadOnlyProfile(NSBundle.mainBundle.infoDictionary);')>0);
 assert.ok(profile[1].indexOf('if(TIOOTADownloadOnlyHost())')<profile[1].indexOf('TIOHostProfileFor(MainImage()'));
 assert.match(load,/HOST PROFILE MISMATCH: image=%@; marker=%@; treated as download-only/);
 assert.match(load,/if\(valid\)\{TIOInstallGlassesChannelHook\(\);if\(TIOFeatureOn\(TIOFeature_todoList\)\)TIOInstallTodoRuntime\(\);\}\n(?:\s*\/\/[^\n]*\n)*\s*else if\(downloadOnly\)TIOInstallGlassesChannelHook\(\);/);
 assert.equal([...addon.matchAll(/TIOInstallGlassesChannelHook\(\)/g)].length,3);
 // No addon-originated glasses frames on the download-only host.
 assert.equal([...addon.matchAll(/TIOLanguageFlagStart\(\)/g)].length,1);assert.match(load,/if\(TIOFeatureOn\(TIOFeature_glassesLanguage\)\)TIOLanguageFlagStart\(\);/);
 assert.equal([...addon.matchAll(/TIOClenchLabInstallRecovery\(\)/g)].length,1);assert.match(load,/if\(TIOFeatureOn\(TIOFeature_clench\)\)TIOClenchLabInstallRecovery\(\);/);
 // The guard row is green only when every part of the safety net is present. The
 // refusal is flag-independent (G1), so the predicate no longer asks for TIOOTAFlashBuild().
 const guard=addon.match(/BOOL TIOHostDownloadOnlyGuardActive\(void\) \{([\s\S]*?)\n\}/);assert.ok(guard);
 for(const part of ['TIODownloadOnlyGuardActiveFor(TIOHostProfile(),TIOGlassesChannelHookInstalled(),[TIOOTAGuardStatus()[@"transportHookReady"] boolValue])','TIOOTADownloadOnlyHost()'])assert.ok(guard[1].includes(part),part);
 assert.doesNotMatch(guard[1],/\|\||TIOOTAFlashBuild/);
 // G2: a failed hook install on the download-only host is written to the load info.
 assert.match(load,/if\(downloadOnly&&!TIOGlassesChannelHookInstalled\(\)\)\[loadInfo appendFormat:@"DOWNLOAD-ONLY GUARD NOT ACTIVE: [^"]*",TIOGlassesChannelHookFailure\(\)\];/);
 assert.match(load,/TIOOTADownloadOnlyGuardMarker\]/);
 assert.match(load,/downloadOnlyGuard=%d; stockTraffic=%d\\n%@\\n",[^;]*TIOGlassesChannelStockTrafficSeen\(\),TIOOTADownloadOnlyGuardMarker\]/);
 // The hook applies the OTA guard before any observer or the stock handler runs. The guard stage is the
 // shared TIOMethodHookGuardStage (MethodHookStages.h), which the host guard sweeps also run.
 const hook=src('GlassesChannelHook.m'),body=hook.slice(hook.indexOf('static void MethodHook('),hook.indexOf('static void Send('));
 const stages=src('MethodHookStages.h'),stage=stages.slice(stages.indexOf('static inline BOOL TIOMethodHookGuardStage('));
 const block=stage.indexOf('@try{otaBlocked=TIOOTAFlashBlockCallSnapshot(call,&teleprompter);}@catch(__unused id e){otaBlocked=YES;teleprompter=nil;}');assert.ok(block>0);
 // D5: the guard starts from blocked, and a teleprompter pass forwards the checked snapshot (or blocks when none can be built).
 assert.ok(stage.includes('NSDictionary *teleprompter=nil;BOOL otaBlocked=YES;'));
 assert.ok(stage.includes('if(!otaBlocked&&teleprompter){id checked=TIOStockTeleprompterForwardCall(teleprompter);if(checked)call=checked;else otaBlocked=YES;}'));
 assert.ok(stage.indexOf('TIOStockTeleprompterForwardCall(')<stage.indexOf('if(otaBlocked)'));
 assert.match(stage,/if\(otaBlocked\)\{if\(result\)\(\(void\(\^\)\(id\)\)result\)\(@\{@"success":@NO,@"message":TIOMethodHookBlockedMessage\}\);return YES;\}\n    allowed\(call,result\);/);
 // Observers and the prior method run only inside `allowed`, i.e. after the guard let the call through.
 const allowed=body.indexOf('^(id forwarded,id reply){');assert.ok(allowed>0);
 for(const s of ['TIOGlassesLogBlockCall(forwarded)','TIOProtocolObserveCall(','TIOTodoObserveSnapshotMessage(','PriorMethod(self,cmd,forwarded,reply);'])assert.ok(body.indexOf(s)>allowed,s);
 assert.equal([...body.matchAll(/PriorMethod\(/g)].length,1);
 // G2 runtime evidence: MethodHook records a stock rayneonet call before the guard stage can
 // refuse it and return, and after the off-main sendFile redispatch (so one call counts once).
 const evidence=body.indexOf('RecordStockEvidence(call,result);');assert.ok(evidence>0);
 assert.equal(body.split('RecordStockEvidence(call,result);').length,2);
 assert.ok(evidence<body.indexOf('TIOMethodHookGuardStage(wireChannel,call,result,'));
 assert.ok(evidence>body.indexOf('if(TIOMethodHookHopToMain(call,^{MethodHook(self,cmd,call,result);}))return;'));
 assert.match(stages,/if\(\[TIOMethodHookRead\(call,@"method"\) isEqual:@"rayneonet_sendFile"\]&&!NSThread\.isMainThread\)\{\n        dispatch_async\(dispatch_get_main_queue\(\),again\);return YES;/);
 assert.ok(stage.indexOf('TIOOTAFlashBlockCallSnapshot(')===stage.lastIndexOf('TIOOTAFlashBlockCallSnapshot('));
 assert.ok(!body.includes('TIOOTAFlashBlockCall'));
 // Only stock calls count: the origin is the image of the result block's invoke function, read by the tested
 // TIOChannelCallOrigin, the one test for it; the addon's own calls and the ones it cannot place count separately.
 const record=hook.slice(hook.indexOf('static void RecordStockEvidence('),hook.indexOf('static void MethodHook('));
 assert.match(record,/\[method hasPrefix:@"rayneonet_"\]/);
 assert.equal(hook.split('TIOChannelCallOrigin(result)').length,2);assert.match(record,/\*origin=TIOChannelCallOrigin\(result\);/);
 const other=record.slice(record.indexOf('if(![origin isEqual:TIOCallOriginRayNeo]){'),record.indexOf('    if(![method isKindOfClass:NSString.class]||'));
 assert.match(other,/BOOL ours=\[origin isEqual:TIOCallOriginCuckoo\];/);assert.match(other,/atomic_fetch_add_explicit\(ours\?&CuckooCalls:&UnknownCalls,1,memory_order_relaxed\)/);assert.match(other,/return;\n    \}\n$/);
 // It is a record and never refuses a call: only the hook's evidence and the wire log ask it.
 const root=new URL('.',import.meta.url),askers=fs.readdirSync(root,{recursive:true}).filter(f=>/\.(m|h|inc|mm)$/.test(f)&&!/^build\/|Tests?\.m$|^tests\/|^DownloadOnlySafety\.[mh]$/.test(f)&&/TIOChannelCallOrigin(In)?\(/.test(src(f))).sort();
 assert.deepEqual(askers,['GlassesChannelHook.m','WireLog.m']);
 assert.match(hook,/Installed=YES;InstallFailure=nil;TIOOTARecordTransportHookReady\(\);/);
 // G2: the install resolves both targets through the tested check and swaps nothing on failure.
 const install=hook.slice(hook.indexOf('BOOL TIOInstallGlassesChannelHook(void)'));
 const check=install.indexOf('NSString *failure=TIOChannelHookTargetFailure(bridge,engine);if(failure){InstallFailure=failure;return NO;}');
 assert.ok(check>0&&check<install.indexOf('method_setImplementation('));
 assert.doesNotMatch(hook,/static BOOL Sign\(/);
});
// Every place that can hand a call to RayNeo's connection, who gives it the connection, and under which feature's name
// (FeatureList.h). A new sender fails here until someone has decided its name: it gets no connection while that name is off on
// the host. Read from the sources, so it cannot see a call whose method name is put together at run time.
function senderSources(){
 const root=new URL('./',import.meta.url),files=[];
 const walk=dir=>{for(const e of fs.readdirSync(new URL(dir,root),{withFileTypes:true})){
  if(e.isDirectory()){if(!['build','tests','preview','node_modules'].includes(e.name))walk(dir+e.name+'/');}
  else if(/\.(m|h|c|inc|swift)$/.test(e.name)&&!/Tests?\.(m|c|swift)$/.test(e.name))files.push(dir+e.name);
 }};
 walk('');assert.ok(files.length>300,String(files.length));
 const text=new Map(files.map(f=>[f,fs.readFileSync(new URL(f,root),'utf8')]));
 return text;
}
function checkSenders(text){
 const root=new URL('./',import.meta.url);
 const lines=re=>{const n={};for(const [f,t] of text)for(const l of t.split('\n'))if(re.test(l.replace(/^\s*\/\/.*/,'')))n[f]=(n[f]??0)+1;return n;};
 const own='TIOProtocolPlugin',status='TIOProtocolStatusPlugin';
 const senders={'ProtocolContext.m':own,'AppBridge.m':own,'DashboardPhone.m':own,'DisplayPhoneUI.m':own,'EditorTransport.m':own,'FocusBridge.m':own,'ImageUploadNative.m':own,
  'MenuLayoutUI.m':own,'MusicBridge.m':own,'NativeNavigationUI.m':own,'SubtitleHUD.m':own,'camera-v1/CameraUI.m':own,
  'A2UIProbe.m':own,'GlassesLogProbe.m':own,'SyslogPullUI.m':own,'TDPhoneBridge.m':status};
 // Not compiled (build.sh takes SubtitleHUD.m), an older copy.
 const build=text.get('SubtitleHUD.m')&&fs.readFileSync(new URL('build.sh',root),'utf8');assert.doesNotMatch(build,/local-translation\/SubtitleHUD\.m/);
 const old='local-translation/SubtitleHUD.m',count=f=>f==='MenuLayoutUI.m'?2:1,want=Object.fromEntries([...Object.keys(senders),old].map(f=>[f,count(f)]));
 // A. The lines that deliver a call. B. The files that name the plugin's method. C. The files that build a call.
 assert.deepEqual(lines(/objc_msgSend\).*\b[pP]lugin,\s*handle/),want);
 assert.equal(Object.entries(want).filter(([f])=>f!==old).reduce((n,[,c])=>n+c,0),17);
 const hook=['GlassesChannelHook.m','DownloadOnlySafety.m'],names=re=>Object.keys(lines(re)).sort();
 assert.deepEqual(names(/handleMethodCall:result:/),[...Object.keys(want),...hook].sort());
 assert.deepEqual(names(/methodCallWithMethodName/),[...Object.keys(want),'ExperimentalOTAFlash.m'].sort());   // the gate's checked copy of a stock call
 // D. The callers of the shared function. E, F. No Swift file and no Bluetooth call of our own.
 const callers=lines(/TIOProtocolSendBusiness\(/);delete callers['ProtocolContext.m'];delete callers['ProtocolContext.h'];
 assert.deepEqual(callers,{'BatteryInfoUI.m':1,'ClenchLabUI.m':1,'FlashDumpUI.m':1,'GlassesLockUI.m':1,'GlassesShellSend.m':1,'LanguageFlagRuntime.m':1,'MediaRuntime.m':3,'RemindersRuntime.m':1});
 for(const [f,t] of text)if(f.endsWith('.swift'))assert.doesNotMatch(t,/Flutter|rayneonet/,f);
 assert.deepEqual(lines(/\b(CBCentralManager|CBPeripheral|EAAccessory|EASession)\b|writeValue:/),{});
 // Where each one gets the connection.
 for(const [f,from] of Object.entries(senders)){
  const t=text.get(f);
  assert.equal(/\bTIOProtocolPlugin\(/.test(t),from===own,f);assert.equal(/\bTIOProtocolStatusPlugin\(/.test(t),from===status||f==='ProtocolContext.m',f);
 }
 assert.deepEqual(names(/\bTIOProtocolStatusPlugin\(/),['InstallerCheck.m','ProtocolContext.h','ProtocolContext.m','TDPhoneBridge.m']);
 // The installer reading (InstallerCheck.m) is the second user: one line, behind "it runs" and the filter for its own requests
 // (tests/InstallerCheckTests.m runs both). Nobody else calls that function, and nobody else hands a connection to the delivery.
 assert.match(text.get('InstallerCheck.m'),/\nBOOL TIOInstallerMarkSend\(NSData \*carrier\)\{\n if\(!NSThread\.isMainThread\|\|!Reader\(\)\.running\|\|!TIOInstallerMarkRequest\(carrier\)\)return NO;\n return TIOProtocolDeliver\(TIOProtocolStatusPlugin\(\),15,carrier\);\n\}\n/);
 assert.deepEqual(lines(/\bTIOProtocolStatusPlugin\(/)['InstallerCheck.m'],1);
 assert.deepEqual(lines(/\bTIOProtocolDeliver\(/),{'InstallerCheck.m':1,'ProtocolContext.h':1,'ProtocolContext.m':2});
 assert.deepEqual(lines(/\bTIOInstallerMarkSend\(/),{'FlashDumpUI.m':1,'InstallerCheck.h':1,'InstallerCheck.m':1});
 assert.match(text.get('ProtocolContext.m'),/\nid TIOProtocolPlugin\(TIOFeature feature\)\{return TIOFeatureOn\(feature\)&&TIOGlassesOpen\(\)\?CurrentPlugin:nil;\}\n/);
 // The gate: glasses that aren't known are there for nobody but these files. One place closes it, and only answers and deletions in the
 // memory of known glasses move it.
 assert.match(text.get('ProtocolContext.m'),/\nNSString \*TIOProtocolDevice\(void\)\{return TIOGlassesOpen\(\)\?TIOProtocolConnectedDevice\(\):nil;\}\n/);
 assert.deepEqual(names(/\bTIOProtocolConnectedDevice\(/),['Addon.m','FlashDumpUI.m','GlassesVersion.m','OTAWizardLook.m','ProtocolContext.h','ProtocolContext.m','TDPhoneBridge.m']);
 assert.deepEqual(lines(/\bTIOProtocolConnectedDevice\(/)['Addon.m'],2);assert.match(text.get('FlashDumpUI.m'),/ dump\.peer=\^NSString \*\{return [^}]*:TIOProtocolDevice\(\);\};[\s\S]* reader\.peer=\^NSString \*\{return [^}]*:TIOProtocolConnectedDevice\(\);\};/,'FlashDumpUI.m: the copy takes known glasses only');   // the hub's card and its question; the installer reading, not the copy
 assert.deepEqual(names(/\bTIOGlassesKnown\.shared (answered|silent|known):/),['OTAWizardLook.m','ProtocolContext.m','TDPhoneBridge.m']);
 // The tapped question passes the closed gate. Four taps start it: Glasses runtime's, the hub's, the wizard's look and the installer reading's. The session's own -ask has one caller.
 assert.deepEqual(names(/\bTDGlassesAsk\(/),['Addon.m','InstallerCheck.m','OTAWizardLook.m','TDPhoneBridge.h','TDPhoneBridge.m','TDPhoneUI.m']);
 assert.deepEqual(names(/\bruntime ask\]/),['TDPhoneBridge.m','TDPhoneUI.m']);assert.match(text.get('TDPhoneUI.m'),/if\(self\.preview\)\{\(void\)\[self\.runtime ask\];return;\}/);
 assert.deepEqual(names(/\bTIOOTAFlashAuthorize\(/),['ExperimentalOTAFlash.h','ExperimentalOTAFlash.m','ExperimentalOTAUI.m']);
 // One line authorizes, through the look, which also empties the memory.
 assert.deepEqual(lines(/\bTIOOTAFlashAuthorize\(/)['ExperimentalOTAUI.m'],1);assert.match(text.get('ExperimentalOTAUI.m'),/\n    Authorize=\^BOOL\(NSError \*\*error\)\{ return TIOOTALookAuthorize\(\^BOOL\(NSError \*\*e\)\{return TIOOTAFlashAuthorize\(e\);\},error\); \};\n/);
 // Speech is no exception (Addon.m links in no test): no stop, no new turn and no stop without a network for glasses that aren't known.
 const addon=text.get('Addon.m');assert.match(addon,/- \(BOOL\)exitVoice \{\n\s*if\(!VoiceExitReady\|\|!TIOGlassesOpen\(\)\)return NO;/);
 assert.match(addon,/if\(_ownsTurn\)return YES;\n\s*if\(!TIOGlassesOpen\(\)\)return NO;/);assert.match(addon,/state\.stopHost=\[Prefs boolForKey:@"noNetworkStopHost"\]&&TIOGlassesOpen\(\);/);
 // Nobody keeps the connection but ProtocolContext.m: it is asked for at each send, so a feature that is switched off stops at once.
 // A route kept from RayNeo's own messages counts only while it names the glasses connected now.
 assert.deepEqual(lines(/\bstatic\s+(__weak\s+)?id\s+\w*[pP]lugin\s*[;=]/),{'ProtocolContext.m':1,[old]:1});   // the old copy is not compiled
 for(const f of ['A2UIProbe.m','GlassesLogProbe.m','SyslogPullUI.m'])assert.match(text.get(f),/static id Connection\(void\)\s*\{\s*return Device\s*&&\s*\[Device isEqual:TIOProtocolDevice\(\)\]\s*\?\s*TIOProtocolPlugin\(/,f);
 // The name each sender uses. Two take it from the command itself, so a repeat nobody tapped has the right one too.
 const feature={'AppBridge.m':'apps','DashboardPhone.m':'cards','DisplayPhoneUI.m':'display','EditorTransport.m':'cards','FocusBridge.m':'focus','ImageUploadNative.m':'imageUpload','MenuLayoutUI.m':'menu',
  'MusicBridge.m':'music','NativeNavigationUI.m':'navigation','SubtitleHUD.m':'captions','camera-v1/CameraUI.m':'camera','local-translation/SubtitleHUD.m':'captions','A2UIProbe.m':'cards','GlassesLogProbe.m':'crashRecord','SyslogPullUI.m':'sensorLog',
  'ClenchLabUI.m':'clench','FlashDumpUI.m':'flashCopy','GlassesShellSend.m':'glassesShell','LanguageFlagRuntime.m':'glassesLanguage','MediaRuntime.m':'music','RemindersRuntime.m':'reminders','BatteryInfoUI.m':'SenderOf(data)','GlassesLockUI.m':'SenderOf(data)'};
 const used={};
 for(const [f,t] of text)if(f!=='ProtocolContext.m'&&f!=='ProtocolContext.h')for(const m of t.matchAll(/\bTIOProtocol(?:Plugin|SendBusiness)\((SenderOf\(data\)|[^),]*)/g))(used[f]??=new Set()).add(m[1]);
 assert.deepEqual(Object.fromEntries(Object.entries(used).map(([f,s])=>[f,[...s]])),Object.fromEntries(Object.entries(feature).map(([f,n])=>[f,[n.includes('(')?n:'TIOFeature_'+n]])));
 assert.match(text.get('BatteryInfoUI.m'),/q\.op==TBQ_OP_LIMIT\?TIOFeature_chargeLimit:TIOFeature_battery;/);
 assert.match(text.get('GlassesLockUI.m'),/q\.op==TLK_OP_MOTION_ON\?TIOFeature_stayUnlocked:TIOFeature_lock;/);
 // Those that follow RayNeo's messages, and every other reader that a message could wake, ask for their feature's name in the hook
 // (tests/FeaturesOffHookTests.m runs it with one name on at a time).
 const hookText=text.get('GlassesChannelHook.m');
 for(const [n,call] of [['cards','TIOA2UIObserveCall'],['crashRecord','TIOGlassesLogObserveCall'],['sensorLog','TIOSyslogObserveCall'],['captions','TIOSubtitleObserveCall']])
  assert.ok(hookText.split(call+'(').length===2&&hookText.includes(`if(TIOFeatureOn(TIOFeature_${n}))${call}(plugin,method,args);`),call);
 assert.match(hookText,/TIOProtocolObserveCall\(self,method,args\);ObserveCall\(self,method,args\);/);
}
test('the list of senders: 17 places, 10 callers of the shared one, two users of the status connection',()=>checkSenders(senderSources()));
// The same check on copies of the sources in which one sender goes around its name: each copy must fail, and name that file.
test('the list of senders against itself: one sender left out never goes unnoticed',()=>{
 const text=senderSources();let copies=0;
 for(const [f,t] of text){
  if(f.startsWith('ProtocolContext.'))continue;
  for(const [from,to] of [[/\bTIOProtocolPlugin\([^)]*\)/g,'TIOProtocolStatusPlugin()'],[/\bTIOProtocolSendBusiness\((?:SenderOf\(data\)|[^,()]*),/g,'TIOProtocolSendBusiness(TIOFeature_base,']])
   for(const m of t.matchAll(from)){
    const copy=new Map(text);copy.set(f,t.slice(0,m.index)+to+t.slice(m.index+m[0].length));copies++;
    assert.throws(()=>checkSenders(copy),e=>[e.message,JSON.stringify(e.actual??''),JSON.stringify(e.expected??'')].join().includes(f),f+': '+m[0]);
   }
 }
 assert.equal(copies,27);   // 17 uses of the connection, 10 of the shared function
 // And one in which a file looks at the glasses that are connected, known or not.
 const allowed=['Addon.m','GlassesVersion.m','TDPhoneBridge.m'];copies=0;
 for(const [f,t] of text){
  if(f.startsWith('ProtocolContext.')||allowed.includes(f)||!/\bTIOProtocolDevice\(\)/.test(t))continue;
  const copy=new Map(text);copy.set(f,t.replace(/\bTIOProtocolDevice\(\)/,'TIOProtocolConnectedDevice()'));copies++;
  assert.throws(()=>checkSenders(copy),e=>[e.message,JSON.stringify(e.actual??'')].join().includes(f),f);
 }
 assert.equal(copies,26);   // InstallerCheck.m names it in a comment; ListHold.m was one until C41 removed the hold; GlassesShellUI.m is one
});
// Reminders on the glasses: the RayNeo app's to-do messages are held after the guard and the observers that learn the
// plugin and the device, before the to-do snapshot and the prior method; ticks and answers are taken before the RayNeo app sees them.
test('Reminders takeover: one hold in MethodHook, one consumer in Send, started with the hook in',()=>{
 const src=f=>fs.readFileSync(new URL('./'+f,import.meta.url),'utf8');
 const hook=src('GlassesChannelHook.m'),body=hook.slice(hook.indexOf('static void MethodHook('),hook.indexOf('static void Send(')),send=hook.slice(hook.indexOf('static void Send('));
 const order=(t,...parts)=>{let last=-1;for(const s of parts){const i=t.indexOf(s);assert.ok(i>last,s);assert.equal(t.indexOf(s,i+1),-1,'once: '+s);last=i;}};
 order(body,'^(id forwarded,id reply){','TIOProtocolObserveCall(self,method,args);','if(TIOFeatureOn(TIOFeature_reminders)&&TIORemindersHoldCall(forwarded,reply))return;','TIOTodoObserveSnapshotMessage(args)','PriorMethod(self,cmd,forwarded,reply);');
 order(send,'TIOTodoPhysicalStatus(e)','if(TIOFeatureOn(TIOFeature_reminders)&&TIORemindersConsume(e)){if(reply)((void(^)(NSData *))reply)(nil);return;}','TIOTodoObservePhysical(physical);');
 assert.match(src('Addon.m'),/\n            if\(TIOFeatureOn\(TIOFeature_reminders\)&&TIOGlassesChannelHookInstalled\(\)\)TIORemindersStart\(\);\n/);
 // Ticks are looked up in every list.
 assert.ok(src('RemindersRuntime.m').includes('        s.fetch=^(BOOL everyList,void (^done)(NSArray *)){TIORemindersFetch(Chosen(),everyList,done);};\n'));
 // Only the page's switch turns it on.
 assert.match(src('RemindersRuntime.m'),/initWithMode:\[Prefs\(\) integerForKey:ModeKey\]/);
 assert.equal([...src('RemindersRuntime.m').matchAll(/\[Sync turnOn\]/g)].length,1);
});
// Wire log port: the hook order is fixed. The stock-traffic evidence must read the original result block
// (its origin check looks at where the block's code lives; the recorder's wrapper lives in the addon), the
// recorder wraps before the guard so a blocked call is recorded with the guard's reply, and the guard
// decides before the prior method runs.
test('MethodHook order: hop, stock evidence, wire log, guard, prior method',()=>{
 const src=f=>fs.readFileSync(new URL('./'+f,import.meta.url),'utf8');
 const hook=src('GlassesChannelHook.m'),body=hook.slice(hook.indexOf('static void MethodHook('),hook.indexOf('static void Send('));
 const stages=src('MethodHookStages.h'),stage=stages.slice(stages.indexOf('static inline BOOL TIOMethodHookGuardStage('));
 const once=(t,s)=>{const i=t.indexOf(s);assert.ok(i>0,s);assert.equal(t.indexOf(s,i+1),-1,'once: '+s);return i;};
 // In MethodHook: claim, hop, evidence (original result block), the shared guard stage; the prior method only in `allowed`.
 const claim=once(body,'wireChannel=TIOWireLogClaimBridgeCall();');
 const hop=once(body,'if(TIOMethodHookHopToMain(call,^{MethodHook(self,cmd,call,result);}))return;');
 const evidence=once(body,'RecordStockEvidence(call,result);');
 const guardStage=once(body,'TIOMethodHookGuardStage(wireChannel,call,result,');
 const prior=once(body,'PriorMethod(self,cmd,forwarded,reply);');
 assert.ok(claim<hop&&hop<evidence&&evidence<guardStage&&guardStage<prior);
 // C41: no call is held back and sent later (the C34 teleprompter list hold is gone): the prior method runs in one place.
 assert.doesNotMatch(hook,/TIOListHold|ListHold\.h|ForwardKept/);
 assert.equal([...hook.matchAll(/PriorMethod\(/g)].length,1);
 // Nothing in MethodHook replaces the call or the result block; the evidence reads the stock block.
 assert.doesNotMatch(body,/\bresult=|\bcall=/);
 // In the shared stage: wrap, guard, verdict, forward, forwarded note, blocked reply, allowed.
 const wrap=once(stage,'result=TIOWireLogWrapBridgeResult(wireChannel,call,result);');
 const guard=once(stage,'@try{otaBlocked=TIOOTAFlashBlockCallSnapshot(call,&teleprompter);}@catch(__unused id e){otaBlocked=YES;teleprompter=nil;}');
 const verdict=once(stage,'if(decided)decided(otaBlocked);');
 const forward=once(stage,'if(!otaBlocked&&teleprompter){id checked=TIOStockTeleprompterForwardCall(teleprompter);if(checked)call=checked;else otaBlocked=YES;}');
 const noted=once(stage,'if(!otaBlocked&&teleprompter)TIOWireLogBridgeForwarded(result,call);');
 const blocked=once(stage,'if(otaBlocked){if(result)((void(^)(id))result)(');
 const allowed=once(stage,'allowed(call,result);');
 assert.ok(wrap<guard&&guard<verdict&&verdict<forward&&forward<noted&&noted<blocked&&blocked<allowed);
 assert.equal([...stage.matchAll(/\bresult=/g)].length,1);assert.equal([...stage.matchAll(/\bcall=/g)].length,1);
 // The host guard sweeps call the same stage function, not a copy of it.
 const harness=src('tests/WireLogGuardHarness.h');
 assert.match(harness,/#import "MethodHookStages\.h"/);assert.match(harness,/TIOMethodHookGuardStage\(@"com\.rayneo\/sdk",call,stock,/);
 assert.doesNotMatch(harness,/TIOOTAFlashBlockCallSnapshot|TIOWireLogWrapBridgeResult|TIOStockTeleprompterForwardCall/);
 // Every wire log line in the shared sources is compiled only with TIO_WIRE_LOG, so the default build has none of it.
 for(const f of ['GlassesChannelHook.m','Addon.m','ResearchCatalog.m','MethodHookStages.h']){
  const stack=[];let seen=0;
  for(const line of src(f).split('\n')){
   if(/^#if/.test(line))stack.push(line.trim());
   else if(/^#el/.test(line))stack[stack.length-1]='#else';
   else if(/^#endif/.test(line))stack.pop();
   else if(/TIOWireLog|WireLog(UI)?\.h|"wireLog"/.test(line)){seen++;assert.ok(stack.includes('#if TIO_WIRE_LOG'),f+': '+line);}
  }
  assert.ok(seen>0,f);
 }
 // The recorder never reads non-plain objects and never changes what it forwards.
 const wire=src('WireLog.m');
 assert.match(wire,/if \(!WLPlain\(v\)\) return WLClassOnly\(v\);/);
 assert.match(wire,/original\(value\); \/\/ first and unchanged/);
 assert.doesNotMatch(wire,/TIOOTAFlash|TIOStockTeleprompter|PriorMethod|sendOnChannel:message:binaryReply:/);
});
// A package run builds the addon itself (both hosts), so a stale build/mapkit dylib is never packaged.
test('turbo-package.sh builds the addon fresh with the requested flags before signing',()=>{
 const wrapper=fs.readFileSync(new URL('../scripts/turbo-package.sh',import.meta.url),'utf8');
 const gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8');
 const pos=s=>{const i=wrapper.indexOf(s);assert.ok(i>0,s);return i;};
 const scrub=pos('for name in $(compgen -e); do [[ $name != TIO_* ]] || unset "$name"; done');
 const remove=pos('rm -f "$ADDON"\n[[ ! -e "$ADDON" ]] ||');
 const sourced=pos('source "$TURBO_INPUTS/package.env"');
 const build=pos('run_logged addon-build env -i PATH="$PATH" HOME="$HOME" ${DEVELOPER_DIR:+DEVELOPER_DIR="$DEVELOPER_DIR"} "${build_flags[@]}" bash "$ED/build.sh" embedded com.rayneo.venus.pub');
 const built=pos("[[ -f \"$ADDON\" ]] || { echo 'PACKAGE FAIL: the addon was not built in this run' >&2; exit 1; }");
 const check=pos('run_logged addon-check addon_check');
 const buildOnly=pos('if [[ $build_only == 1 ]]; then');
 const sign=pos('run_logged signing-preflight codesign');
 const guardDL=pos('run_logged download-only-guard download_only_guard "$ADDON"\n# Download-only');
 const copy=pos('cp -p "$ADDON" "$LOG_DIR/addon/TurboIOPrivateAddon.dylib"\nADDON=$LOG_DIR/addon/TurboIOPrivateAddon.dylib');
 assert.ok(sourced<scrub&&scrub<remove&&remove<build&&build<built&&built<check&&check<copy&&copy<buildOnly&&buildOnly<sign&&sign<guardDL);
 // The signed dylib is the checked copy: its SHA-256 is checked again right before each package.mjs run.
 // Two package runs: download-only and full, both 1.0.21.
 assert.equal([...wrapper.matchAll(/run_logged addon-unchanged addon_unchanged\nrun_logged package node "\$ED\/package\.mjs"/g)].length,2);
 assert.equal([...wrapper.matchAll(/run_logged package node/g)].length,2);
 assert.ok(wrapper.includes("addon_sha=$(tail -n 1 \"$LOG_DIR/addon-check.log\")"));
 // The fresh build is not inside a host branch: it runs for both hosts alike.
 assert.ok(build<wrapper.indexOf('if [[ $host == 1021 ]]; then\n  [[ -f "$TURBO_PROFILE"'));
 assert.equal([...wrapper.matchAll(/build\.sh/g)].length,1);
 // Flag sets: the default is the gate's own build, --apple-ai keeps its earlier set, --wire-log only adds TIO_WIRE_LOG=1.
 const gateFlags=gate.match(/build_stage\(\) \{\n  local release\n  release=\$\(newest_release\)\n  cd "\$ED"\n  ([^\n]*)\\\n    ([^\n]*)\\\n    ([^\n]*) bash build\.sh embedded/);assert.ok(gateFlags);
 const flags=t=>t.trim().split(/\s+/).filter(x=>x.startsWith('TIO_')).sort();
 const named=flags(gateFlags.slice(1).join(' '));assert.equal(named.filter(f=>f.startsWith('TIO_RELEASE=')).join(),'TIO_RELEASE="$release"'); // the first release, named
 const want=named.filter(f=>!f.startsWith('TIO_RELEASE='));
 const defaults=wrapper.match(/else\n  build_flags=\(([^)]*)\)\nfi/);assert.ok(defaults);
 assert.deepEqual(flags(defaults[1]),want);
 const apple=wrapper.match(/if \[\[ -n "\$apple_ai_out" \]\]; then\n  build_flags=\(([^)]*)\)/);assert.ok(apple);
 assert.deepEqual(flags(apple[1]),['TIO_APPLE_AI=1','TIO_CLASSIC_BINDINGS=1','TIO_DISPLAY_FLASH=1','TIO_DISPLAY_PHONE=1','TIO_IMAGE_RX_LAB=1','TIO_MAPKIT_ENABLED=1','TIO_OTA_FLASH_ENABLED=1']);
 assert.ok(wrapper.includes('[[ $wire_log != 1 ]] || build_flags+=(TIO_WIRE_LOG=1)'));
 assert.ok(!want.includes('TIO_WIRE_LOG=1'));
 // The built addon carries the recorder exactly when it was asked for.
 const addonCheck=wrapper.slice(wrapper.indexOf('addon_check() {'),wrapper.indexOf('run_logged addon-check addon_check'));
 assert.match(addonCheck,/grep -Eq ' _TIOWireLogStart\$' <<<"\$symbols"/);
 // --build-only stops before the identity is used or an output directory is named.
 const stop=wrapper.slice(buildOnly,wrapper.indexOf('\nfi\n',buildOnly));
 assert.match(stop,/exit 0$/);assert.ok(buildOnly<wrapper.indexOf('\nFINAL=$TURBO_INPUTS/package\n'));
 // The output path is settled, and refused when it is taken, before the identity is used.
 assert.ok(pos('\ncheck_final\n# Built')<pos('\nOUT=$STAGE/package\n')&&pos('\nOUT=$STAGE/package\n')<sign);assert.doesNotMatch(wrapper,/package-logs|signed-\$/);
 // The move: the final folder is checked again, signals are held, and only then the two folders change places in one step (RENAME_SWAP is 2).
 const again=pos('\nrm -rf "$OUT/logs/addon"\n'),recheck=wrapper.indexOf('\ncheck_final\n',again),hold=wrapper.indexOf("\ntrap '' HUP INT TERM\n",recheck);
 assert.ok(again<recheck&&recheck<hold&&hold<pos('.renamex_np(os.fsencode(new),os.fsencode(final),2)'));
 // The gate's default build must have no recorder at all.
 assert.match(gate,/\n  bash "\$REPO\/scripts\/wirelog-absent\.sh" "\$addon"\n/);
 assert.match(addonCheck,/bash "\$REPO\/scripts\/wirelog-absent\.sh" "\$ADDON"/);
 // No piped nm check anywhere in the scripts: under pipefail a match reads as nm's SIGPIPE.
 for(const text of [wrapper,gate,fs.readFileSync(new URL('../scripts/wirelog-absent.sh',import.meta.url),'utf8')])assert.doesNotMatch(text.split('\n').filter(l=>!/^\s*#/.test(l)).join('\n'),/\bnm [^\n|]*\|\s*grep/);
});
// The leak check must really fire. A dylib with the real recorder (WireLog.m built with TIO_WIRE_LOG=1) and
// enough other symbols that nm is still writing when grep matches: the check fails on it and passes without
// the recorder, while the old piped form (`nm | grep -q` under pipefail) misses it.
import {spawnSync} from 'node:child_process';
test('wirelog-absent.sh fails on a TIO_WIRE_LOG=1 build',()=>{
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'wirelog-absent-'));
 try{
  const filler=path.join(dir,'filler.c');
  let c='';for(let i=0;i<30000;i++)c+=`int tio_filler_${String(i).padStart(5,'0')}(void){return ${i};}\n`;
  fs.writeFileSync(filler,c);
  const wire=path.join(dir,'wire.dylib'),plain=path.join(dir,'plain.dylib');
  const cc=(out,extra)=>{const r=spawnSync('xcrun',['clang','-dynamiclib','-O0','-fobjc-arc','-framework','Foundation','-o',out,filler,...extra],{encoding:'utf8'});assert.equal(r.status,0,r.stderr);};
  // The recorder asks DownloadOnlySafety.m whose call it is; every build has that file, so the plain one gets it too.
  const shared=['-fmodules','-framework','NaturalLanguage','-I',packageTestDirectory,...['DownloadOnlySafety.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'].map(f=>path.join(packageTestDirectory,f))];
  cc(wire,['-DTIO_WIRE_LOG=1',...shared,path.join(packageTestDirectory,'WireLog.m'),path.join(packageTestDirectory,'lock_codec.c')]);
  cc(plain,shared);
  const check=f=>spawnSync('bash',[path.join(packageTestDirectory,'../scripts/wirelog-absent.sh'),f],{encoding:'utf8'});
  const hit=check(wire);assert.equal(hit.status,1,hit.stdout+hit.stderr);assert.match(hit.stderr,/Unexpected wire log symbol/);
  const clean=check(plain);assert.equal(clean.status,0,clean.stderr);
  const piped=spawnSync('bash',['-c','set -o pipefail; if nm "$1" | grep -q WireLog; then exit 0; else exit 1; fi','x',wire]);
  assert.equal(piped.status,1,'the piped form should miss the match here, or this test proves nothing');
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
// C41: the REC pill and the Wire log page show what WireLog.m says about the hook (tests/WireLogHookTests.m checks those texts in
// every hook state); the pill takes its text and VoiceOver label from there each second, the page its line on the first row.
test('wire log: the REC pill and the page say when the recording is incomplete',()=>{
 const ui=fs.readFileSync(new URL('./WireLogUI.m',import.meta.url),'utf8');
 const sync=ui.slice(ui.indexOf('static void SyncPillText(void) {'),ui.indexOf('static void SyncPill(void) {'));
 assert.match(sync,/NSString \*text = TIOWireLogPillText\(\);/);assert.match(sync,/PillLabel\.accessibilityLabel = TIOWireLogPillAccessibility\(\);/);
 const pill=ui.slice(ui.indexOf('static void SyncPill(void) {'),ui.indexOf('void TIOWireLogUIInstall(void) {'));
 assert.match(pill,/if \(Pill\) \{ SyncPillText\(\);/);assert.match(pill,/PillLabel = label;\n    SyncPillText\(\);/);
 assert.doesNotMatch(ui,/TIOText\(@"wirelog\.pill/);
 const row=ui.slice(ui.indexOf('if (ip.section == SecRecord) {'),ui.indexOf('} else if (ip.section == SecStart) {'));
 assert.match(row,/NSString \*incomplete = TIOWireLogIncompleteLine\(\);\n        if \(incomplete\) detail = /);assert.match(row,/cell\.detailTextLabel\.text = detail;/);
 const hook=fs.readFileSync(new URL('./GlassesChannelHook.m',import.meta.url),'utf8');
 assert.match(hook,/\(void\)TIOInstallWireLogHook\(\);TIOWireLogMaybeAutoStart\(\);TIOWireLogUIInstall\(\);/);
});
// C41 (owner, 12-16): the lock page's link as GlassesLockUI.m builds it. tests/GlassesLockTests.m runs the link, TIOLockFlashWatch and
// TIOLockArming; this checks that the page wires them: the foreground only for `allowed`, QUERY and MOTION_ON through `quiet`, a started
// update blocking until the glasses restarted, `leave` on a real background, and the triggers of the automatic arming.
test('lock: background head motion, the update block until a restart, and the arming triggers are wired',()=>{
 const ui=fs.readFileSync(new URL('./GlassesLockUI.m',import.meta.url),'utf8');
 const link=ui.slice(ui.indexOf('static TIOGlassesLockLink *Link(void){'),ui.indexOf('static TIOLockMotion *Motion(void){'));
 assert.match(link,/allowed:\^BOOL\{\n  return TIOAppPresenceAllows\(UIApplication\.sharedApplication\.applicationState\)&&!FlashBlocks\(\);\n \}/);
 assert.match(link,/link\.quiet=\^BOOL\{return !FlashBlocks\(\);\};/);
 assert.match(link,/link\.updateStarted=\^BOOL\{return \[TIOOTAFlashStatus\(\)\[@"started"\]isEqual:@YES\]&&FlashBlocks\(\);\};/);
 assert.match(link,/left:\^\{\[link leave\];\} back:nil\];/);assert.doesNotMatch(link,/\[link cancel\]/);
 assert.match(link,/send:\^BOOL\(NSData \*data\)\{return TIOProtocolSendBusiness\(SenderOf\(data\),15,data\);\}/);
 const blocks=ui.slice(ui.indexOf('static BOOL FlashBlocks(void){'),ui.indexOf('static TIOGlassesLockLink *Link(void){'));
 assert.match(blocks,/if\(\[stage doubleValue\]==0\)return NO;if\(\[stage doubleValue\]<2\)return YES;/);
 assert.match(blocks,/NSString \*pair=TIOProtocolDevice\(\);/);
 assert.match(blocks,/\[FlashWatch\(\) blocks:pair started:YES pieces:\[flash\[@"validatedSlices"\] unsignedIntegerValue\] version:\[TIOGlassesKnown\.shared versionOf:pair\]\]/);
 assert.match(ui,/addObserverForName:TIOProtocolGlassesLostNotification object:nil queue:NSOperationQueue\.mainQueue usingBlock:\^\(NSNotification \*n\)\{\n   NSDictionary \*flash=TIOOTAFlashStatus\(\);\n   \[watch linkLost:n\.object started:\[flash\[@"started"\] isEqual:@YES\] pieces:\[flash\[@"validatedSlices"\] unsignedIntegerValue\]\];/);
 // The arming: known glasses only (TIOProtocolDevice is nil for others, decision 15), and its three triggers.
 assert.match(ui,/open:\^BOOL\{return TIOProtocolDevice\(\)\.length>0&&TIOGlassesLockHubVisible\(\);\}/);
 const start=ui.slice(ui.indexOf('void TIOGlassesLockStart(void){'),ui.indexOf('typedef NS_ENUM(NSInteger,TIOLockRow)'));
 assert.match(start,/addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue\.mainQueue usingBlock:\^\(NSNotification \*n\)\{\(void\)n;\[Arming\(\) arm\];\}\]/);
 assert.match(start,/if\(mine==upEpoch&&TIOProtocolLinkState\(\)==TIOProtocolLinkUp\)\[Arming\(\) arm\];/);
 assert.equal(start.split('[Arming() arm]').length-1,4);assert.doesNotMatch(start,/SendMotion\(/);assert.match(start,/\(void\)FlashWatch\(\);/);
 // The worn row's line from the reply flag.
 assert.match(ui,/NSString \*state=self\.link\.known\?TIOLockMotionLineId\(m\):nil;/);
});
// C41: nothing takes the Home card's battery line any more (c41(o1)), so the card's levels are TIOBatteryCardLevels alone.
test('battery: the Home card reads its levels without a lineTaken switch',()=>{
 const ui=fs.readFileSync(new URL('./BatteryInfoUI.m',import.meta.url),'utf8'),addon=fs.readFileSync(new URL('./Addon.m',import.meta.url),'utf8');
 assert.match(ui,/\nvoid TIOBatteryCachedState\(NSInteger \*left,NSInteger \*right,NSString \*\*line\)\{\n TIOBatteryLink \*l=Link\(\);TIOBatteryLevels v=TIOBatteryCardLevels\(l\);/);
 assert.match(addon,/TIOBatteryCachedState\(&left,&right,&line\);/);
 for(const f of ['BatteryInfo.h','BatteryInfo.m','BatteryInfoUI.h','BatteryInfoUI.m','Addon.m'])assert.doesNotMatch(fs.readFileSync(new URL('./'+f,import.meta.url),'utf8'),/lineTaken|CardLevelsForLine/,f);
});
// C41: the glasses write 咕咕显示 and 咕咕导航 without a space since TMG27 (zhlabel(1)); the phone's own texts match. The release
// history (RELEASE.md, README-zh.md) keeps what those releases showed.
test('the Chinese tile names have no space after 咕咕',()=>{
 const strings=fs.readFileSync(new URL('./i18n/strings.jsonl',import.meta.url),'utf8').split('\n').filter(Boolean).map(l=>JSON.parse(l));
 const zh=k=>strings.find(e=>e.key===k).zh;assert.equal(zh('menu.tile.cuckooDisplay'),'咕咕显示');assert.equal(zh('menu.tile.cuckooNav'),'咕咕导航');
 const root=new URL('.',import.meta.url);
 for(const f of fs.readdirSync(root,{recursive:true}))if(/\.(m|h|c|py|jsonl)$/.test(f)&&!/^build\//.test(f))assert.doesNotMatch(fs.readFileSync(new URL(f,root),'utf8'),/咕咕 (显示|导航)/,f);
});
// G1: on the download-only host TIOOTAFlashBlockCall delegates before any flag-dependent code.
test('download-only refusal comes first in TIOOTAFlashBlockCall and depends on no flag',()=>{
 const flash=fs.readFileSync(new URL('./ExperimentalOTAFlash.m',import.meta.url),'utf8');
 const body=flash.slice(flash.indexOf('BOOL TIOOTAFlashBlockCallSnapshot(id call,'));
 // Then a RayNeo AI version the guard does not know (C40 stop 3) takes the same refusal, again before any flag.
 // Next the full host's gate, chosen before any flag-dependent code: nothing above the full-host branch reads a build flag.
 const head=body.slice(0,body.indexOf('    if(!full&&!TIOOTAFlashBuild())return NO;')).replace(/\n\s*\/\/[^\n]*/g,'');
 assert.equal(head,'BOOL TIOOTAFlashBlockCallSnapshot(id call,NSDictionary **teleprompter){\n    if(teleprompter)*teleprompter=nil;\n    if(TIOOTADownloadOnlyHost())return DownloadOnlyBlock(call,teleprompter);\n    BOOL full=TIOOTAFullHost();\n    if(!full&&TIOOTARayNeoHost())return DownloadOnlyBlock(call,teleprompter);\n');
 for(const f of ['static void ObserveDisconnect(','static BOOL Business9Call(','BOOL TIOOTAFullHost(void){']){const fn=flash.slice(flash.indexOf(f),flash.indexOf('\n}\n',flash.indexOf(f)));assert.ok(fn.length>0,f);assert.doesNotMatch(fn,/#if|TIO_[A-Z_]+_ENABLED|TIO_DISPLAY_|TIOOTAFlashBuild/);}
 assert.match(flash,/\nBOOL TIOOTAFlashBlockCall\(id call\)\{return TIOOTAFlashBlockCallSnapshot\(call,NULL\);\}\n/);
 assert.match(flash,/\nBOOL TIOOTADownloadOnlyBlockCall\(id call\)\{return DownloadOnlyBlock\(call,NULL\);\}\n/);
 const pure=flash.slice(flash.indexOf('NSString *const TIOOTADownloadOnlyGuardMarker'),flash.indexOf('// Full host (profile ios1021 on 1.0.21/1'));
 assert.ok(pure.length>0);assert.doesNotMatch(pure,/#if|TIO_[A-Z_]+_ENABLED|TIO_DISPLAY_|TIOOTAFlashBuild|ScopedFileSenders/);
 assert.ok(pure.includes(packaging.DOWNLOAD_ONLY_GUARD_MARKER));
 // The full-host region compiles in every build: no preprocessor branch, and it carries the packager's marker.
 const fullRegion=flash.slice(flash.indexOf('NSString *const TIOOTAFullHostGuardMarker'),flash.indexOf('BOOL TIOOTAFlashBlockCallSnapshot(id call,'));
 assert.ok(fullRegion.includes('TIOOTAFullHostGuardMarker=@"'+packaging.FULL_HOST_GUARD_MARKER+'"'));assert.doesNotMatch(fullRegion,/#if|TIO_[A-Z_]+_ENABLED|TIO_DISPLAY_/);
 // test.py builds the guard test with and without the flash/phone flags and compares the sweep.
 const py=fs.readFileSync(new URL('./test.py',import.meta.url),'utf8');
 assert.match(py,/'noflags':\(\[\],\[\],False\)/);assert.match(py,/refusal differs between flag sets/);
});
test('download-only addon gate: guard symbols and marker are required',()=>{
 const symbols=packaging.DOWNLOAD_ONLY_GUARD_SYMBOLS.map(n=>'0000000000001000 T '+n).join('\n')+'\n';
 const addon=Buffer.concat([Buffer.alloc(16),Buffer.from(packaging.DOWNLOAD_ONLY_GUARD_MARKER+'; business 9 refused'),Buffer.alloc(16)]);
 assert.ok(packaging.validateDownloadOnlyAddon(symbols,addon));
 for(const name of packaging.DOWNLOAD_ONLY_GUARD_SYMBOLS){
  assert.throws(()=>packaging.validateDownloadOnlyAddon(symbols.replace(' T '+name+'\n','\n'),addon),new RegExp('download_only_guard_missing:'+name));
  assert.throws(()=>packaging.validateDownloadOnlyAddon(symbols.replace(' T '+name+'\n',' T '+name+'X\n'),addon));
 }
 assert.throws(()=>packaging.validateDownloadOnlyAddon(symbols,Buffer.alloc(64)),/download_only_guard_missing:marker/);
 // G4: an addon built before the businessId width check (marker 01) is refused.
 assert.match(packaging.DOWNLOAD_ONLY_GUARD_MARKER,/GUARD-04; flag-independent; businessId above 255 refused; stock teleprompter sendFile allow-listed$/);
 // D5: an addon built before the teleprompter allow-list (marker 02) is refused.
 assert.throws(()=>packaging.validateDownloadOnlyAddon(symbols,Buffer.from('ota guard=IOS1011-DOWNLOAD-GUARD-02; flag-independent; businessId above 255 refused; business 9 refused except the empty version query')),/download_only_guard_missing:marker/);
 assert.throws(()=>packaging.validateDownloadOnlyAddon(symbols,Buffer.from('ota guard=IOS1011-DOWNLOAD-GUARD-01; flag-independent; business 9 refused except the empty version query')),/download_only_guard_missing:marker/);
 assert.throws(()=>packaging.validateDownloadOnlyAddon(symbols,undefined),/marker/);
 // C40: an addon built before the guard covered 1.0.37 (marker 03) is refused, alone or beside 04, in either order, by the
 // packager and by the two scripts' own lines.
 const now=packaging.DOWNLOAD_ONLY_GUARD_MARKER,old=now.replace('GUARD-04','GUARD-03'),nul=String.fromCharCode(0);assert.notEqual(old,now);
 const cases=[[now,true],[now+nul+now,true],[old,false],[old+nul+now,false],[now+nul+old,false],['nothing',false],[now.replace('GUARD-04','GUARD-040'),false]];
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'guard-marker-'));
 try{for(const [text,good] of cases){
  const bytes=Buffer.concat([Buffer.alloc(16),Buffer.from(text),Buffer.alloc(16,255)]),file=path.join(dir,'addon');fs.writeFileSync(file,bytes);
  if(good)assert.ok(packaging.validateDownloadOnlyAddon(symbols,bytes));else assert.throws(()=>packaging.validateDownloadOnlyAddon(symbols,bytes),/download_only_guard_(missing|stale):marker/);
  for(const script of ['turbo-package.sh','turbo-gate.sh']){
   const lines=fs.readFileSync(new URL('../scripts/'+script,import.meta.url),'utf8').split('\n').filter(l=>l.includes('DOWNLOAD-ONLY-GUARD-04'));assert.equal(lines.length,2,script);
   const r=spawnSync('bash',['-c','set -euo pipefail\ncheck(){ local addon=$1\n'+lines.join('\n')+'\n}\ncheck "$1"','check',file]);assert.equal(r.status===0,good,script+': '+JSON.stringify(text));
  }
 }}finally{fs.rmSync(dir,{recursive:true,force:true});}
 const s=fs.readFileSync(new URL('./package.mjs',import.meta.url),'utf8');
 assert.match(s,/if\(!host\.routePatch\)validateDownloadOnlyAddon\(symbols,fs\.readFileSync\(o\.addon\)\);/);
 assert.ok(s.indexOf('validateDownloadOnlyAddon(symbols,')<s.indexOf("fs.mkdirSync(destination"));
 // The wrapper and the gate check the same names before anything is packaged.
 const wrapper=fs.readFileSync(new URL('../scripts/turbo-package.sh',import.meta.url),'utf8'),gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8');
 for(const name of packaging.DOWNLOAD_ONLY_GUARD_SYMBOLS)assert.ok(wrapper.includes(name),name);
 for(const name of packaging.DOWNLOAD_ONLY_GUARD_SYMBOLS.filter(n=>!['_TIOOTAFlashBlockCall','_TIOInstallGlassesChannelHook'].includes(n)))assert.ok(gate.includes(name),name);
 assert.ok(wrapper.includes(packaging.DOWNLOAD_ONLY_GUARD_MARKER)&&gate.includes(packaging.DOWNLOAD_ONLY_GUARD_MARKER));
 const branch=wrapper.slice(wrapper.indexOf('if [[ $host == 1021 ]]; then\npkg_host'),wrapper.indexOf('run_logged package node "$ED/package.mjs" --host "$pkg_host"'));
 assert.match(branch,/run_logged download-only-guard download_only_guard "\$ADDON"/);
});
test('real addon build carries the download-only guard',t=>{
 const addon=path.join(packageTestDirectory,'build/mapkit/TurboIOPrivateAddon.dylib');if(!fs.existsSync(addon))return t.skip('build the embedded addon first');
 assert.ok(packaging.validateDownloadOnlyAddon(runFixtureCommand('/usr/bin/nm',['-g',addon],{encoding:'utf8',maxBuffer:64*1024*1024}),fs.readFileSync(addon)));
});
// G3: the export panel reads Auto Update and never writes RayNeo's preferences.
test('export panel reads Auto Update without writing preferences',()=>{
 const src=f=>fs.readFileSync(new URL('./'+f,import.meta.url),'utf8');
 for(const f of ['FirmwareExportUI.m','DownloadOnlySafety.m']){
  const text=src(f);
  assert.doesNotMatch(text,/setObject:|setBool:|setValue:|removeObjectForKey:|synchronize|TIOOTAFlashDisableAutoUpdate/,f);
 }
 const ui=src('FirmwareExportUI.m');
 assert.match(ui,/TIOFirmwareExportSafetyModel\(TIOHostProfile\(\),TIOGlassesChannelHookInstalled\(\)&&Guarded\(\),\[TIOOTAGuardStatus\(\)\[@"transportHookReady"\] boolValue\],TIOGlassesChannelStockTrafficSeen\(\),/);
 // The guard row is green, amber or red from the model's guardLevel, refreshed while the panel is visible.
 assert.match(ui,/\[\(self\.safety\?:SafetyModel\(\)\)\[@"guardLevel"\] isEqual:@"ok"\]/);
 assert.match(ui,/\[\(self\.safety\?:SafetyModel\(\)\)\[@"guardLevel"\] isEqual:@"warn"\]/);
 assert.match(ui,/scheduledTimerWithTimeInterval:1 repeats:YES block:/);
 assert.match(ui,/name:TIOGlassesChannelStockTrafficNotification object:nil\]/);
 assert.match(ui,/if\(\[m\[@"guardLevel"\] isEqual:@"warn"\]\)return TIOText\(@"hub\.status\.firmwareExport\.waiting"\);/);
 assert.match(ui,/NSUserDefaults\.standardUserDefaults\.dictionaryRepresentation/);
 assert.match(ui,/- \(void\)viewWillAppear:\(BOOL\)animated\{\[super viewWillAppear:animated\];\[self updateSafety\];\}/);
 assert.match(ui,/if\(s==SectionStatus\)return 3;/);
 assert.match(ui,/self\.tableView\.tableHeaderView=box;/);
});
import {ROUTE_PROFILES,routeProfile} from './patch-route.mjs';
// The full host gate check (validateFull1021Addon): the download-only guard and the flag-independent full-host gate
// (its marker and the functions it names) are both required, in the packager and in the wrapper.
test('full host gate check: the download-only guard and the full-host gate are required',()=>{
 const names=[...packaging.DOWNLOAD_ONLY_GUARD_SYMBOLS,...packaging.FULL_HOST_GUARD_SYMBOLS];
 const symbols=names.map(n=>'0000000000000000 T '+n).join('\n'),addon=Buffer.from('x\0'+packaging.DOWNLOAD_ONLY_GUARD_MARKER+'\0'+packaging.FULL_HOST_GUARD_MARKER+'\0');
 assert.ok(packaging.validateFull1021Addon(symbols,addon));assert.ok(packaging.validateFullHostAddon('ios1021',symbols,addon));
 for(const n of names)assert.throws(()=>packaging.validateFull1021Addon(symbols.split('\n').filter(l=>!l.endsWith(' '+n)).join('\n'),addon),/guard_missing/,n);
 assert.throws(()=>packaging.validateFull1021Addon(symbols,Buffer.from(packaging.DOWNLOAD_ONLY_GUARD_MARKER)),/full_host_guard_missing:marker/);
 assert.throws(()=>packaging.validateFull1021Addon(symbols,Buffer.from(packaging.FULL_HOST_GUARD_MARKER)),/download_only_guard_missing:marker/);
 // An addon from C20 (the arm markers, no full-host gate marker) is refused.
 const c20=Buffer.from('x\0'+packaging.DOWNLOAD_ONLY_GUARD_MARKER+'\0ota guard=FULL-DISARM-01; flag-independent\0ota guard=FULL1021-ARM-01\0');
 assert.throws(()=>packaging.validateFull1021Addon(symbols,c20),/full_host_guard_missing:marker/);
 for(const h of ['ios107','ios1011','ios1011-download','ios1021-download','IOS1021','',undefined])assert.throws(()=>packaging.validateFullHostAddon(h,symbols,addon),/not_a_full_host/);
 assert.equal(packaging.FULL_1011_ARM_SYMBOLS,undefined);assert.equal(packaging.FULL_1021_ARM_SYMBOLS,undefined);assert.equal(packaging.validateFull1011Addon,undefined);
 // The native marker is the packager's string; the wrapper and the gate check the same names and marker.
 assert.ok(fs.readFileSync(new URL('./ExperimentalOTAFlash.m',import.meta.url),'utf8').includes('TIOOTAFullHostGuardMarker=@"'+packaging.FULL_HOST_GUARD_MARKER+'"'));
 const wrapper=fs.readFileSync(new URL('../scripts/turbo-package.sh',import.meta.url),'utf8'),gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8');
 for(const n of packaging.FULL_HOST_GUARD_SYMBOLS){assert.ok(wrapper.includes(n),n);assert.ok(gate.includes(n),n);}
 assert.ok(wrapper.includes(packaging.FULL_HOST_GUARD_MARKER)&&gate.includes(packaging.FULL_HOST_GUARD_MARKER));
 assert.doesNotMatch(wrapper,/ARM-0|DISARM|full_1011_guard|_TIOOTAFlashArm|_TIOOTAArm/);assert.doesNotMatch(gate,/ARM-0|DISARM|_TIOOTAFlashArm|_TIOOTAArm|_TIOExperimentalOTAMemberCount/);
});
test('packager source: the full host build patches its own offsets, writes its profile marker and checks its pinned output',()=>{
 const s=fs.readFileSync(new URL('./package.mjs',import.meta.url),'utf8');
 assert.match(s,/if\(host\.fullHost\)validateFullHostAddon\(host\.name,symbols,fs\.readFileSync\(o\.addon\)\);/);
 assert.ok(s.indexOf('validateFullHostAddon(host.name,symbols,')<s.indexOf('fs.mkdirSync(destination'));
 assert.deepEqual(Object.values(HOST_PROFILES).filter(h=>h.fullHost).map(h=>[h.name,h.fullHost]),[['ios1021','1021-full'],['ios1037','1037-full']]);
 // Every row is either the route-patched full host or the stock download-only host.
 for(const h of Object.values(HOST_PROFILES))assert.equal(!!h.fullHost,h.routePatch===true,h.name);
 assert.match(s,/patchOTARoute\(fs\.readFileSync\(image\),host\.routeProfile\)\.output/);
 assert.match(s,/if\(host\.hostProfileMarker\)run\('plutil',\['-insert','TIOHostProfile','-string',host\.hostProfileMarker,plist\]\);/);
 assert.doesNotMatch(s,/TIOExperimentalOTAQueryRouting|routingMarker|flashArmed|captureBeforeArming/);
 assert.match(s,/wireLogCapture:stockOnly\?`Capture a wire log during every flash\.[^`]*`:`Capture a wire log during every flash\. The \$\{host\.version\} OTA sequence the tests replay is the one recorded during the TMG12 flash of 2026-11-15\.`/);
 assert.match(s,/plist\.TIOHostProfile!==host\.hostProfileMarker\|\|plist\.TIOExperimentalOTABuild!==release\.name\|\|plist\.UISupportedDevices!==undefined\|\|\(stockOnly\?fs\.existsSync\(path\.join\(app,CANDIDATE_RESOURCE\)\):!fs\.existsSync\(path\.join\(app,CANDIDATE_RESOURCE\)\)\)\)throw Error\(tag/);
 assert.match(s,/if\(!routeProfile\(host\.routeProfile\)\.outputSHA\|\|digest\(fs\.readFileSync\(path\.join\(app,'Frameworks\/App\.framework\/App'\)\)\)!==routeProfile\(host\.routeProfile\)\.outputSHA\)throw Error\(tag\+'_route_output_mismatch'\)/);
 assert.match(s,/if\(host\.routePatch\)verifyRoute\(fs\.readFileSync\(path\.join\(app,'Frameworks\/App\.framework\/App'\)\),host\.routeProfile\);/);
});
test('wrappers: --host 1021-full packages the full build with the release ZIP and without product',()=>{
 const wrapper=fs.readFileSync(new URL('../scripts/turbo-package.sh',import.meta.url),'utf8');
 const branch=wrapper.slice(wrapper.indexOf('\nelse\n# The full 1.0.21 host'),wrapper.indexOf('\nfi\nactive=timings'));
 assert.ok(branch.length>0);
 assert.match(branch,/full_profile=ios1021\n/);
 assert.match(branch,/run_logged full-1021-guard full_1021_guard "\$ADDON"/);
 assert.match(branch,/full_profile=ios1021\nfull_app=\$TURBO_APP1021\nif \[\[ \$host == 1037-full \]\]; then full_profile=ios1037; full_app=\$TURBO_APP1037; fi\n/);
 assert.match(branch,/--host "\$full_profile" --app "\$full_app"/);assert.match(branch,/\$\{firmware_args\[@\]\+"\$\{firmware_args\[@\]\}"\} --release "\$release"/);assert.match(wrapper,/\n  firmware_args=\(--firmware "\$firmware"\)\n/);
 assert.match(branch,/assert profile in \('ios1021','ios1037'\), 'unknown full host profile'\n/);assert.match(branch,/\nstock_only=pins\['packages'\]\[0\]\['kind'\]=='STOCK'\nassert \(pins\['stockBase'\]=='1\.0\.7\.22'\)==\(profile=='ios1037'\) and \(not stock_only or profile=='ios1037'\), /);assert.doesNotMatch(branch,/routing/);
 // Without --release the build is the only release in releases.json (several: --release required). The full host
 // takes the release's checked ZIP from releases.json, only when releases.json lists that host for the release; the
 // download-only host refuses an explicit --release.
 assert.match(wrapper,/firmware=''\n/);assert.doesNotMatch(wrapper,/release_built_for default|release:-default|'firmware-pins\.json'/);
 assert.match(wrapper,/if len\(names\)!=1: sys\.exit\("several releases in releases\.json: pass --release cN"\)/);
 assert.match(wrapper,/if \[\[ \$host == 1021 \]\]; then\n  \[\[ -z \$explicit_release \]\] \|\| \{ echo 'PACKAGE FAIL: --release needs --host 1021-full or 1037-full[^\n]*exit 2; \}\nelse\n  release_built_for "\$release" "\$host" \|\| \{[^\n]*exit 2; \}\n  firmware=\$\(python3 -I "\$REPO\/firmware\/tools\/phone_pins\.py" --resolve "\$release" --inputs "\$TURBO_INPUTS"\)/);
 assert.match(wrapper,/sys\.argv\[3\] in r\["hosts"\]/);
 assert.match(wrapper,/\[\[ \$host != 1021-full \]\] \|\| run_logged full-1021-guard full_1021_guard "\$ADDON"/);
 assert.match(wrapper,/\[\[ \$host != 1021 \]\] \|\| run_logged download-only-guard download_only_guard "\$ADDON"/);
 assert.match(wrapper,/full_1021_guard\(\) \{\n  local symbols name\n  download_only_guard "\$1" \|\| return 1\n/);
 for(const n of packaging.FULL_HOST_GUARD_SYMBOLS)assert.ok(wrapper.includes(n),n);assert.ok(wrapper.includes(packaging.FULL_HOST_GUARD_MARKER));
 assert.match(wrapper,/\nbuild_flags\+=\(TIO_RELEASE="\$release"\)\n/);
 assert.match(branch,/'firmware-pins-'\+sys\.argv\[2\]\+'\.json'/);
 assert.match(branch,/report\['release'\]==sys\.argv\[2\]/);
 assert.match(branch,/ipa\.read\('Payload\/Runner\.app\/'\+first\)/);assert.match(branch,/first='TurboStockFirmware\.zip' if stock_only else 'TurboWeReadCandidate\.zip'\n/);assert.match(branch,/bundled ZIP in the signed IPA is not the release ZIP/);
 assert.doesNotMatch(branch,/--product|TURBO_APP107|TURBO_APP1011|ios1011'|ios1011-download|ios1021-download/);
 assert.match(branch,/report\['hostProfile'\]==profile and report\['flashAuthorized'\] is False, 'unexpected host profile or flash authorization'/);
 assert.match(branch,/info\.get\('TIOHostProfile'\)==profile/);
 assert.match(branch,/'UISupportedDevices' not in info/);
});

// Release configurations (releases.json, firmware/tools/phone_pins.py): C39 (TMG26 on stock 1.0.6.11, for the full
// 1.0.21 host), C40 (stock 1.0.7.22 alone, for the full 1.0.37 host) and C41 (TMG27, then stock 1.0.7.22, for the same host).
// With several, a build that names no release is refused.
test('releases: C39, C40 and C41; C39\'s packages, its pins, the addon release marker and the full-host-only --release',async()=>{
 const m=await import('./package.mjs');
 assert.deepEqual(m.releaseNames(),Object.keys(JSON.parse(fs.readFileSync(new URL('./releases.json',import.meta.url),'utf8')).releases));assert.deepEqual(m.releaseNames(),['c39','c40','c41']);
 assert.throws(()=>m.soleRelease(),/^Error: release_required$/);assert.throws(()=>m.releasePins(),/^Error: release_required$/);
 const c39=m.releasePins('c39');
 assert.equal(c39.release,'c39');assert.equal(c39.name,'TMG26');assert.equal(c39.zipSHA256,'ba125d71d50e5368874dc70563fc2a1837b9fdb2318f742f0109506ecf475650');assert.equal(c39.zipBytes,10333562);
 assert.equal(c39.otaVersion,'Strix OS 1.0.6.11');assert.equal(c39.folder,'Strix_OS_1.0.6.11');assert.equal(c39.stockBase,'1.0.6.11');
 assert.deepEqual(c39.acceptOsVersions,['Strix OS 1.0.5.12','Strix OS 1.0.6.11']);assert.deepEqual(c39.acceptQueryCodes,['01.00.05.0012','01.00.06.0011']);
 assert.equal(c39.feedVersionName,'0100060011');assert.equal(c39.feedVersionCode,100060011);
 // No firmware-pins.json any more, and no pins file for a removed release.
 for(const f of ['firmware-pins.json','firmware-pins-c16.json','firmware-pins-c17.json','firmware-pins-c18.json','firmware-pins-c20.json','firmware-pins-c21.json'])assert.equal(fs.existsSync(new URL('./'+f,import.meta.url)),false,f);
 for(const bad of ['c99','c20','c21','c32','c33','c34','c35','c37','c38','C39','default','default ','../c39','',null,1])assert.throws(()=>m.releasePins(bad),/unknown_release/);
 // Two packages: TMG26 (the default) and stock 1.0.6.11, each with its resource name; the marker lists both.
 assert.deepEqual(m.releasePackages(c39).map(e=>[e.name,e.kind,e.resource,e.zipBytes,e.zipSHA256]),[
  ['TMG26','TMG','TurboWeReadCandidate.zip',10333562,'ba125d71d50e5368874dc70563fc2a1837b9fdb2318f742f0109506ecf475650'],
  ['STOCK-1.0.6.11','STOCK','TurboStockFirmware.zip',9447267,'5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e']]);
 for(const broken of [{...c39,packages:[]},{...c39,packages:[c39.packages[1],c39.packages[0]]},{...c39,packages:[{...c39.packages[0],zipSHA256:'0'.repeat(64)},c39.packages[1]]},{...c39,packages:[c39.packages[0],{...c39.packages[1],resource:'TurboWeReadCandidate.zip'}]},{...c39,packages:[c39.packages[0],{...c39.packages[1],name:'STOCK-1.0.5.12'}]}])assert.throws(()=>m.releasePackages(broken),/release_packages_invalid/);
 const tail='Strix OS 1.0.5.12, Strix OS 1.0.6.11; target Strix OS 1.0.6.11';
 const addon=r=>Buffer.from('x\0'+m.releaseMarker(r)+tail+m.packageMarker(c39.packages[1])+tail+'\0y');
 assert.ok(m.validateReleaseAddon(addon(c39),c39));
 assert.throws(()=>m.validateReleaseAddon(Buffer.from('x\0'+m.releaseMarker(c39)+tail+'\0y'),c39),/addon_release_mismatch/);
 assert.throws(()=>m.validateReleaseAddon(Buffer.from('x\0'+m.releaseMarker(c39)+tail+m.packageMarker({...c39.packages[1],zipSHA256:'0'.repeat(64)})+tail+'\0y'),c39),/addon_release_mismatch/);
 const other={...c39,release:'c40'};
 assert.throws(()=>m.validateReleaseAddon(addon(other),c39),/addon_release_mismatch/);
 assert.throws(()=>m.validateReleaseAddon(addon({...c39,zipSHA256:'0'.repeat(64)}),c39),/addon_release_mismatch/);
 assert.throws(()=>m.validateReleaseAddon(Buffer.from('ota release=c21; firmware=TMG12; zip='+c39.zipSHA256),c39),/addon_release_mismatch/);
 assert.throws(()=>m.validateResearchPair(['_TIOMenuLayoutController','OBJC_CLASS_$_TIORoadMap'].join(' '),'TMG26',Buffer.alloc(c39.zipBytes),c39),/navs3_firmware_identity_mismatch/);
 const base={app:'/a/Runner.app',addon:'/a/x.dylib',profile:'/a/p',out:'/a/new-out-'+Date.now(),identity:'a'.repeat(40),device:'device-1234',bundle:'com.rayneo.venus.pub',firmware:'/a/f.zip','stock-firmware':'/a/s.zip'};
 assert.throws(()=>m.validateOptions({...base,release:'c39'}),/host_required/);
 assert.throws(()=>m.validateOptions({...base,host:'ios1021-download',firmware:undefined,release:'c39'}),/release_requires_full_host/);
 assert.throws(()=>m.validateOptions({...base,host:'ios1021-download',firmware:undefined,'stock-firmware':'/a/s.zip'}),/download_only_host_takes_no_firmware_or_product/);
 m.validateOptions({...base,host:'ios1021',release:'c39'});assert.throws(()=>m.validateOptions({...base,host:'ios1021'}),/^Error: release_required$/);
 assert.throws(()=>m.validateOptions({...base,host:'ios1021',release:'c99'}),/unknown_release/);
});

// C20: the full 1.0.21/1 host (ios1021). The same pinned input as the download-only C19 row, the route patch at the
// 1.0.21 offsets with a pinned output, its own markers, and only a release whose releases.json hosts list 1021-full.
test('full 1.0.21 profile: the C19 pins, its own route profile and markers, and a release built for it',async()=>{
 const f=HOST_PROFILES.ios1021,d=HOST_PROFILES['ios1021-download'];
 for(const k of ['version','build','uuid','hostError','sourceIPASHA256'])assert.equal(f[k],d[k],k);
 assert.deepEqual(f.acceptedPairs,d.acceptedPairs);assert.deepEqual(f.frameworks,d.frameworks);
 assert.equal(f.routePatch,true);assert.equal(f.routeProfile,'ios1021');assert.equal(f.firmware,true);assert.equal(f.stripStaleSignature,true);assert.equal(f.noProduct,true);
 assert.equal(f.hostProfileMarker,'ios1021');assert.equal(f.packagingRevision,'APP1021-OTA-FULL-01');assert.equal(f.fullHost,'1021-full');assert.equal(f.runtimeMarker,undefined);
 const otaHost=fs.readFileSync(new URL('./OTAHost.h',import.meta.url),'utf8');
 assert.equal(f.routingMarker,undefined);assert.doesNotMatch(otaHost,/ROUTING_MARKER/);
 assert.match(fs.readFileSync(new URL('./HostCompatibility.h',import.meta.url),'utf8'),/#define TIO_HOST_PROFILE_1021_FULL @"ios1021"/);
 const r=routeProfile('ios1021');
 assert.deepEqual([...r.offsets],d.routes.map(([,o])=>o));assert.deepEqual([...r.inputs],[d.acceptedPairs[0][1]]);
 assert.equal(r.outputSHA,'cd8be91e82bdbc1c98b5dda4fa0d358b91a2187ea4571200760fac0c53cb7852');assert.equal(r.host,'1.0.21');assert.equal(r.build,1);
 // Two route profiles and one offset table in three places: patch-route.mjs, OTAHost.h and the download-only row (1.0.21).
 assert.deepEqual(Object.keys(ROUTE_PROFILES),['ios1021','ios1037']);
 const r37=routeProfile('ios1037');assert.equal(r37.host,'1.0.37');assert.equal(r37.build,557);assert.deepEqual([...r37.offsets],[52951584,43249952]);
 assert.deepEqual([...r37.inputs],['cd750c209a96628bbc4cadf5cc8914dfc06c2c2568a450bb27eee68aadb2c0b7']);assert.equal(r37.outputSHA,'ddec9f063c621b56cbb36188f74dfe6b36cb763d42aa8ce03be3bcf13904986a');
 for(const [name,want] of Object.entries(ROUTE_PROFILES)){const m=otaHost.match(new RegExp(`if\\(\\[profile isEqual:@"${name}"\\]\\)return @\\[@(\\d+),@(\\d+)\\];`));assert.ok(m,name);assert.deepEqual([+m[1],+m[2]],[...want.offsets]);}
 for(const bad of ['ios107','ios1011','ios1021-download','ios1037-download','ios1036','IOS1021','','__proto__',undefined])assert.throws(()=>routeProfile(bad),/Unknown route profile/,String(bad));
 // Releases: a release on 1.0.6.11 lists 1021-full only. It is accepted on ios1021 by its name and refused on the
 // download-only host. C40 and C41 list 1037-full only and are refused on both 1.0.21 hosts.
 const m=await import('./package.mjs');
 assert.deepEqual(m.RELEASE_HOST_NAMES,{ios1021:'1021-full',ios1037:'1037-full'});
 assert.throws(()=>m.releaseHosts(),/^Error: release_required$/);assert.deepEqual(m.releaseHosts('c39'),['1021-full']);assert.deepEqual(m.releaseHosts('c40'),['1037-full']);assert.deepEqual(m.releaseHosts('c41'),['1037-full']);
 for(const bad of ['c99','c20','c21','__proto__','',' default','default'])assert.throws(()=>m.releaseHosts(bad),/unknown_release/);
 const base={app:'/a/Runner.app',addon:'/a/x.dylib',profile:'/a/p',out:'/a/new-out-1021-'+Date.now(),identity:'a'.repeat(40),device:'device-1234',bundle:'com.rayneo.venus.pub',firmware:'/a/f.zip','stock-firmware':'/a/s.zip',host:'ios1021',release:'c39'};
 m.validateOptions(base);assert.throws(()=>m.validateOptions({...base,release:undefined}),/^Error: release_required$/);
 assert.throws(()=>m.validateOptions({...base,release:'c40'}),/^Error: release_not_built_for_host$/);assert.throws(()=>m.validateOptions({...base,release:'c41'}),/^Error: release_not_built_for_host$/);
m.validateOptions({...base,'experimental-ota':'TMG26'});
 assert.throws(()=>m.validateOptions({...base,'experimental-ota':'TMG12'}),/only_exact_tmg26_supported/);
 for(const n of ['c16','c17','c18','c20','c21','c99'])assert.throws(()=>m.validateOptions({...base,release:n}),/unknown_release/,n);
 assert.throws(()=>m.validateOptions({...base,product:'iPhone17,1'}),/full_host_takes_no_product/);
 assert.throws(()=>m.validateOptions({...base,firmware:undefined}),/exact_host_and_firmware_resource_required/);
 const releases=JSON.parse(fs.readFileSync(new URL('./releases.json',import.meta.url),'utf8')).releases;
 assert.deepEqual(Object.entries(releases).filter(([,r])=>r.stockBase!=='1.0.6.11').map(([n,r])=>[n,r.stockBase,r.hosts]),[['c40','1.0.7.22',['1037-full']],['c41','1.0.7.22',['1037-full']]]);
 for(const [n,spec] of Object.entries(releases).filter(([,r])=>r.stockBase==='1.0.6.11')){
  assert.deepEqual(spec.hosts,['1021-full'],n);m.validateOptions({...base,release:n});
  assert.throws(()=>m.validateOptions({...base,host:'ios1021-download',firmware:undefined,release:n}),/release_requires_full_host/,n);
  for(const removed of ['ios1011','ios107'])assert.throws(()=>m.validateOptions({...base,host:removed,release:n}),/unknown_host_profile/,n);
 }
});
// C40: the full 1.0.37 host and its stock-only release. Which form a release has is decided by its entry (stock 1.0.7.22), never
// by a TMG package or a ZIP that is missing.
test('full 1.0.37 profile and the stock-only release C40: RayNeo\'s own ZIP, no TMG ZIP',async()=>{
 const m=await import('./package.mjs'),f=HOST_PROFILES.ios1037,old=HOST_PROFILES.ios1021,r=routeProfile('ios1037');
 assert.deepEqual([f.version,f.build,f.uuid,f.hostError],['1.0.37','557','539482cdeb3c3a17b4f2620f527df8a0','requires_original_ios1037_557']);
 assert.deepEqual([...r.inputs],[f.acceptedPairs[0][1]]);assert.equal(f.acceptedPairs.length,1);assert.equal(f.routeProfile,'ios1037');
 for(const k of ['routePatch','firmware','stripStaleSignature','noProduct'])assert.equal(f[k],old[k],k);
 assert.deepEqual([f.hostProfileMarker,f.fullHost,f.packagingRevision,f.runtimeMarker],['ios1037','1037-full','APP1037-STOCK-FLASH-01',undefined]);
 assert.match(fs.readFileSync(new URL('./HostCompatibility.h',import.meta.url),'utf8'),/#define TIO_HOST_PROFILE_1037_FULL @"ios1037"/);
 const c40=m.releasePins('c40'),c39=m.releasePins('c39');
 assert.equal(m.stockOnlyRelease(c40),true);assert.equal(m.stockOnlyRelease(c39),false);assert.equal(m.stockOnlyRelease(undefined),false);
 assert.deepEqual(m.releasePackages(c40).map(e=>[e.name,e.kind,e.resource,e.zipBytes,e.zipSHA256]),[['STOCK-1.0.7.22','STOCK','TurboStockFirmware.zip',10720077,'2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b']]);
 assert.deepEqual([c40.name,c40.stockBase,c40.otaVersion,c40.folder,c40.hosts],['STOCK-1.0.7.22','1.0.7.22','Strix OS 1.0.7.22','Strix_OS_1.0.7.22',['1037-full']]);
 assert.deepEqual(c40.acceptOsVersions,['Strix OS 1.0.6.11']);assert.equal(m.stockPackage(c40),m.releasePackages(c40)[0]);
 // Neither form passes as the other: C39 without its TMG package, C39's base on C40's package, a second package or a TMG build in C40.
 const only=c40.packages[0],tmg=c39.packages[0],stock11=c39.packages[1];
 for(const [why,bad] of Object.entries({
  'C39 without its TMG package':{...c39,packages:[stock11]},
  'the same with the stock package at the top level':{...c39,name:stock11.name,zipSHA256:stock11.zipSHA256,zipBytes:stock11.zipBytes,packages:[stock11]},
  'C40 on the old base':{...c40,stockBase:'1.0.6.11'},
  'C40 with no package':{...c40,packages:[]},
  'C40 with two packages':{...c40,packages:[only,only]},
  'C40 with a TMG build first':{...c40,packages:[tmg,only]},
  'C40 with a TMG build alone':{...c40,name:tmg.name,zipSHA256:tmg.zipSHA256,zipBytes:tmg.zipBytes,packages:[tmg]},
  'C40 with the other stock base':{...c40,name:'STOCK-1.0.6.11',packages:[{...only,name:'STOCK-1.0.6.11'}]},
  'C40 under the TMG resource name':{...c40,packages:[{...only,resource:'TurboWeReadCandidate.zip'}]},
  'C40 with another ZIP at the top level':{...c40,zipSHA256:'0'.repeat(64)}}))assert.throws(()=>m.releasePackages(bad),/release_packages_invalid/,why);
 // Options: the stock ZIP alone for C40; a TMG ZIP beside it, or no stock ZIP, is refused; each release only on its own host.
 const base={app:'/a/Runner.app',addon:'/a/x.dylib',profile:'/a/p',out:'/a/new-out-1037-'+Date.now(),identity:'a'.repeat(40),device:'device-1234',bundle:'com.rayneo.venus.pub','stock-firmware':'/a/s.zip',host:'ios1037',release:'c40'};
 m.validateOptions(base);
 assert.throws(()=>m.validateOptions({...base,firmware:'/a/f.zip'}),/^Error: stock_only_release_takes_no_tmg_firmware$/);
 for(const stock of [undefined,'s.zip'])assert.throws(()=>m.validateOptions({...base,'stock-firmware':stock}),/^Error: stock_firmware_resource_required$/);
 assert.throws(()=>m.validateOptions({...base,release:'c39',firmware:'/a/f.zip'}),/^Error: release_not_built_for_host$/);
 assert.throws(()=>m.validateOptions({...base,host:'ios1021'}),/^Error: release_not_built_for_host$/);
 assert.throws(()=>m.validateOptions({...base,release:undefined}),/^Error: release_required$/);
 assert.throws(()=>m.validateOptions({...base,product:'iPhone17,1'}),/^Error: full_host_takes_no_product$/);
 // A normal release whose TMG ZIP is missing stops; it doesn't turn into a stock-only one.
 assert.throws(()=>m.validateOptions({...base,host:'ios1021',release:'c39'}),/^Error: exact_host_and_firmware_resource_required$/);
 // The addon names C40 and its one package; C39's addon, or one that carries both, is refused.
 const tail='Strix OS 1.0.6.11; target Strix OS 1.0.7.22',mark=p=>'x\0'+m.releaseMarker(p)+tail+'\0y';
 assert.ok(m.validateReleaseAddon(Buffer.from(mark(c40)),c40));assert.ok(m.releaseMarker(c40).startsWith('ota release=c40; firmware=STOCK-1.0.7.22; zip=2f040d67'));
 assert.throws(()=>m.validateReleaseAddon(Buffer.from(mark(c39)),c40),/addon_release_mismatch/);assert.throws(()=>m.validateReleaseAddon(Buffer.from(mark(c40)+mark(c39)),c40),/addon_release_mismatch/);
 const symbols='_TIOMenuLayoutController OBJC_CLASS_$_TIORoadMap';
 assert.throws(()=>m.validateResearchPair(symbols,c40.name,Buffer.alloc(c40.zipBytes),c40),/navs3_firmware_identity_mismatch/);assert.throws(()=>m.validateStockPackage(Buffer.alloc(only.zipBytes),c40),/stock_firmware_identity_mismatch/);
 // The same gate in the addon as on ios1021, and the package says in both languages what it holds and that it is no way back.
 const names=[...m.DOWNLOAD_ONLY_GUARD_SYMBOLS,...m.FULL_HOST_GUARD_SYMBOLS].map(n=>'0000000000000000 T '+n);
 const addon=Buffer.from(m.DOWNLOAD_ONLY_GUARD_MARKER+'\0'+m.FULL_HOST_GUARD_MARKER);assert.ok(m.validateFullHostAddon('ios1021',names.join('\n'),addon));
 assert.throws(()=>m.validateFullHostAddon('ios1037',names.join('\n'),addon),/^Error: wire_log_required$/);assert.throws(()=>m.validateFullHostAddon('ios1037',names.join('\n')+'\n0000000000000000 T _TIOWireLogStartLater',addon),/wire_log_required/);
 const recorder=names.join('\n')+'\n0000000000000000 T _TIOWireLogStart';assert.ok(m.validateFullHostAddon('ios1037',recorder,addon));
 for(let i=0;i<names.length;i++)assert.throws(()=>m.validateFullHostAddon('ios1037',names.filter((_,j)=>j!==i).join('\n'),addon),/guard_missing/,names[i]);
 assert.match(m.STOCK_ONLY_NOTE.en,/only RayNeo's own firmware, Strix OS 1\.0\.7\.22\. It holds no TMG firmware, so it can't bring/);assert.match(m.STOCK_ONLY_NOTE.zh,/只带 RayNeo 原厂固件 Strix OS 1\.0\.7\.22，不带 TMG 固件，所以不能/);
 const s=fs.readFileSync(new URL('./package.mjs',import.meta.url),'utf8');
 assert.match(s,/const stockOnly=host\.firmware&&stockOnlyRelease\(release\);\n  if\(stockOnly&&firmware\)throw/);assert.match(s,/\.\.\.\(stockOnly\?\{stockOnly:true,contents:STOCK_ONLY_NOTE\}:\{\}\)/);
});
// C41: the same host and base as C40, with TMG27 first and RayNeo's own 1.0.7.22 second. The kind of the first package makes
// it a TMG release; a TMG build on 1.0.7.22 never comes without RayNeo's ZIP second.
test('the 1.0.37 release C41: TMG27 first, RayNeo\'s own 1.0.7.22 second',async()=>{
 const m=await import('./package.mjs'),c41=m.releasePins('c41'),c40=m.releasePins('c40'),c39=m.releasePins('c39');
 assert.equal(m.stockOnlyRelease(c41),false);
 assert.deepEqual(m.releasePackages(c41).map(e=>[e.name,e.kind,e.resource,e.zipBytes,e.zipSHA256]),[
  ['TMG27','TMG','TurboWeReadCandidate.zip',11104081,'2ab6d60e84c97d4ddc47d7fb12be660fb079a6a0032187cc7b2cfeefba04b602'],
  ['STOCK-1.0.7.22','STOCK','TurboStockFirmware.zip',10720077,'2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b']]);
 assert.deepEqual([c41.name,c41.stockBase,c41.otaVersion,c41.folder,c41.hosts],['TMG27','1.0.7.22','Strix OS 1.0.7.22','Strix_OS_1.0.7.22',['1037-full']]);
 // TMG27 only for glasses on 1.0.7.22; the stock package also for those on 1.0.6.11.
 assert.deepEqual([c41.acceptOsVersions,c41.acceptQueryCodes],[['Strix OS 1.0.7.22'],['01.00.07.0022']]);
 assert.equal(m.stockPackage(c41),m.releasePackages(c41)[1]);assert.deepEqual(m.stockPackage(c41).acceptOsVersions,['Strix OS 1.0.6.11','Strix OS 1.0.7.22']);
 const tmg27=c41.packages[0],stock22=c41.packages[1];
 for(const [why,bad] of Object.entries({
  'C41 with the TMG package alone':{...c41,packages:[tmg27]},
  'C41 with the stock package first':{...c41,packages:[stock22,tmg27]},
  'the same with the stock package at the top level':{...c41,name:stock22.name,zipSHA256:stock22.zipSHA256,zipBytes:stock22.zipBytes,packages:[stock22,tmg27]},
  'C41 with two TMG packages':{...c41,packages:[tmg27,tmg27]},
  'C41 with the stock package renamed':{...c41,packages:[tmg27,{...stock22,name:'STOCK-1.0.6.11'}]},
  'C41 with C39\'s stock package':{...c41,packages:[tmg27,c39.packages[1]]}}))assert.throws(()=>m.releasePackages(bad),/release_packages_invalid/,why);
 // Options: both ZIPs on ios1037; either missing is refused; never on the 1.0.21 host.
 const base={app:'/a/Runner.app',addon:'/a/x.dylib',profile:'/a/p',out:'/a/new-out-1037-c41-'+Date.now(),identity:'a'.repeat(40),device:'device-1234',bundle:'com.rayneo.venus.pub',firmware:'/a/f.zip','stock-firmware':'/a/s.zip',host:'ios1037',release:'c41'};
 m.validateOptions(base);m.validateOptions({...base,'experimental-ota':'TMG27'});
 for(const firmware of [undefined,'f.zip'])assert.throws(()=>m.validateOptions({...base,firmware}),/^Error: exact_host_and_firmware_resource_required$/);
 for(const stock of [undefined,'s.zip'])assert.throws(()=>m.validateOptions({...base,'stock-firmware':stock}),/^Error: stock_firmware_resource_required$/);
 assert.throws(()=>m.validateOptions({...base,host:'ios1021'}),/^Error: release_not_built_for_host$/);
 assert.throws(()=>m.validateOptions({...base,host:'ios1021-download',firmware:undefined,'stock-firmware':undefined}),/^Error: release_requires_full_host$/);
 assert.throws(()=>m.validateOptions({...base,product:'iPhone17,1'}),/^Error: full_host_takes_no_product$/);
 // The addon names C41 and both packages; without the stock package's marker, or with C40's beside it, it is refused.
 const tail='Strix OS 1.0.7.22; target Strix OS 1.0.7.22',addon=(...parts)=>Buffer.from('x\0'+parts.join(tail)+tail+'\0y');
 assert.ok(m.releaseMarker(c41).startsWith('ota release=c41; firmware=TMG27; zip=2ab6d60e'));
 assert.ok(m.validateReleaseAddon(addon(m.releaseMarker(c41),m.packageMarker(stock22)),c41));
 assert.throws(()=>m.validateReleaseAddon(addon(m.releaseMarker(c41)),c41),/addon_release_mismatch/);
 assert.throws(()=>m.validateReleaseAddon(addon(m.releaseMarker(c41),m.packageMarker(stock22),m.releaseMarker(c40)),c41),/addon_release_mismatch/);
 assert.throws(()=>m.validateReleaseAddon(addon(m.releaseMarker(c40)),c41),/addon_release_mismatch/);
 assert.throws(()=>m.validateReleaseAddon(addon(m.releaseMarker(c41),m.packageMarker(stock22)),c40),/addon_release_mismatch/);
 assert.throws(()=>m.validateResearchPair('_TIOMenuLayoutController OBJC_CLASS_$_TIORoadMap',c41.name,Buffer.alloc(c41.zipBytes),c41),/navs3_firmware_identity_mismatch/);
 assert.throws(()=>m.validateStockPackage(Buffer.alloc(stock22.zipBytes),c41),/stock_firmware_identity_mismatch/);
});
// The finished app holds exactly the release's firmware ZIPs, found by what is in them: C40 one, C39 and C41 two.
test('the finished app holds one firmware ZIP for C40 and two for C39 and C41, under any name and in any folder',async()=>{
 const m=await import('./package.mjs'),dir=fs.mkdtempSync(path.join(os.tmpdir(),'one-firmware-')),app=path.join(dir,'Runner.app'),deep=path.join(app,'Frameworks/A.framework');
 const zip=t=>Buffer.from('PK\x03\x04 made-up '+t+' OtaFileInfo.json','latin1'),stock=zip('stock'),tmg=zip('tmg'),put=(n,b)=>fs.writeFileSync(path.join(app,n),b);
 const like=(p,...bytes)=>{const packages=p.packages.map((e,i)=>({...e,zipBytes:bytes[i].length,zipSHA256:sha256(bytes[i])}));return {...p,zipBytes:packages[0].zipBytes,zipSHA256:packages[0].zipSHA256,packages};};
 const c40=like(m.releasePins('c40'),stock),c39=like(m.releasePins('c39'),tmg,stock),c41=like(m.releasePins('c41'),tmg,stock),no=p=>assert.throws(()=>m.validateBundledFirmware(app,p),/^Error: bundled_firmware_is_not_the_release$/);
 try{
  fs.mkdirSync(deep,{recursive:true});put('res.zip',Buffer.from('PK\x03\x04 a map ZIP of RayNeo','latin1'));put('notes.txt','OtaFileInfo.json');
  no(c40);no(c41);put('TurboStockFirmware.zip',stock);assert.ok(m.validateBundledFirmware(app,c40));no(c39);no(c41);
  put('TurboWeReadCandidate.zip',tmg);assert.ok(m.validateBundledFirmware(app,c39));no(c40); // a TMG ZIP beside it
  assert.ok(m.validateBundledFirmware(app,c41));fs.rmSync(path.join(app,'TurboStockFirmware.zip'));no(c41);put('TurboStockFirmware.zip',stock); // C41 needs both
  fs.rmSync(path.join(app,'TurboWeReadCandidate.zip'));
  for(const n of ['other.zip','picture.png','Frameworks/A.framework/x']){put(n,tmg);no(c40);put(n,stock);no(c40);fs.rmSync(path.join(app,n));} // hidden, or the same ZIP twice
  put('TurboStockFirmware.zip',tmg);no(c40);fs.renameSync(path.join(app,'TurboStockFirmware.zip'),path.join(app,'TurboWeReadCandidate.zip'));put('TurboWeReadCandidate.zip',stock);no(c40);
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
 const s=fs.readFileSync(new URL('./package.mjs',import.meta.url),'utf8'),at=s.indexOf('  if(host.fullHost)validateBundledFirmware(app,release);');
 assert.ok(at>s.indexOf('path.join(app,STOCK_RESOURCE),stockFirmware')&&at<s.indexOf("run('codesign'")); // after the last ZIP, before signing
 // C40's report says what was done and what the owner chose, and nothing about an approval to install; C39's keeps its sentence.
 assert.match(s,/sourceNote:stockOnly\?'[^'`]*App\.framework is patched and the app re-signed\. The owner chose a flasher based on RayNeo AI 1\.0\.37 on 2026-12-14 \("use \.37 flasher"\), in answer to a question that described it as our re-signed 1\.0\.37 build\.':`[^`]*The owner approved patching App\.framework and re-signing it for the full \$\{host\.version\} build\.`/);
});
// The script itself, stopped by its own checks long before a build: an empty inputs folder and made-up settings.
test('turbo-package.sh: which ZIP a release needs comes from its entry; a missing one stops the run',()=>{
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'package-entry-')),script=path.join(packageTestDirectory,'../scripts/turbo-package.sh');
 fs.writeFileSync(path.join(dir,'package.env'),'TURBO_PROFILE=/none\nTURBO_SIGN_ID=none\nTURBO_DEVICE=none\nTURBO_APP1021=/none\n');
 const logs=path.join(dir,'tmp');fs.mkdirSync(logs);
 const run=(args,env={})=>{const {TURBO_APP1037,...rest}=process.env;return spawnSync('bash',[script,...args,'entry-test'],{encoding:'utf8',env:{...rest,TURBO_INPUTS:dir,TMPDIR:logs,...env}});};
 const put=(from,to)=>{fs.mkdirSync(path.dirname(path.join(dir,to)),{recursive:true});fs.copyFileSync(from,path.join(dir,to));};
 const app={TURBO_APP1037:'/none'};
 try{
  // C39 with its TMG ZIP missing stops, also when its stock ZIP is there, and also under its old command without --release.
  if(process.env.TIO_TEST_STOCK_ZIP)put(process.env.TIO_TEST_STOCK_ZIP,'tmg12-emu/stock/Strix-OS-1.0.6.11-members-canonical.zip');
  for(const args of [['--host','1021-full','--release','c39'],['--host','1021-full'],['--host','1021-full','--wire-log']]){const r=run([...args,'--build-only']);assert.equal(r.status,1,args.join(' ')+r.stderr);assert.match(r.stderr,/PACKAGE FAIL: no checked ZIP for release c39\n/);}
  let r=run(['--host','1037-full','--wire-log','--release','c40','--build-only'],app);assert.equal(r.status,1);assert.match(r.stderr,/PACKAGE FAIL: no checked ZIP for release c40\n/);
  // C41 stops at its TMG ZIP; with two releases for 1037-full, a run that names none stops before any ZIP.
  r=run(['--host','1037-full','--wire-log','--release','c41','--build-only'],app);assert.equal(r.status,1);assert.match(r.stderr,/PACKAGE FAIL: no checked ZIP for release c41\n/);
  r=run(['--host','1037-full','--wire-log','--build-only'],app);assert.equal(r.status,2);assert.match(r.stderr,/PACKAGE FAIL: no single release to build for this host; pass --release cN/);
  // A ZIP of the right name with other bytes is no ZIP.
  put(script,'stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip');r=run(['--host','1037-full','--wire-log','--release','c40','--build-only'],app);assert.equal(r.status,1);assert.match(r.stderr,/does not match its pin[^\n]*\nPACKAGE FAIL: no checked ZIP for release c40\n/);
  // Each release only on its own host; the recorder only with the wire log; 1.0.37 only with its app; 1037 alone isn't packaged.
  for(const [args,env,want] of [[['--host','1037-full','--wire-log','--release','c39'],app,/release c39 is not built for --host 1037-full/],[['--host','1021-full','--release','c40'],{},/release c40 is not built for --host 1021-full/],[['--host','1021-full','--release','c41'],{},/release c41 is not built for --host 1021-full/],
   [['--host','1037-full'],app,/--host 1037-full is the recorder: add --wire-log/],[['--host','1037'],app,/--host 1037 \(download-only\) is not packaged/],[['--host','1021','--release','c40'],{},/--release needs --host 1021-full or 1037-full/]]){
   r=run([...args,'--build-only'],env);assert.equal(r.status,2,args.join(' ')+r.stderr);assert.match(r.stderr,want);}
  r=run(['--host','1037-full','--wire-log','--build-only']);assert.equal(r.status,1);assert.match(r.stderr,/package\.env must set TURBO_APP1037/);
  const kept=fs.readdirSync(logs);assert.ok(kept.length>0&&kept.every(n=>n.startsWith('turbo-package-entry-test.')),kept.join());
  assert.deepEqual(kept.flatMap(n=>fs.readdirSync(path.join(logs,n))).filter(n=>n!=='harness-report.json'),[]); // nothing was built
  assert.ok(!fs.existsSync(path.join(dir,'package-logs')));
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
// Where a package run writes: the script itself in a made-up repo and inputs folder. The build, package.mjs, nm, unzip, the Xcode tools and
// codesign are stand-ins; the codesign one only notes its calls, so nothing is signed. STAND_IN_FAIL names the step that goes wrong; the
// python3 and rm stand-ins run the real tool and add what another process or a second signal does at that moment.
test('turbo-package.sh: one output folder, replaced only by a package that passed; --out takes a new path; --build-only leaves nothing',()=>{
 const root=fs.mkdtempSync(path.join(os.tmpdir(),'package-output-')),at=(...p)=>path.join(root,...p),inputs=at('inputs'),tmp=at('tmp'),calls=at('codesign-calls');
 const put=(p,text,mode=0o644)=>{fs.mkdirSync(path.dirname(at(p)),{recursive:true});fs.writeFileSync(at(p),text);fs.chmodSync(at(p),mode);};
 const names=d=>fs.readdirSync(d).sort(),ipa=d=>fs.readFileSync(path.join(d,'TurboIO-local-only.ipa'),'utf8');
 for(const f of ['turbo-package.sh','wirelog-absent.sh'])put('repo/scripts/'+f,fs.readFileSync(path.join(packageTestDirectory,'../scripts',f)));
 fs.mkdirSync(at('repo/ios-addon'));fs.copyFileSync(path.join(packageTestDirectory,'releases.json'),at('repo/ios-addon/releases.json'));
 put('repo/ios-addon/build.sh',`mkdir -p "$(dirname "$0")/build/mapkit"\nprintf '%s\\n' 'ota release='"$TIO_RELEASE"'; ' '${packaging.DOWNLOAD_ONLY_GUARD_MARKER}' >"$(dirname "$0")/build/mapkit/TurboIOPrivateAddon.dylib"\n`);
 put('repo/ios-addon/package.mjs',`import fs from 'node:fs';import {createHash} from 'node:crypto';
const out=process.argv[process.argv.indexOf('--out')+1],ipa=process.env.STAND_IN_IPA,fail=process.env.STAND_IN_FAIL;
fs.mkdirSync(out);fs.mkdirSync(out+'/Payload/Runner.app',{recursive:true});
fs.writeFileSync(out+'/Payload/Runner.app/Info.plist','<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>TIOHostProfile</key><string>ios1021-download</string></dict></plist>');
if(fail==='package')process.exit(1);if(fail==='link'){const fixed=process.env.TURBO_INPUTS+'/package';fs.renameSync(fixed,fixed+'-moved');fs.symlinkSync(fixed+'-moved',fixed);}if(fail==='signal')process.kill(process.ppid,'SIGTERM');
fs.writeFileSync(out+'/signing-entitlements.plist','x');fs.writeFileSync(out+'/TurboIO-local-only.ipa',ipa);
fs.writeFileSync(out+'/report.json',JSON.stringify({status:'SIGNED_NOT_DEVICE_ACCEPTED',hostProfile:'ios1021-download',flashAuthorized:false,firmwareBundled:false,routePatched:false,experimentalOTA:false,ipaSHA256:fail==='report'?'0':createHash('sha256').update(ipa).digest('hex')}));
`);
 put('bin/nm',`#!/bin/bash\nprintf '0 T %s\\n' ${packaging.DOWNLOAD_ONLY_GUARD_SYMBOLS.join(' ')}\n`,0o755);
 put('bin/codesign',`#!/bin/bash\necho "$1" >>'${calls}'\n[[ "$STAND_IN_FAIL $1" != 'codesign --verify' ]]\n`,0o755);
 put('bin/unzip','#!/bin/bash\n[[ $STAND_IN_FAIL != unzip ]]\n',0o755);
 put('bin/rm',`#!/bin/bash\n[[ "$STAND_IN_FAIL $*" != 'signal '*.unfinished.* ]] || kill -TERM $PPID $$\nexec /bin/rm "$@"\n`,0o755);
 put('bin/python3',`#!/bin/bash
export PATH=\${PATH#*:}
[[ "$1 $2" == '-I -' ]] || exec python3 "$@"   # the move: -I - <new> <final> ...
[[ $STAND_IN_FAIL != late ]] || { mkdir "$4"; echo mine >"$4/notes.txt"; }
python3 "$@" || exit 1
[[ $STAND_IN_FAIL != overlap ]] || { echo other >"$4/logs/report.log"; echo other >"$4/logs/harness-report.json"; }
`,0o755);
 for(const tool of ['xcodebuild','xcrun'])put('bin/'+tool,'#!/bin/bash\n',0o755);
 put('inputs/profile','');fs.mkdirSync(at('inputs/Runner.app'));fs.mkdirSync(tmp);
 put('inputs/package.env',`TURBO_PROFILE='${inputs}/profile'\nTURBO_SIGN_ID=none\nTURBO_DEVICE=none\nTURBO_APP1021='${inputs}/Runner.app'\n`);
 const start=names(inputs),fixed=path.join(inputs,'package');
 const run=(ipa,args=[],fail='')=>{fs.rmSync(calls,{force:true});return spawnSync('/bin/bash',[at('repo/scripts/turbo-package.sh'),'--host','1021',...args,'out-test'],{encoding:'utf8',cwd:root,env:{...process.env,PATH:at('bin')+':'+process.env.PATH,TURBO_INPUTS:inputs,TMPDIR:tmp+'/',STAND_IN_IPA:ipa,STAND_IN_FAIL:fail}});};
 const failed=(r,want,code=1)=>{ // a failed run names its kept logs by their full path
  assert.equal(r.status,code,r.stderr);assert.match(r.stderr,want);const dir=r.stderr.match(/^logs: (\/.*)$/m)[1];
  assert.equal(path.dirname(dir),tmp);const report=JSON.parse(fs.readFileSync(path.join(dir,'harness-report.json')));assert.equal(report.status,'FAIL');assert.equal(report.output,'');
  fs.rmSync(dir,{recursive:true});assert.deepEqual(names(tmp),[]);};
 try{
  // --build-only: no log, no package, no codesign call; it takes no --out.
  let r=run('',['--build-only']);assert.equal(r.status,0,r.stderr);assert.match(r.stdout,/^built \S+\/build\/mapkit\/TurboIOPrivateAddon\.dylib \(/);assert.deepEqual(names(tmp),[]);assert.deepEqual(names(inputs),start);assert.ok(!fs.existsSync(calls));
  assert.equal(run('',['--build-only','--out',at('other')]).status,2);assert.ok(!fs.existsSync(at('other')));assert.deepEqual(names(tmp),[]);
  // Two runs, one folder: the second package stands in it, without Payload, and nothing is left next to it.
  for(const text of ['one','two']){
   r=run(text);assert.equal(r.status,0,r.stderr);assert.equal(r.stdout.split('\n')[0],fixed);assert.equal(ipa(fixed),text);
   assert.deepEqual(names(fixed),['TurboIO-local-only.ipa','logs','report.json','signing-entitlements.plist']);
   assert.deepEqual(names(inputs),[...start,'baseline','package'].sort());assert.deepEqual(names(tmp),[]);
   const logs=names(path.join(fixed,'logs'));assert.ok(logs.includes('report.log')&&logs.includes('addon-flags.txt')&&!logs.includes('addon'),logs.join());
   const report=JSON.parse(fs.readFileSync(path.join(fixed,'logs/harness-report.json')));assert.equal(report.status,'PASS');assert.equal(report.output,fixed);assert.equal(report.label,'out-test');assert.ok(report.stages.length>5);
  }
  // A run that fails, early or at the last check, or is stopped, leaves the old package and removes its own folder.
  const before=names(inputs);
  for(const step of ['package','codesign','unzip','report']){failed(run('three',[],step),new RegExp('PACKAGE FAIL: '+step+' '));assert.equal(ipa(fixed),'two');assert.deepEqual(names(inputs),before);}
  failed(run('three',[],'signal'),/^logs: /,143);assert.equal(ipa(fixed),'two');assert.deepEqual(names(inputs),before);
  // The fixed folder is checked again before the move: here it became a link during the run.
  failed(run('three',[],'link'),/is not a package folder of this script/);assert.ok(fs.lstatSync(fixed).isSymbolicLink());assert.equal(ipa(fixed+'-moved'),'two');
  fs.unlinkSync(fixed);fs.renameSync(fixed+'-moved',fixed);
  // Another run that takes the folder over right after the move: this run prints its own digest and writes nothing more into the folder.
  r=run('two',[],'overlap');assert.equal(r.status,0,r.stderr);assert.ok(r.stdout.includes('\nipaSHA256 '+createHash('sha256').update('two').digest('hex')+'\n'),r.stdout);
  assert.equal(fs.readFileSync(path.join(fixed,'logs/harness-report.json'),'utf8'),'other\n');
  // --out: a new path gets the package and the fixed folder stays; a path that exists is refused before codesign runs.
  r=run('three',['--out','other']);assert.equal(r.status,0,r.stderr);assert.equal(r.stdout.split('\n')[0],fs.realpathSync(root)+'/other');assert.equal(ipa(at('other')),'three');assert.equal(ipa(fixed),'two');
  fs.mkdirSync(at('empty'));fs.symlinkSync(at('nowhere'),at('link'));fs.writeFileSync(at('file'),'');
  for(const taken of ['other','empty','empty/','link','file']){failed(run('four',['--out',at(taken)]),/PACKAGE FAIL: output already exists\n/);assert.ok(!fs.existsSync(calls),taken);}
  // A path that is taken only just before the move is refused too, and so is one inside the fixed folder, which the next run would replace.
  failed(run('four',['--out',at('late')],'late'),/PACKAGE FAIL: cannot move the package to /);assert.deepEqual(names(at('late')),['notes.txt']);fs.rmSync(at('late'),{recursive:true});
  for(const inside of ['mine','logs/mine']){failed(run('four',['--out',path.join(fixed,inside)]),/PACKAGE FAIL: --out is inside /);assert.ok(!fs.existsSync(calls),inside);}
  failed(run('four',['--out',at('nowhere/x')]),/the folder that --out goes into does not exist/);
  assert.equal(ipa(at('other')),'three');assert.deepEqual(names(at('empty')),[]);assert.deepEqual(names(root),['bin','empty','file','inputs','link','other','repo','tmp']);
  // The fixed folder is replaced only when it is a real folder with a package in it.
  fs.renameSync(fixed,at('moved'));fs.symlinkSync(at('moved'),fixed);failed(run('four'),/is not a package folder of this script/);assert.ok(!fs.existsSync(calls));assert.equal(ipa(at('moved')),'two');
  fs.unlinkSync(fixed);
  for(const file of ['notes.txt','report.json','TurboIO-local-only.ipa']){
   fs.mkdirSync(fixed);fs.writeFileSync(path.join(fixed,file),'mine');failed(run('four'),/is not a package folder of this script/);assert.ok(!fs.existsSync(calls));assert.deepEqual(names(fixed),[file]);fs.rmSync(fixed,{recursive:true});}
 }finally{fs.rmSync(root,{recursive:true,force:true});}
});
// The check that turbo-package.sh makes on the signed IPA, cut out of the script and run on made-up packages: C39's two ZIPs, C40's one
// and C41's two pass, and any further firmware ZIP stops the run, whatever its name and wherever it is.
test('turbo-package.sh: one more firmware ZIP in the signed IPA stops the run',()=>{
 const text=fs.readFileSync(new URL('../scripts/turbo-package.sh',import.meta.url),'utf8'),head='run_logged report python3 - "$OUT" "$release" "$ED" "$full_profile" <<\'PY\'\n',at=text.indexOf(head);
 assert.ok(at>0);const check=text.slice(at+head.length,text.indexOf('\nPY\n',at)+1),dir=fs.mkdtempSync(path.join(os.tmpdir(),'ipa-check-'));let n=0;
 const zip=t=>Buffer.from('PK\x03\x04 made-up '+t+' OtaFileInfo.json','latin1'),stock=zip('stock'),tmg=zip('tmg'),other=zip('unknown');
 const pack=`import pathlib,plistlib,sys,zipfile
out=pathlib.Path(sys.argv[1]);app=out/'Payload/Runner.app';app.joinpath('Info.plist').write_bytes(plistlib.dumps({'TIOHostProfile':sys.argv[2]}))
with zipfile.ZipFile(out/'TurboIO-local-only.ipa','w') as z:
    for p in sorted(out.joinpath('Payload').rglob('*')): z.write(p,p.relative_to(out))
`;
 // tmg37: a TMG build first on ios1037 (C41); otherwise ios1037 is stock-only (C40). tmgAlone drops C41's stock package.
 const run=(profile,files,report={},tmg37=false,tmgAlone=false)=>{
  const out=path.join(dir,String(n++)),only=profile==='ios1037'&&!tmg37,app=path.join(out,'Payload/Runner.app');fs.mkdirSync(app,{recursive:true});
  for(const [name,bytes] of Object.entries(files)){fs.mkdirSync(path.dirname(path.join(app,name)),{recursive:true});fs.writeFileSync(path.join(app,name),bytes);}
  runFixtureCommand('python3',['-I','-c',pack,out,profile]);
  const base=profile==='ios1037'?'1.0.7.22':'1.0.6.11',entry=(name,kind,resource,bytes)=>({name,kind,resource,zipBytes:bytes.length,zipSHA256:sha256(bytes)});
  const packages=only?[entry('STOCK-1.0.7.22','STOCK','TurboStockFirmware.zip',stock)]:[entry('TMG','TMG','TurboWeReadCandidate.zip',tmg),entry('STOCK-'+base,'STOCK','TurboStockFirmware.zip',stock)].slice(0,tmgAlone?1:2);
  fs.writeFileSync(path.join(out,'firmware-pins-x.json'),JSON.stringify({...packages[0],stockBase:base,packages}));
  fs.writeFileSync(path.join(out,'report.json'),JSON.stringify({status:'SIGNED_NOT_DEVICE_ACCEPTED',release:'x',hostProfile:profile,flashAuthorized:false,routePatched:true,firmwareBundled:true,firmwareSHA256:packages[0].zipSHA256,packages,postSigningRouteVerified:true,
   ipaSHA256:sha256(fs.readFileSync(path.join(out,'TurboIO-local-only.ipa'))),...(only?{stockOnly:true,contents:{en:'e',zh:'z'}}:{}),...report}));
  return spawnSync('python3',['-I','-c',check,out,'x',out,profile],{encoding:'utf8'});
 };
 try{
  const map=Buffer.from('PK\x03\x04 a map ZIP of RayNeo','latin1');
  for(const [profile,own,tmg37] of [['ios1037',{'TurboStockFirmware.zip':stock}],['ios1021',{'TurboWeReadCandidate.zip':tmg,'TurboStockFirmware.zip':stock}],['ios1037',{'TurboWeReadCandidate.zip':tmg,'TurboStockFirmware.zip':stock},true]]){
   const all={...own,'notes.txt':Buffer.from('OtaFileInfo.json'),'Frameworks/A.framework/map.zip':map},count=Object.keys(own).length;
   const good=run(profile,all,{},tmg37);assert.equal(good.status,0,good.stderr);assert.match(good.stdout,/^[0-9a-f]{64}\n$/);
   for(const name of ['other.zip','OTHER.ZIP','picture.png','Frameworks/A.framework/x','Frameworks/A.framework/other.zip'])for(const bytes of [other,stock]){
    const bad=run(profile,{...all,[name]:bytes},{},tmg37);assert.equal(bad.status,1,profile+' '+name);assert.match(bad.stderr,/^AssertionError: (other ZIPs in the app: |the signed IPA holds )/m,name);
    if(!/zip$/i.test(name)||name.includes('/'))assert.match(bad.stderr,new RegExp(`holds ${count+1} firmware ZIPs, not the ${count} of the release: .*${name.replaceAll('.','\\.')}`));}
   assert.match(run(profile,{...all,'map.zip':map},{},tmg37).stderr,/other ZIPs in the app: [^\n]*map\.zip/); // no ZIP of any kind beside them
   assert.equal(run(profile,{...all,'TurboStockFirmware.zip':other},{},tmg37).status,1);assert.equal(run(profile,all,{packages:[]},tmg37).status,1);
  }
  // On ios1037 a TMG build without RayNeo's ZIP second is refused.
  const alone=run('ios1037',{'TurboWeReadCandidate.zip':tmg},{},true,true);assert.equal(alone.status,1);assert.match(alone.stderr,/a TMG release on ios1037 must carry RayNeo's 1\.0\.7\.22 second/);
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
// Creating a to-do by voice is off by decision. Nothing compiles TodoRuntime.m for the host, so its source is read: the
// gate stands before everything the tool does, and nothing else names the stored switch, so nothing sets it.
test('the assistant cannot create a to-do: its gate comes first, and no file sets the switch',()=>{
 const dir=new URL('./',import.meta.url),src=f=>fs.readFileSync(new URL(f,dir),'utf8'),runtime=src('TodoRuntime.m');
 const at=runtime.indexOf('void TIOTodoCreateFromTool(');assert.ok(at>=0);
 assert.deepEqual(runtime.slice(at).split('\n').map(s=>s.trim()).filter(s=>!s.startsWith('//')).slice(0,3),[
  'void TIOTodoCreateFromTool(NSString *title,void (^completion)(NSDictionary *result)){',
  'if(!NSThread.isMainThread||!completion)return;',
  'if(!TIOTodoVoiceCreateAllowed([NSUserDefaults.standardUserDefaults objectForKey:TIOTodoVoiceCreateKey])){completion(@{@"status":@"not_ready"});return;}']);
 const naming=fs.readdirSync(dir).filter(f=>/\.(m|mm|c|h)$/.test(f)&&!/Tests\.m$/.test(f)&&/TIOTodoVoiceCreate(?!Allowed)/.test(src(f))).sort();
 assert.deepEqual(naming,['TodoProtocol.h','TodoProtocol.m','TodoRuntime.m']);
 for(const f of ['TodoProtocol.m','TodoRuntime.m'])assert.equal(src(f).split('TIOTodoVoiceCreateKey').length-1,1,f);
});
// Nothing compiles RemindersSource.m for the host, so the lines the tested files rely on are looked up in its source.
test('Reminders source: what the host tests cannot see',()=>{
 const source=fs.readFileSync(new URL('./RemindersSource.m',import.meta.url),'utf8');
 const once=s=>assert.equal(source.split(s).length-1,1,s);
 once('if(r.hasRecurrenceRules)d[@"occurrence"]=TIORemindersOccurrence(r.dueDateComponents);');   // which date a row is for
 // A read of every list takes them all, and marks those that are not chosen, but only while every chosen list is still there.
 once('NSArray<NSString *> *chosen=nil;');once('        if(everyList){\n');once('            if(picked.count==listIDs.count)chosen=listIDs;\n        }else{\n');
 once('if(chosen&&![chosen containsObject:r.calendar.calendarIdentifier?:@""])d[@"unchosen"]=@YES;');
 assert.equal(source.split('[rows addObject:Plain(r,chosen)];').length-1,2);
 once('if(!picked.count){dispatch_async(dispatch_get_main_queue(),^{done(listIDs.count?nil:@[]);});return;}');   // chosen lists that are gone are not an empty list
});
test('real addon build carries the full 1.0.21 host gate',t=>{
 const addon=path.join(packageTestDirectory,'build/mapkit/TurboIOPrivateAddon.dylib');if(!fs.existsSync(addon))return t.skip('build the embedded addon first');
 assert.ok(packaging.validateFull1021Addon(runFixtureCommand('/usr/bin/nm',['-g',addon],{encoding:'utf8',maxBuffer:64*1024*1024}),fs.readFileSync(addon)));
});
test('real 1.0.37 input: the inspected image; route patch profile ios1037 gives the pinned output; one byte off the pin is refused',t=>{
 const p=process.env.IOS1037_TEST_APP;if(!p)return t.skip('set IOS1037_TEST_APP');
 const r=fs.readFileSync(p+'/Runner'),a=fs.readFileSync(p+'/Frameworks/App.framework/App');
 const plist=JSON.parse(runFixtureCommand('plutil',['-convert','json','-o','-',p+'/Info.plist'],{encoding:'utf8'}));
 assert.equal(inspectedHost(plist,inspectMachO(r).uuid).profile,'ios1037-download');
 // The packager takes exactly this app as ios1037: its frameworks are checked too, and one changed byte is refused. There is
 // no download-only row, and no other host's row takes it.
 const frameworks=Object.fromEntries(Object.keys(HOST_PROFILES.ios1037.frameworks).map(n=>[n,fs.readFileSync(p+'/Frameworks/'+n)]));
 validateHost(plist,r,a,'ios1037',frameworks);assert.throws(()=>validateHost(plist,r,a,'ios1037'),/host_framework_identity_mismatch/);
 for(const part of ['runner','app']){const bad=Buffer.from(part==='runner'?r:a);bad[4096]^=1;assert.throws(()=>validateHost(plist,part==='runner'?bad:r,part==='app'?bad:a,'ios1037',frameworks),part);}
 for(const n of Object.keys(frameworks)){const bad=Buffer.from(frameworks[n]);bad[4096]^=1;assert.throws(()=>validateHost(plist,r,a,'ios1037',{...frameworks,[n]:bad}),/host_framework_identity_mismatch/,n);}
 assert.throws(()=>validateHost(plist,r,a,'ios1037-download'),/unknown_host_profile/);
 for(const name of ['ios1021','ios1021-download'])assert.throws(()=>validateHost(plist,r,a,name),/requires_original_ios1021_1/);
 const {output,report}=patch(a,'ios1037');
 assert.equal(sha256(output),routeProfile('ios1037').outputSHA);assert.equal(report.profile,'ios1037');assert.equal(report.host,'1.0.37');assert.equal(report.build,557);
 assert.deepEqual(report.changes.map(c=>c.offset),[52951584,43249952]);assert.equal(report.deviceIO,false);assert.equal(output.length,a.length);
 assert.ok(verifyRoute(output,'ios1037'));assert.throws(()=>verifyRoute(output,'ios1021'));assert.throws(()=>verifyRoute(a,'ios1037'));
 assert.throws(()=>patch(a,'ios1021'),/requires pinned 1\.0\.21\/1/);assert.throws(()=>patch(output,'ios1037'),/requires pinned 1\.0\.37\/557/);
 for(const at of [4096,52951584+3]){const near=Buffer.from(a);near[at]^=1;assert.throws(()=>patch(near,'ios1037'),/requires pinned 1\.0\.37\/557/,String(at));}
 let differing=0;for(let i=0;i<a.length;i++)if(a[i]!==output[i])differing++;assert.ok(differing>0&&differing<=report.changes.reduce((n,c)=>n+c.bytes,0));
});
test('real 1.0.21 input: route patch profile ios1021 gives the pinned output; one byte off the pin is refused',t=>{
 const p=process.env.IOS1021_TEST_APP;if(!p)return t.skip('set IOS1021_TEST_APP');
 const r=fs.readFileSync(p+'/Runner'),a=fs.readFileSync(p+'/Frameworks/App.framework/App');
 const frameworks={'RayneoNet.framework/RayneoNet':fs.readFileSync(p+'/Frameworks/RayneoNet.framework/RayneoNet'),'Flutter.framework/Flutter':fs.readFileSync(p+'/Frameworks/Flutter.framework/Flutter')};
 const plist=JSON.parse(runFixtureCommand('plutil',['-convert','json','-o','-',p+'/Info.plist'],{encoding:'utf8'}));
 validateHost(plist,r,a,'ios1021',frameworks);validateHost(plist,r,a,'ios1021-download',frameworks);
 assert.throws(()=>validateHost({...plist,TIOHostProfile:'ios1021'},r,a,'ios1021',frameworks),/requires_original_ios1021_1/);
 for(const removed of ['ios1011','ios107',undefined])assert.throws(()=>validateHost(plist,r,a,removed,frameworks),/unknown_host_profile/);
 const {output,report}=patch(a,'ios1021');
 assert.equal(sha256(output),routeProfile('ios1021').outputSHA);assert.equal(report.profile,'ios1021');assert.equal(report.host,'1.0.21');assert.equal(report.build,1);
 assert.deepEqual(report.changes.map(c=>c.offset),[46796656,37435136]);assert.equal(report.deviceIO,false);assert.equal(output.length,a.length);
 assert.ok(verifyRoute(output,'ios1021'));assert.throws(()=>verifyRoute(output,'ios1011'),/Unknown route profile/);assert.throws(()=>verifyRoute(output),/Unknown route profile/);assert.throws(()=>verifyRoute(a,'ios1021'));
 assert.throws(()=>patch(a,'ios1011'),/Unknown route profile/);assert.throws(()=>patch(a),/Unknown route profile/);assert.throws(()=>patch(output,'ios1021'),/requires pinned 1\.0\.21\/1/);assert.throws(()=>patch(a,'ios1021-download'));
 // One byte off the pinned input, anywhere (here far from both records, then inside one): refused before patching.
 for(const at of [4096,46796656+3]){const near=Buffer.from(a);near[at]^=1;assert.throws(()=>patch(near,'ios1021'),/requires pinned 1\.0\.21\/1/,String(at));}
 let differing=0;for(let i=0;i<a.length;i++)if(a[i]!==output[i])differing++;assert.ok(differing>0&&differing<=report.changes.reduce((n,c)=>n+c.bytes,0));
});
// The installer reading may be tapped only right before the install: step 1 says nothing of it, so nobody taps while RayNeo's own
// start is still being recorded.
test('the wizard asks for the installer reading on step 3 alone',()=>{
 const t=fs.readFileSync(new URL('./ExperimentalOTAUI.m',import.meta.url),'utf8'),body=(from,to)=>{const i=t.indexOf(from),n=t.indexOf(to,i);assert.ok(i>0&&n>i,from);return t.slice(i,n);};
 assert.doesNotMatch(body('- (NSArray<NSDictionary *> *)checkSectionsFor:','- (NSString *)keyAt:').replace(/- \(NSString \*\)[\s\S]*$/,''),/installer/);
 assert.match(body('- (NSArray<NSString *> *)installRows {','\n}\n'),/@"installer"/);
 assert.equal(t.split('[self configureInstaller:cell]').length,2);
 // Its button does what it says: Read starts a reading, Stop ends it. Step 3's Install row and its height go by the same text.
 assert.match(body('- (void)configureInstaller:','\n}\n'),/fixButton:TIOText\(tap==1\?@"ota\.installer\.button":@"flashDump\.stop"\) identifier:@"ota-fix-installer" tag:tap==1\?5:6\]/);
 assert.match(t,/else if \(sender\.tag==5 \|\| sender\.tag==6\) \{[^\n]*\n\s*if \(!FixtureMode\) \{ if \(sender\.tag==5\) TIOInstallerCheckRead\(\); else TIOInstallerCheckStop\(\); \}/);
 assert.match(t,/else if \(\[s\[@"installText"\] length\]\) \{detail=s\[@"installText"\];/);assert.match(body('- (NSString *)layoutSignature {','\n}\n'),/self\.snapshot\[@"installText"\]/);
});
// Unexpected files in RayNeo's download folder show when the page opens and right after the download, not first when Authorize refuses.
// The page only reports them: the two refusals (TIOOTACheckStops) stand where they stood. Each look goes into the wire log.
test('the firmware page looks at the download folder when it opens and after the download',()=>{
 const t=fs.readFileSync(new URL('./ExperimentalOTAUI.m',import.meta.url),'utf8'),part=(from,to)=>{const i=t.indexOf(from),n=t.indexOf(to,i);assert.ok(i>0&&n>i,from);return t.slice(i,n);};
 for(const m of ['- (void)viewWillAppear:(BOOL)animated {','- (void)didBecomeActive {'])assert.match(part(m,'\n}\n'),/\[self startFolderCheck\];/,m);
 assert.match(part('- (void)startDirectoryCheck {','\n}\n'),/ok=CheckDirectory\(package,&error\);\n\s*NSDictionary \*folder=ok\?LookAtFolder\(YES\):nil;/);
 assert.match(part('static NSDictionary *LookAtFolder(BOOL afterDownload) {','\n}\n'),/#if TIO_WIRE_LOG\n\s*TIOWireLogNativeNote\(@"ota\.folder",TIOOTAFolderNote\(facts,/);
 assert.match(part('- (NSArray<NSDictionary *> *)checkSectionsFor:','\n}\n'),/@"rows":@\[@"folder"\]/);
 const src=f=>fs.readFileSync(new URL('./'+f,import.meta.url),'utf8');
 assert.equal(src('ExperimentalOTAFlash.m').split('if(!TIOOTACheckStops(YES,error))return NO;').length,2);assert.equal(src('ExperimentalOTAFeed.m').split('if(!TIOOTACheckStops(NO,error)){').length,2);
});
