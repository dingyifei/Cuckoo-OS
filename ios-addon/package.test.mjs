import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {validateHost,validateOptions,validateResearchPair,entitlementsFor,locationUsageFor} from './package.mjs';
import {inspectedHost} from './host-compatibility.mjs';
import {inspectMachO,addEmbeddedLoad} from './macho-embed.mjs';
import {patch,verifyRoute} from './patch-route.mjs';
// The stock 1.0.37/557 app, the only host. The older identities stay here only as hosts that must be refused.
const info={CFBundleIdentifier:'com.rayneo.venus.pub',CFBundleExecutable:'Runner',CFBundleShortVersionString:'1.0.37',CFBundleVersion:'557'};
const uuid1037='539482cdeb3c3a17b4f2620f527df8a0';
const old1021={info:{...info,CFBundleShortVersionString:'1.0.21',CFBundleVersion:'1'},uuid:'74da0780dcf0384f9e841ac12f56cdf5'};
const old107={info:{...info,CFBundleShortVersionString:'1.0.7',CFBundleVersion:'230'},uuid:'410defdbf93739eaacf2f616abff9d0b'};
const old1011={info:{...info,CFBundleShortVersionString:'1.0.11',CFBundleVersion:'259'},uuid:'22724c972ef9388d8e6a6e051855a555'};
const options={app:'/example/Runner.app',addon:'/example/addon.dylib',profile:'/example/profile.mobileprovision',out:'/example/new-ios1037-package',identity:'A'.repeat(40),device:'TEST-DEVICE-01',bundle:'com.rayneo.venus.pub',firmware:'/example/TMG27.zip','stock-firmware':'/example/stock.zip',host:'ios1037',release:'c41'};
test('exact version, build and UUID of the inspected host; mismatches and old hosts rejected',()=>{
 // 1.0.37/557 is known as download-only: only the packager's marker makes it the full host.
 const h=inspectedHost(info,uuid1037);assert.equal(h.profile,'ios1037-download');assert.equal(h.downloadOnly,true);assert.equal(h.staleSignature,true);
 for(const bad of [{CFBundleVersion:'556'},{CFBundleVersion:'558'},{CFBundleShortVersionString:'1.0.36'},{CFBundleIdentifier:'example.other'},{CFBundleExecutable:'Other'}])assert.equal(inspectedHost({...info,...bad},uuid1037),null);
 const nat=fs.readFileSync(new URL('./HostCompatibility.h',import.meta.url),'utf8').match(/"1\.0\.37"\]&&\[build isEqual:@"557"\]\)return @"([0-9A-F-]{36})"/);
 assert.ok(nat);assert.equal(nat[1].replaceAll('-','').toLowerCase(),uuid1037);
 // An old real host (1.0.2 to 1.0.21) is unknown now, so macho-embed refuses it like any unsupported app; neither its image nor
 // its version passes with the other half of 1.0.37.
 for(const old of [old107,old1011,old1021,{info:{...info,CFBundleShortVersionString:'1.0.5',CFBundleVersion:'201'},uuid:'748fd301da603095a2449bd0558faca5'}]){
  assert.equal(inspectedHost(old.info,old.uuid),null);assert.equal(inspectedHost(info,old.uuid),null);assert.equal(inspectedHost(old.info,uuid1037),null);}
});
// There is no default host: a packaging without --host, or with a removed host, is refused.
test('--host is required; the removed 1.0.7, 1.0.11 and 1.0.21 hosts are unknown; other candidates rejected',()=>{
 const {host,...noHost}=options;
 validateOptions(options); // each refusal below is about the one thing it changes
 assert.throws(()=>validateOptions(noHost),/host_required/);
 for(const removed of ['ios107','ios1011','ios1011-download','ios1021','ios1021-download','ios1037-download','1021','1011','107',''])assert.throws(()=>validateOptions({...options,host:removed}),/unknown_host_profile/,removed);
 for(const flag of ['TMG26','TMG11','TMG9','TMG8','TMG7','TMG6','TMG5','TMG4','TMG3','TMG2','TMIG1','enabled',''])assert.throws(()=>validateOptions({...options,'experimental-ota':flag}));
 assert.throws(()=>validateOptions({...options,firmware:undefined}));
 // RayNeo's own ZIP is required beside the TMG one, as an absolute path.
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
 const zeros=Buffer.alloc(32);
 for(const bad of [{...info,TIOPackagingRevision:'private'},{...info,TIOHostProfile:'ios1037'},{...info,CFBundleShortVersionString:'1.0.36'},{...info,CFBundleVersion:'558'},{...info,CFBundleIdentifier:'example.other'},old107.info,old1011.info,old1021.info])
  assert.throws(()=>validateHost(bad,zeros,zeros,'ios1037'),/requires_original_ios1037_557/);
 assert.throws(()=>validateHost(info,zeros,zeros,'ios1037'),/thin arm64 Mach-O/); // not a pinned image
 // No default profile, and none for a removed host.
 for(const profile of [undefined,'ios1021','ios1021-download'])assert.throws(()=>validateHost(info,zeros,zeros,profile),/unknown_host_profile/);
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
 assert.doesNotMatch(snapshot,/TIOOTA1037HostMatches|TIOHostFullImageMatches|TIOOTAHostMatches/);
 assert.match(s,/BOOL TIOOTAFlashAuthorize\(NSError \*\*error\)\{\n[^\n]*\n(?:\s*\/\/[^\n]*\n)*\s*if\(!TIOOTAHostMatches\(info\)\|\|!TIOHostFullImageMatches\(TIOHostMainImage\(\),info\)\)\{Error\(error,TIOText\(@"ota\.authorize\.host"\)\);return NO;\}/);
 // No arm step, no routing marker and no raw-JSON key check remain.
 assert.doesNotMatch(s,/FlashArm|Disarm|ArmRequired|QueryRouting|ROUTING_MARKER|RawJSON/);
 assert.doesNotMatch(fs.readFileSync(new URL('./OTAHost.h',import.meta.url),'utf8'),/QueryRouting|ROUTING_MARKER|ArmHost/);
 assert.match(s,/bootstrapEligible[\s\S]*?healthPassed/);
 assert.match(fs.readFileSync(new URL('./ExperimentalOTAFeed.m',import.meta.url),'utf8'),/TIOOTAHostProfile\(bundle\.infoDictionary\)[\s\S]*?TIOHostFullImageMatches\(TIOHostMainImage\(\),bundle\.infoDictionary\)[\s\S]*?TIOOTARouteFileMatches\(file,profile\)/);
 assert.equal(fs.existsSync(new URL('./patch-ios106-route.mjs',import.meta.url)),false);
});
// The release under test: the one whose ZIPs the gate passes (TIO_TEST_RELEASE), else the newest in releases.json.
const releaseUnderTest=m=>process.env.TIO_TEST_RELEASE||m.releaseNames().sort((a,b)=>b.slice(1)-a.slice(1))[0];
// Its pins: the committed ones, or for a release whose firmware is built from the tree the folder that the gate made in this run.
const testPins=process.env.TIO_TEST_PINS_DIR||undefined;
// Its TMG ZIP against its pins.
test('exact firmware resource, not a flash authorization',async t=>{
 const p=process.env.TIO_TEST_RELEASE_ZIP;if(!p)return t.skip('set TIO_TEST_RELEASE_ZIP');
 const m=await import('./package.mjs'),release=m.releasePins(releaseUnderTest(m),testPins),name=release.name;
 const b=fs.readFileSync(p),sym='_TIOMenuLayoutController OBJC_CLASS_$_TIORoadMap';
 validateResearchPair(sym,name,b,release);const bad=Buffer.from(b);bad[bad.length-1]^=1;
 for(const other of [bad,b.subarray(1),undefined])assert.throws(()=>validateResearchPair(sym,name,other,release),/navs3_firmware_identity_mismatch/);
 assert.throws(()=>validateResearchPair('',name,b,release),/addon_required/);
 assert.throws(()=>validateResearchPair(sym,'TMG9',b,release),/addon_required/);
});
// RayNeo's own 1.0.7.22 (the gate passes the release's checked stock ZIP): accepted only as the stock package, never as the TMG
// build; the TMG ZIP or a changed stock ZIP is refused before bundling.
test('stock package ZIP verified before bundling; a wrong second ZIP refused',async t=>{
 const p=process.env.TIO_TEST_STOCK_ZIP;if(!p)return t.skip('set TIO_TEST_STOCK_ZIP');
 const m=await import('./package.mjs'),release=m.releasePins(releaseUnderTest(m),testPins),b=fs.readFileSync(p);
 assert.ok(m.validateStockPackage(b,release));
 const bad=Buffer.from(b);bad[bad.length-1]^=1;
 for(const other of [bad,b.subarray(1),undefined,...[process.env.TIO_TEST_RELEASE_ZIP].filter(Boolean).map(f=>fs.readFileSync(f))])assert.throws(()=>m.validateStockPackage(other,release),/stock_firmware_identity_mismatch/);
 assert.throws(()=>validateResearchPair('_TIOMenuLayoutController OBJC_CLASS_$_TIORoadMap',release.name,b,release),/navs3_firmware_identity_mismatch/);
});
import {usageDescriptions,applyUsageDescriptions} from './package.mjs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {execFileSync as runFixtureCommand} from 'node:child_process';
const packageTestDirectory=path.dirname(fileURLToPath(import.meta.url));
function permissionFixture(){
 const build=path.join(packageTestDirectory,'build');fs.mkdirSync(build,{recursive:true});   // a fresh checkout has no build folder yet
 const root=fs.mkdtempSync(path.join(build,'wp1-permission-'));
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

// The opt-in wrapper contract: no signing, packaging, or device operations.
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
 const pins=JSON.parse(fs.readFileSync(new URL('./firmware-pins-c41.json',import.meta.url),'utf8'));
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

import {HOST_PROFILES,hostProfile} from './package.mjs';
import * as packaging from './package.mjs';
import {stripCodeSignature} from './macho-embed.mjs';
import {ROUTE_PROFILES,routeProfile} from './patch-route.mjs';
import {createHash} from 'node:crypto';
const sha256=b=>createHash('sha256').update(b).digest('hex');
// The one host row, written out by hand, and the route patch that goes with it.
test('host profile table: the full 1.0.37 row only; its pins, its route profile and offsets',()=>{
 assert.deepEqual(JSON.parse(JSON.stringify(HOST_PROFILES)),{ios1037:{name:'ios1037',version:'1.0.37',build:'557',uuid:uuid1037,hostError:'requires_original_ios1037_557',
  acceptedPairs:[['c14b1c5e830009b65f8242da40b39eb99f8aaf067cd4abb1534d8dac562677b5','cd750c209a96628bbc4cadf5cc8914dfc06c2c2568a450bb27eee68aadb2c0b7']],
  frameworks:{'RayneoNet.framework/RayneoNet':'b73c7eb4edf45bb10378aa48ca3614b0000667a6cee1eb837147438ee5d4705f','Flutter.framework/Flutter':'355b16dbfa62689dbba0cad3b6e3ebf3ef3fc3ec9ae190b06e131c5a88a366cd'},
  sourceIPASHA256:'20cc18914be5948bc6e617872589bcc420359fda4119b4807250c99f7486faa5',
  routeProfile:'ios1037',stripStaleSignature:true,hostProfileMarker:'ios1037',packagingRevision:'APP1037-STOCK-FLASH-01',fullHost:'1037-full'}});
 for(const bad of [undefined,'ios107','ios1011','ios1011-download','ios1021','ios1021-download','ios1037-download','IOS1037','1037','__proto__'])assert.throws(()=>hostProfile(bad),/unknown_host_profile/,bad);
 assert.match(fs.readFileSync(new URL('./HostCompatibility.h',import.meta.url),'utf8'),/#define TIO_HOST_PROFILE_1037_FULL @"ios1037"/);
 // The offsets stand in two places: patch-route.mjs and OTAHost.h.
 assert.deepEqual(JSON.parse(JSON.stringify(ROUTE_PROFILES)),{ios1037:{host:'1.0.37',build:557,inputs:['cd750c209a96628bbc4cadf5cc8914dfc06c2c2568a450bb27eee68aadb2c0b7'],offsets:[52951584,43249952],
  outputSHA:'ddec9f063c621b56cbb36188f74dfe6b36cb763d42aa8ce03be3bcf13904986a'}});
 const native=fs.readFileSync(new URL('./OTAHost.h',import.meta.url),'utf8').match(/if\(\[profile isEqual:@"ios1037"\]\)return @\[@(\d+),@(\d+)\];/);assert.ok(native);assert.deepEqual([+native[1],+native[2]],[52951584,43249952]);
 for(const bad of ['ios107','ios1011','ios1021','ios1021-download','ios1037-download','ios1036','IOS1037','','__proto__',undefined])assert.throws(()=>routeProfile(bad),/Unknown route profile/,String(bad));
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
 // The marked 1.0.37 host takes the one flash gate: download-only is decided by the download-only profile alone, and first.
 const flash=src('ExperimentalOTAFlash.m'),refusing=flash.slice(flash.indexOf('BOOL TIOOTADownloadOnlyHost(void){'),flash.indexOf('static BOOL DownloadOnlyBlock('));
 assert.match(refusing,/return TIOHostProfileIsDownloadOnly\(profile\)\|\|TIOHostProfileIsDownloadOnly\(marker\);/);assert.doesNotMatch(refusing,/_FULL/);
 const fullHost=flash.slice(flash.indexOf('BOOL TIOOTAFullHost(void){'),flash.indexOf('BOOL TIOOTARayNeoHost(void)'));
 assert.match(src('Addon.m'),/if\(\[TIOHostProfile\(\) isEqual:TIO_HOST_PROFILE_1037_FULL\]\)\[loadInfo appendString:@"this build: RayNeo AI 1\.0\.37 with the flash gate on; not download-only\\n"\];/); // the load file
 assert.match(fullHost,/^BOOL TIOOTAFullHost\(void\)\{\n    if\(TIOOTADownloadOnlyHost\(\)\)return NO;\n/);assert.match(fullHost,/return \[profile isEqual:TIO_HOST_PROFILE_1037_FULL\]\|\|\[marker isEqual:TIO_HOST_PROFILE_1037_FULL\];/);
 assert.match(flash,/BOOL TIOOTAFlashProtected\(void\)\{[\s\S]{0,400}?if\(TIOOTADownloadOnlyHost\(\)\)return NO;/);
});
test('wrappers: --host is required and is 1037-full; no older host or input is left; the gate tests the newest release once',()=>{
 const wrapper=fs.readFileSync(new URL('../scripts/turbo-package.sh',import.meta.url),'utf8');
 assert.match(wrapper,/\nhost=''\n/);
 assert.match(wrapper,/\[\[ -n \$host \]\] \|\| \{ echo 'PACKAGE FAIL: --host is required[^\n]*exit 2; \}/);
 assert.match(wrapper,/\n        1037-full\) host=\$2; shift 2 ;;\n/);assert.equal([...wrapper.matchAll(/host=\$2/g)].length,1);
 assert.match(wrapper,/107\|1011\|1011-full\|1021\|1021-full\) printf 'PACKAGE FAIL: --host %s is no longer supported[^\n]*exit 2 ;;/);
 assert.match(wrapper,/\nunset TURBO_PROFILE TURBO_SIGN_ID TURBO_DEVICE\n/);
 assert.match(wrapper,/\nfor name in TURBO_PROFILE TURBO_SIGN_ID TURBO_DEVICE TURBO_APP1037; do\n/);
 // The older apps are never read.
 assert.doesNotMatch(wrapper,/TURBO_APP107|TURBO_PATCHED_APP|TURBO_APP1011|TURBO_APP1021|TURBO_PRODUCT|TURBO_FIRMWARE|--product|ios1011|ios1021/);
 const gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8');
 assert.doesNotMatch(gate,/host1011|TURBO_APP107|TURBO_PATCHED_APP|TURBO_APP1011|TURBO_APP1021|TURBO_PRODUCT|TURBO_FIRMWARE|IOS107_TEST|IOS1011_TEST|IOS1021_TEST|--app107|--patched-app|--app1011|--app1021/);
 // One test stage: test.py once, for the newest release. The stages run in lanes: host1037 after package-test in one lane (it rebuilds
 // build/mapkit, which package-test reads), and test once.
 assert.match(gate,/\n    lane package package-test:package_test_stage host1037:host1037_stage\n/);
 // A stage that is left out is always named as skipped.
 assert.equal([...gate.matchAll(/for name in [^;]*\bhost1037\b[^;]*;/g)].length,4);
 assert.equal(gate.match(/test:test_stage/g).length,1);assert.match(gate,/\n    lane test test:test_stage\n/);assert.doesNotMatch(gate,/release_stage|host1021|--host 1021|--host 1011-full/);
 assert.match(gate,/IOS1037_TEST_APP="\$TURBO_APP1037" node --test package\.test\.mjs/);
});
test('gate: it needs the real 1.0.37 app, from package.env or the environment, and test.py and the cache get it',()=>{
 const gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8');
 const from=gate.indexOf('if [[ $firmware_only == 0 ]]; then\n  inherited_app1037='),to=gate.indexOf('\nfi\n',from)+4;assert.ok(from>0&&to>from);
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'gate-1037-')),app=path.join(dir,'Runner.app');fs.mkdirSync(app);
 const run=(config,env={},firmwareOnly='0')=>{
  if(config===null)fs.rmSync(path.join(dir,'package.env'),{force:true});else fs.writeFileSync(path.join(dir,'package.env'),config);
  const {TURBO_APP1037,...rest}=process.env;
  return spawnSync('bash',['-c','set -euo pipefail\nTURBO_INPUTS=$1 firmware_only=$2\n'+gate.slice(from,to)+'\necho "app:${TURBO_APP1037:-}"','gate',dir,firmwareOnly],{encoding:'utf8',env:{...rest,...env}});};
 const stops=(r,want)=>{assert.equal(r.status,1);assert.match(r.stderr,want);assert.equal(r.stdout,'');};
 try{
  stops(run(''),/must set TURBO_APP1037, the stock 1\.0\.37 Runner\.app/);stops(run(`TURBO_APP1037='${dir}/missing.app'\n`),/not a directory/);stops(run(null,{TURBO_APP1037:app}),/Missing external package\.env/);
  for(const [config,env] of [[`TURBO_APP1037='${app}'\n`,{}],['',{TURBO_APP1037:app}],[`TURBO_APP1037='${app}'\n`,{TURBO_APP1037:'/other'}]]){const r=run(config,env);assert.equal(r.status,0,r.stderr);assert.equal(r.stdout,'app:'+app+'\n');}
  assert.equal(run('',{},'1').status,0); // the firmware-only gate reads no app
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
 const calls=gate.split('\n').filter(l=>/^\s*python3 test\.py /.test(l)&&!l.includes('--firmware-only'));assert.equal(calls.length,1);
 assert.ok(calls[0].includes('--app1037 "$TURBO_APP1037"'));assert.equal(gate.split('--app1037 "$TURBO_APP1037"').length,3);
});
// The gate's order around the one build of the firmware tree: the script's own lines, with stand-ins that write down each lane and wait.
test('gate: the tree is built once, before every stage that reads the build; a skipped half leaves out only its own stages',()=>{
 const gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8');
 const from=gate.indexOf('  active=lanes\n  if [[ $run_firmware == run || $run_phone == run ]]; then lane tree'),to=gate.indexOf('\n  lanes_wait\nfi\n',from);assert.ok(from>0&&to>from);
 const run=(firmware,phone,level='commit',preview='')=>{const r=spawnSync('bash',['-c','set -euo pipefail\nlane(){ echo "lane $*"; }; lanes_wait(){ echo "wait $*"; }; report(){ echo "$1 $2"; }\n'+
   'run_firmware=$1 run_phone=$2 level=$3 preview=$4 cache_firmware=f cache_phone=p both_skipped=b\n'+gate.slice(from,to),'gate',firmware,phone,level,preview],{encoding:'utf8'});assert.equal(r.status,0,r.stderr);return r.stdout.trim().split('\n');};
 const tree='lane tree fw-build:fw_build_stage',layout='lane layout fw-rebase:fw_rebase_stage fw-layout:fw_layout_stage',audit='lane audit source-audit:source_audit_stage',pack='lane package package-test:package_test_stage host1037:host1037_stage',tests='lane test test:test_stage',later=['skip fw-objects','skip fw-audit','skip tool-tests'];
 assert.deepEqual(run('run','run'),[tree,layout,audit,'skip preview','wait tree',pack,...later,'wait layout',tests]);
 assert.deepEqual(run('skip','run'),[tree,'skip fw-rebase','skip fw-layout',audit,'skip preview','wait tree',pack,...later,tests]);
 assert.deepEqual(run('run','skip'),[tree,layout,audit,'skip preview','wait tree','skip package-test','skip host1037',...later,'wait layout',tests]);
 assert.deepEqual(run('skip','skip'),['skip fw-build','skip fw-rebase','skip fw-layout',audit,'skip preview','skip package-test','skip host1037',...later,'skip test']);
 assert.deepEqual(run('run','run','release','one-pass'),[tree,layout,audit,'lane preview preview:preview_stage','wait tree',pack,'lane objects fw-objects:fw_objects_stage fw-audit:fw_audit_stage','lane tools tool-tests:tool_tests_stage','wait layout',tests]);
 // One build into one folder, emptied at the start of the run; a released label is compared with its tag's record; no other ZIP stands in.
 assert.equal(gate.split('firmware/build.py" --stock "$STOCK" --llvm-bin').length,2);assert.equal(gate.split('--out "$GATE/fw-build"\n').length,2);assert.match(gate,/\nrm -rf "\$GATE\/fw-build" "\$GATE\/pins" "\$GATE\/pins\.tmp" "\$GATE\/cache"\n/);
 assert.equal(gate.split('$(fw_tree_zip)').length,5);assert.doesNotMatch(gate,/--tree-zip|tree_zip_arg|--tree-release|--compile-only/);
});
// The release under test takes its firmware from its tag's ZIP or from this run's build: the gate's own functions, with stand-ins for the
// container, phone_pins.py (it writes down its arguments), test.py and turbo-package.sh.
test('gate: a release whose firmware is built from the tree is tested with this run\'s build and the pins made from it, never a stored ZIP',()=>{
 const gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8'),part=(a,b)=>{const i=gate.indexOf('\n'+a),n=gate.indexOf('\n'+b,i);assert.ok(i>=0&&n>i,a);return gate.slice(i,n)+'\n';};
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'gate-candidate-')),at=(...p)=>path.join(dir,...p),calls=at('calls');fs.mkdirSync(at('scripts'));fs.mkdirSync(at('bin'));
 fs.writeFileSync(at('pins.py'),`import os,sys
a=sys.argv[1:];open(os.environ['CALLS'],'a').write('pins '+' '.join(a)+'\\n')
if a[0]=='--source':print(os.environ['SOURCE']);sys.exit(os.environ['SOURCE']=='')
if '--out' in a:os.mkdir(a[a.index('--out')+1])
if a[0]=='--resolve':print('/stored/'+a[1]+('-stock' if '--package' in a else ''))
`);
 fs.writeFileSync(at('test.py'),"import os,sys;open(os.environ['CALLS'],'a').write('test '+' '.join(sys.argv[1:])+'\\n')\n");
 fs.writeFileSync(at('scripts/turbo-package.sh'),'echo "package $*" >>"$CALLS"\n');
 fs.writeFileSync(at('bin/node'),'#!/bin/bash\necho "node $TIO_TEST_RELEASE $TIO_TEST_RELEASE_ZIP $TIO_TEST_STOCK_ZIP pins:$TIO_TEST_PINS_DIR" >>"$CALLS"\n',{mode:0o755});
 fs.writeFileSync(at('releases.json'),JSON.stringify({releases:{c41:{stockBase:'1.0.7.22',packages:[{label:'TMG27',zip:{}},{label:'STOCK-1.0.7.22'}]},c42:{stockBase:'1.0.7.22',packages:[{label:'TMG28'},{label:'STOCK-1.0.7.22'}]}}}));
 const lines=part('fw_tree_zip() {','# The one build of the tree')+part('fw_build_stage() {','# The release under test')+part('newest_release() {','# The cache decision')+part('test_stage() {','# The node tests')+part('package_test_stage() {','# The package path')+part('host1037_stage() {','source_audit_stage() {');
 const run=(source,firmwareOnly='0')=>{fs.rmSync(at('gate'),{recursive:true,force:true});fs.mkdirSync(at('gate'));fs.writeFileSync(calls,'');
  const r=spawnSync('bash',['-c',`set -euo pipefail
REPO=$1 ED=$1 GATE=$1/gate PINS=$1/pins.py TURBO_INPUTS=/in STOCK=/tree-stock TC=/tc TURBO_APP1037=/app firmware_only=$2 run_firmware=skip run_phone=run cache_firmware=f
in_toolchain(){ mkdir "$GATE/fw-build"; echo zip >"$GATE/fw-build/StrixOS-x.zip"; }
${lines}newest_release; newest_release listed
fw_build_stage >/dev/null; test_stage; package_test_stage; host1037_stage`,'gate',dir,firmwareOnly],{encoding:'utf8',env:{...process.env,PATH:at('bin')+':'+process.env.PATH,CALLS:calls,SOURCE:source}});
  return {...r,calls:fs.readFileSync(calls,'utf8').replaceAll(dir,'D').trim().split('\n')};};
 const test=(zip,extra)=>`test --release c42 --firmware ${zip} --stock-package /stored/c42-stock --tree-firmware D/gate/fw-build/StrixOS-x.zip --tree-build D/gate/fw-build --tree-stock /tree-stock --app1037 /app${extra} --half phone --half-reason f`;
 const stock='pins --resolve c42 --package STOCK-1.0.7.22 --inputs /in',stored='pins --resolve c42 --inputs /in',pack='package --host 1037-full --wire-log --release c42 --build-only';
 try{
  let r=run('tree');assert.equal(r.status,0,r.stderr);assert.equal(r.stdout,'c42\nc41\n');
  assert.deepEqual(r.calls,['pins --source c42','pins --tree D/gate/fw-build --release c42 --out D/gate/pins --inputs /in',stock,test('D/gate/fw-build/StrixOS-x.zip',' --pins-dir D/gate/pins'),stock,'node c42 D/gate/fw-build/StrixOS-x.zip /stored/c42-stock pins:D/gate/pins',pack+' --pins-dir D/gate/pins gate-1037-full-c42']);
  r=run('released');assert.equal(r.status,0,r.stderr);
  assert.deepEqual(r.calls,['pins --source c42','pins --tree D/gate/fw-build',stored,stock,test('/stored/c42',''),stored,stock,'node c42 /stored/c42 /stored/c42-stock pins:',pack+' gate-1037-full-c42']);
  for(const none of ['','both']){r=run(none);assert.notEqual(r.status,0);assert.deepEqual(r.calls,['pins --source c42']);}
  r=run('tree','1');assert.ok(!r.calls.some(l=>/--source|--tree /.test(l)),r.calls.join('\n')); // the firmware-only gate asks nothing about releases
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
// The gate's own lines that settle which git and which repository it asks, with the shared check read from this checkout; and their place.
const gateGit=gate=>{const own=gate.match(/\nunset \$\(git rev-parse --local-env-vars\)[^\n]*\nexport GIT_NO_REPLACE_OBJECTS=1[^\n]*\nsource "\$REPO\/scripts\/clean-commit\.sh"\n/);assert.ok(own);
 return [own[0].replace('"$REPO/scripts/clean-commit.sh"',"'"+path.join(packageTestDirectory,'../scripts/clean-commit.sh')+"'"),own.index];};
// A release is checked as it is committed: the script's own lines, on a scratch repository.
test('gate: --release stops on a tree with changes or untracked files, on a release without its ZIP, and when git cannot say',()=>{
 const gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8'),from=gate.indexOf('if [[ $level == release ]]; then\n  clean_commit '),to=gate.indexOf('\nfi\n',from)+4;assert.ok(from>0&&from<gate.indexOf('\nmkdir -p "$GATE"'));
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'gate-release-')),git=(...a)=>runFixtureCommand('git',['-C',dir,'-c','user.name=t','-c','user.email=t@example.invalid','-c','commit.gpgsign=false',...a],{encoding:'utf8',env:Object.fromEntries(Object.entries(process.env).filter(([k])=>!k.startsWith('GIT_')))}).trim();
 const [own,at]=gateGit(gate);assert.ok(at<from);
 const run=(level='release',env={})=>{const r=spawnSync('bash',['-c','set -euo pipefail\nREPO=$1 level=$2'+own+gate.slice(from,to)+'\necho on','gate',dir,level],{encoding:'utf8',env:{...process.env,GIT_CEILING_DIRECTORIES:os.tmpdir(),...env}});return [r.status,r.stdout,r.stderr];};
 try{
  const list=(...waiting)=>{fs.mkdirSync(path.join(dir,'ios-addon'),{recursive:true});fs.writeFileSync(path.join(dir,'ios-addon/releases.json'),JSON.stringify({releases:Object.fromEntries(['c41','c42'].map(n=>[n,{packages:[waiting.includes(n)?{}:{zip:{}}]}]))}));};
  git('init','-q');fs.writeFileSync(path.join(dir,'a'),'1');list('c42');git('add','.');git('commit','-qm','x');
  assert.deepEqual(run(),[1,'','--release: c42 lists no ZIP yet: record the release first (firmware/tools/release_pins.py record)\n']);assert.equal(run('candidate')[0],0);
  list();git('commit','-qam','x');assert.deepEqual(run(),[0,'on\n','']);
  fs.writeFileSync(path.join(dir,'b'),'');assert.deepEqual(run(),[1,'','the checkout has changes or untracked files:\n?? b\n--release needs a clean commit\n']);assert.equal(run('candidate')[0],0);fs.rmSync(path.join(dir,'b'));
  fs.writeFileSync(path.join(dir,'a'),'2');assert.deepEqual(run().slice(0,2),[1,'']);
  // Another checkout that the caller's variables name, a file that git is told to ignore, a commit that a local replacement gives other files.
  const other=path.join(dir,'.git/other');fs.mkdirSync(other);runFixtureCommand('git',['init','-q',other]);
  const changed=[1,'','the checkout has changes or untracked files:\n M a\n--release needs a clean commit\n'];assert.deepEqual(run('release',{GIT_DIR:path.join(other,'.git'),GIT_WORK_TREE:other}),changed);
  for(const [mark,letter] of [['assume-unchanged','h'],['skip-worktree','S']]){git('update-index','--'+mark,'a');
   assert.deepEqual(run(),[1,'',`git is told to ignore changes to these files (git update-index --no-assume-unchanged --no-skip-worktree):\n${letter} a\n--release needs a clean commit\n`]);git('update-index','--no-'+mark,'a');}
  git('add','a');git('replace','HEAD',git('commit-tree','-m','x',git('write-tree')));assert.equal(git('status','--porcelain'),'');assert.deepEqual(run(),[1,'','the checkout has changes or untracked files:\nM  a\n--release needs a clean commit\n']);
  fs.rmSync(path.join(dir,'.git'),{recursive:true});const r=run();assert.deepEqual(r.slice(0,2),[1,'']);assert.match(r[2],/\ngit status failed\n--release needs a clean commit\n$/);
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
// The report names the commit that the run tested, for the packager: the script's own lines, with something that happens during the run.
test('gate: the report names the commit it tested only when the checkout was that clean commit from the start to the end',()=>{
 const gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8'),lines=gate.match(/\ncommit=\$\(clean_commit [^\n]*\ntested_commit\(\) \{[^\n]*\}\n/),end='report set commit "$(tested_commit)"\nreport finish PASS "$started" 0 \'\'\n';
 const [own,at]=gateGit(gate);assert.ok(lines&&at<lines.index&&lines.index<gate.indexOf('\nstage build build_stage\n')&&gate.lastIndexOf('\n  lanes_wait\nfi\n')<gate.indexOf(end)&&gate.split(end).length===2);
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'gate-commit-')),git=(...a)=>runFixtureCommand('git',['-C',dir,'-c','user.name=t','-c','user.email=t@example.invalid','-c','commit.gpgsign=false',...a],{encoding:'utf8',env:Object.fromEntries(Object.entries(process.env).filter(([k])=>!k.startsWith('GIT_')))}).trim();
 const named=(during='')=>{const r=spawnSync('bash',['-c','set -euo pipefail\nREPO=$1 started=0'+own+lines[0]+during+'\nreport(){ echo "$*"; }\n'+end,'gate',dir],{encoding:'utf8',cwd:dir,env:{...process.env,GIT_CEILING_DIRECTORIES:os.tmpdir(),GIT_CONFIG_COUNT:'0'}});
  assert.equal(r.status,0,r.stderr);return r.stdout.match(/^set commit (.*)\nfinish PASS 0 0 \n$/)[1];};
 try{
  git('init','-q');git('config','user.name','t');git('config','user.email','t@example.invalid');git('config','commit.gpgsign','false');fs.writeFileSync(path.join(dir,'a'),'1');git('add','.');git('commit','-qm','x');const head=git('rev-parse','HEAD');
  assert.equal(named(),head);
  assert.equal(named('touch b'),'');assert.equal(named('rm b'),'');assert.equal(named(),head);
  assert.equal(named('echo 2 >a; git update-index --assume-unchanged a'),'');assert.equal(git('status','--porcelain'),'');assert.equal(named('git update-index --no-assume-unchanged a; git checkout -q a'),'');
  assert.equal(named('git commit -q --allow-empty -m y'),'');assert.equal(named(),git('rev-parse','HEAD'));
  fs.rmSync(path.join(dir,'.git'),{recursive:true});assert.equal(named(),'');
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
// The commit level leaves out a half only for a clean tree: gate_cache.py's own look at the checkout, in a scratch repository. And the
// firmware half's key names every phone file that its tests compile, the headers that those files include among them.
test('gate cache: a change of this checkout is never missed, and the firmware key holds the phone headers it compiles',()=>{
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'gate-cache-')),at=(...p)=>path.join(dir,'repo',...p),env=Object.fromEntries(Object.entries(process.env).filter(([k])=>!k.startsWith('GIT_')));
 const git=(...a)=>runFixtureCommand('git',['-C',at(),'-c','user.name=t','-c','user.email=t@example.invalid','-c','commit.gpgsign=false',...a],{encoding:'utf8',env}).trim();
 const python=(code,extra={})=>JSON.parse(runFixtureCommand('python3',['-B','-c','import json,sys\nsys.path.insert(0,sys.argv[1])\nimport gate_cache as g\nprint(json.dumps('+code+'))',at('scripts')],{encoding:'utf8',env:{...env,...extra}}));
 const clean=extra=>python('g.clean()',extra);
 try{
  fs.mkdirSync(at('scripts'),{recursive:true});fs.copyFileSync(path.join(packageTestDirectory,'../scripts/gate_cache.py'),at('scripts/gate_cache.py'));fs.writeFileSync(at('a'),'1');
  git('init','-q');git('add','.');git('commit','-qm','x');assert.equal(clean(),true);
  fs.writeFileSync(at('b'),'');assert.equal(clean(),false);fs.rmSync(at('b'));fs.writeFileSync(at('a'),'2');assert.equal(clean(),false);
  const other=path.join(dir,'other');runFixtureCommand('git',['init','-q',other],{env});assert.equal(clean({GIT_DIR:path.join(other,'.git'),GIT_WORK_TREE:other}),false);
  for(const mark of ['assume-unchanged','skip-worktree']){git('update-index','--'+mark,'a');assert.equal(git('status','--porcelain'),'');assert.equal(clean(),false,mark);git('update-index','--no-'+mark,'a');}
  git('add','a');git('replace','HEAD',git('commit-tree','-m','x',git('write-tree')));assert.equal(git('status','--porcelain'),'');assert.equal(clean(),false);
  const keyed=python('list(g.FIRMWARE_PHONE_FILES)').map(f=>f.replace(/^ios-addon\//,'')),missing=new Set();
  for(const f of keyed.filter(f=>/\.[ch]$/.test(f)&&f!=='FirmwarePins.h'))for(const [,h] of fs.readFileSync(path.join(packageTestDirectory,f),'utf8').matchAll(/^\s*#\s*include\s+"([^"]+)"/gm))
   if(fs.existsSync(path.join(packageTestDirectory,h))&&!keyed.includes(h))missing.add(h);
  assert.ok(keyed.includes('diagnostics.c'));assert.deepEqual([...missing],[]);
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
// The 1.0.37 package path in the gate, run with a stand-in for turbo-package.sh.
test('gate: the newest release is built for 1037-full with the wire log; a failing build fails the stage',()=>{
 const gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8'),part=(a,b)=>{const i=gate.indexOf(a),n=gate.indexOf(b,i);assert.ok(i>=0&&n>i,a);return gate.slice(i,n);};
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'gate-host1037-'));fs.mkdirSync(path.join(dir,'scripts'));
 fs.writeFileSync(path.join(dir,'scripts/turbo-package.sh'),'echo "$TURBO_APP1037 $*"; [[ $* != *c100* ]]\n');
 const run=(...releases)=>{fs.writeFileSync(path.join(dir,'releases.json'),JSON.stringify({releases:Object.fromEntries(releases.map(n=>[n,{}]))}));
  return spawnSync('bash',['-c','set -euo pipefail\nREPO=$1 ED=$1 GATE=$1/gate TURBO_APP1037=/app37\n'+part('newest_release() {','package_test_stage() {')+part('host1037_stage() {','source_audit_stage() {')+'\nhost1037_stage','gate',dir],{encoding:'utf8'});};
 const line=n=>`/app37 --host 1037-full --wire-log --release ${n} --build-only gate-1037-full-${n}\n`;
 try{
  let r=run('c9','c41','c40');assert.equal(r.status,0,r.stderr);assert.equal(r.stdout,line('c41'));
  r=run('c100','c99');assert.notEqual(r.status,0);assert.equal(r.stdout,line('c100')); // the highest number, not the last word in the alphabet
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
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
 const guarded={'TIOLanguageFlagStart()':'glassesLanguage','TIOMediaSetPlayer(^{(void)TMPlayer.shared;})':'music','TIOMediaStart()':'music','TIOGlassesLockStart()':'stayUnlocked','TIOChargeLimitStart()':'chargeLimit','TIOBatteryLevelsStart()':'battery','TIOGlassesShotStart()':'screenshot',
  '[Hermes() restore]':'voice','TIOClenchLabInstallRecovery()':'clench','TCCameraReportLoaded()':'camera'};
 for(const [call,name] of Object.entries(guarded)){
  assert.equal(addon.replace(/static void \w+\(void\)\s*\{/g,'').split(call).length,2,'once: '+call);
  assert.ok(load.includes(`\n            if(TIOFeatureOn(TIOFeature_${name}))${call};`),call);
 }
 // The feed makes the music player with the first song, so it has to know how before it starts.
 assert.ok(load.indexOf('TIOMediaSetPlayer(')<load.indexOf('TIOMediaStart()'));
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
 // No list hold: nothing of one starts, and nothing holds a teleprompter call back.
 assert.doesNotMatch(addon,/TIOListHold|ListHold\.h/);
 assert.equal(addon.split('TIOCaptionRunFixedProbeIfRequested()').length,2);assert.match(load,/\n            if\(TIOFeatureOn\(TIOFeature_captions\)\)dispatch_after\([^\n]*TIOCaptionRunFixedProbeIfRequested\(\);\}\);\n/);
 // The voice hooks stand behind `valid`, which starts with their name; what hangs on them asks for its own name too.
 assert.match(load,/BOOL valid=TIOFeatureOn\(TIOFeature_voice\)&&/);
 for(const s of ['if(valid&&VoiceExitReady&&TIOFeatureOn(TIOFeature_assistantAudio))TIOAssistantAudioInstall();','if(valid&&VoiceExitReady&&TIOFeatureOn(TIOFeature_noNetwork))TIONoNetworkInstall(',
  'if(valid){TIOInstallGlassesChannelHook();if(TIOFeatureOn(TIOFeature_todoList))TIOInstallTodoRuntime();}','VoiceExitReady=valid&&','if(TIOFeatureOn(TIOFeature_alwaysOn))OriginalAlwaysOn='])assert.equal(load.split(s).length,2,s);
 // The floating button lives in a window of its own (OwnWindow.h), and nothing of ours goes into the host's: no view, no walk of its pages.
 assert.match(addon,/EntryWindow=\[\[TIOOwnWindow alloc\]initWithWindowScene:host\.windowScene\];/);assert.doesNotMatch(addon,/\[host (?:addSubview|insertSubview|bringSubviewToFront)|ensureSemanticsEnabled/);
 // What the assistant may use beside the model: the to-do tool is never offered while its name is off.
 assert.equal(addon.split('createTodo=').length,2);assert.match(addon,/\n        if\(TIOFeatureOn\(TIOFeature_todoCreate\)\)_request\.createTodo=\^/);
 assert.match(addon,/NSString \*searchKey=TIOFeatureOn\(TIOFeature_webSearch\)&&/);assert.match(addon,/if\(TIOFeatureOn\(TIOFeature_knowledge\)&&TIOKnowledgeEnabled\(\)\)\{TIOKnowledgeClient/);
 // Any other start call that Load gains has to be decided here.
 const starts=[...load.matchAll(/\b(TIO\w*?(?:Start|Install)\w*)\(/g)].map(m=>m[1]).filter(n=>!/Installed|InstallState/.test(n));
 assert.deepEqual([...new Set(starts)].sort(),['TIOAssistantAudioInstall','TIOBatteryLevelsStart','TIOChargeLimitStart','TIOClenchLabInstallRecovery','TIOGlassesLockStart','TIOGlassesShotStart','TIOInstallGlassesChannelHook','TIOInstallTodoRuntime','TIOLanguageFlagStart','TIOMediaStart','TIONoNetworkInstall','TIORemindersStart','TIOStartExperimentalOTAFeedIfMarked']);
 assert.match(load,/\n            TIOStartExperimentalOTAFeedIfMarked\(\);\n/);assert.match(load,/\n            PollEntry\(50\);\n/);
 assert.match(load,/appendFormat:@"features=%@; cuckooCalls=%@; unknownCalls=%@\\n",TIOFeatureNamesOn\(\),traffic\[@"cuckooCalls"\],traffic\[@"unknownCalls"\]\]/);
});
// The rules of AssistantAudio.m are in AssistantAudioTests.m; AssistantAudioSessionTests.m runs it where iOS refuses its setup. The order of the release, the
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
 const found=speech.indexOf('NSString *category=session.category,*mode=session.mode;AVAudioSessionCategoryOptions options=session.categoryOptions;'),set=speech.indexOf('if(took&&!SetOursOrPutBack(session,@"speech",&categoryError))');
 assert.ok(found>0&&set>found);assert.ok(speech.includes('NSUInteger generation=took?++PutBackGeneration:0;\n        if(took&&KeysGiveUp())dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{\n            if(generation==PutBackGeneration&&TIOAAPutsBack(took,Turn.owned,Uptime()-atomic_load(&LastPlayerEvent),Snapshot(session)))\n                [session setCategory:category mode:mode options:options error:nil];\n        });'));
 assert.equal(speech.split('return noAudio();').length,3);assert.equal(speech.split('return TIOAssistantSpeechNoAudio;').length,2); // both ways out
});
// A host with one flat list (download-only) has no way to a page that is not in it. ResearchCatalogTests.m pins the list;
// here: the panel asks for it, and opening by key checks it before any screen is made.
test('flat list hosts: no tiles, no gear, and only a row of the list opens',()=>{
 const addon=fs.readFileSync(new URL('./Addon.m',import.meta.url),'utf8');
 assert.match(addon,/\nstatic BOOL FlatHub\(void\)\{return TIOHubIsFlat\(TIOHostProfile\(\)\);\}\n/);
 assert.match(addon,/\n- \(BOOL\)home \{return !self\.page\.length&&!FlatHub\(\);\}\n/);assert.match(addon,/\n    if \(!TIOProtocolDevice\(\)\.length\|\|FlatHub\(\)\) return info;\n/);
 const open=addon.slice(addon.indexOf('\n- (void)openKey:(NSString *)key {'),addon.indexOf('\n- (void)chooseAnswerMode {'));
 const check=open.indexOf('\n    if (!TIOHubPageOfKey(key,TIOHostProfile())) return;\n');assert.ok(check>0);
 const ask=open.indexOf('\n    if (TIOHubKeyUsesGlasses(key)) {[self askBefore:^{[weak showKey:key];}];return;}\n    [self showKey:key];\n}\n');assert.ok(ask>check);
 const cards=open.indexOf('\n    if (CardsRefused(key)) return;   // glasses on 1.0.7.22 take no card (GlassesVersion.h)\n');assert.ok(cards>check&&ask>cards);   // The card pages stay shut on 1.0.7.22
 assert.equal(addon.split('showKey:key]').length,3);   // no way to a page around the two checks
 for(const first of ['TIOFirmwareExportController()','TIOExperimentalOTAController()','TDDiagnosticsController()','TIOWireLogController()','performKey:key'])assert.ok(open.indexOf(first)>ask,first);
 const apple=open.indexOf('TIOAppleAIController()');assert.ok(apple<0||apple>check);
});
// Glasses that are connected but not asked yet. No host test links these pages; NavigationReconnectTests.m runs the trip's side.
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
// Two more lines that only the iOS build has. NavigationNearbyTests.m and RoadMapNearbyTests.m run what they call.
test('Navigation opened on the glasses reaches the phone, and the app deletes saved streets by itself',()=>{
 const service=fs.readFileSync(new URL('./NavigationService.m',import.meta.url),'utf8'),at=service.indexOf('\n#if TARGET_OS_IPHONE\n// The wearer can open Navigation on the glasses');
 assert.ok(at>0);const listens=service.slice(at,service.indexOf('\n}\n#endif',at));
 assert.match(listens,/\n__attribute__\(\(constructor\)\) static void FollowGlasses\(void\)\{\n/);
 assert.match(listens,/\n    \[NSNotificationCenter\.defaultCenter addObserverForName:TIONavigationAskedName object:nil [^\n]*\{\[TIONavigationService\.shared glassesAsked\];\}\];/);
 assert.match(listens,/\n    \[NSNotificationCenter\.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil [^\n]*\{\[TIORoadMap expireSavedRoads\];\}\];/);
});
// AlwaysOnAudioTests.m runs what the line calls; no host test links Addon.m.
test('at its start the app keeps the shared Lifelog audio of earlier versions out of backups',()=>{
 const addon=fs.readFileSync(new URL('./Addon.m',import.meta.url),'utf8'),load=addon.slice(addon.indexOf('static void Load(void) {'));
 assert.ok(load.includes('\n            if(TIOFeatureOn(TIOFeature_recordings))TIOAOKeepCopiesOutOfBackup([NSURL fileURLWithPath:NSHomeDirectory()]);\n'));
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
 assert.ok(profile[1].indexOf('if(TIOOTADownloadOnlyHost())return TIO_HOST_PROFILE_DOWNLOAD_ONLY;')>0);
 assert.ok(profile[1].indexOf('if(TIOOTADownloadOnlyHost())')<profile[1].indexOf('TIOHostProfileFor(MainImage()'));
 assert.match(load,/HOST PROFILE MISMATCH: image=%@; marker=%@; treated as download-only/);
 assert.match(load,/if\(valid\)\{TIOInstallGlassesChannelHook\(\);if\(TIOFeatureOn\(TIOFeature_todoList\)\)TIOInstallTodoRuntime\(\);\}\n(?:\s*\/\/[^\n]*\n)*\s*else if\(downloadOnly\)TIOInstallGlassesChannelHook\(\);/);
 assert.equal([...addon.matchAll(/TIOInstallGlassesChannelHook\(\)/g)].length,3);
 // No addon-originated glasses frames on the download-only host.
 assert.equal([...addon.matchAll(/TIOLanguageFlagStart\(\)/g)].length,1);assert.match(load,/if\(TIOFeatureOn\(TIOFeature_glassesLanguage\)\)TIOLanguageFlagStart\(\);/);
 assert.equal([...addon.matchAll(/TIOClenchLabInstallRecovery\(\)/g)].length,1);assert.match(load,/if\(TIOFeatureOn\(TIOFeature_clench\)\)TIOClenchLabInstallRecovery\(\);/);
 // The guard row is green only when every part of the safety net is present. The
 // refusal is flag-independent, so the predicate does not ask for TIOOTAFlashBuild().
 const guard=addon.match(/BOOL TIOHostDownloadOnlyGuardActive\(void\) \{([\s\S]*?)\n\}/);assert.ok(guard);
 for(const part of ['TIODownloadOnlyGuardActiveFor(TIOHostProfile(),TIOGlassesChannelHookInstalled(),[TIOOTAGuardStatus()[@"transportHookReady"] boolValue])','TIOOTADownloadOnlyHost()'])assert.ok(guard[1].includes(part),part);
 assert.doesNotMatch(guard[1],/\|\||TIOOTAFlashBuild/);
 // A failed hook install on the download-only host is written to the load info.
 assert.match(load,/if\(downloadOnly&&!TIOGlassesChannelHookInstalled\(\)\)\[loadInfo appendFormat:@"DOWNLOAD-ONLY GUARD NOT ACTIVE: [^"]*",TIOGlassesChannelHookFailure\(\)\];/);
 assert.match(load,/TIOOTADownloadOnlyGuardMarker\]/);
 assert.match(load,/downloadOnlyGuard=%d; stockTraffic=%d\\n%@\\n",[^;]*TIOGlassesChannelStockTrafficSeen\(\),TIOOTADownloadOnlyGuardMarker\]/);
 // The hook applies the OTA guard before any observer or the stock handler runs. The guard stage is the
 // shared TIOMethodHookGuardStage (MethodHookStages.h), which the host guard sweeps also run.
 const hook=src('GlassesChannelHook.m'),body=hook.slice(hook.indexOf('static void MethodHook('),hook.indexOf('static void Send('));
 const stages=src('MethodHookStages.h'),stage=stages.slice(stages.indexOf('static inline BOOL TIOMethodHookGuardStage('));
 const block=stage.indexOf('@try{otaBlocked=TIOOTAFlashBlockCallSnapshot(call,&teleprompter);}@catch(__unused id e){otaBlocked=YES;teleprompter=nil;}');assert.ok(block>0);
 // The guard starts from blocked, and a teleprompter pass forwards the checked snapshot (or blocks when none can be built).
 assert.ok(stage.includes('NSDictionary *teleprompter=nil;BOOL otaBlocked=YES;'));
 assert.ok(stage.includes('if(!otaBlocked&&teleprompter){id checked=TIOStockTeleprompterForwardCall(teleprompter);if(checked)call=checked;else otaBlocked=YES;}'));
 assert.ok(stage.indexOf('TIOStockTeleprompterForwardCall(')<stage.indexOf('if(otaBlocked)'));
 assert.match(stage,/if\(otaBlocked\)\{if\(result\)\(\(void\(\^\)\(id\)\)result\)\(@\{@"success":@NO,@"message":TIOMethodHookBlockedMessage\}\);return YES;\}\n    allowed\(call,result\);/);
 // Observers and the prior method run only inside `allowed`, i.e. after the guard let the call through.
 const allowed=body.indexOf('^(id forwarded,id reply){');assert.ok(allowed>0);
 for(const s of ['TIOGlassesLogBlockCall(forwarded)','TIOProtocolObserveCall(','TIOTodoObserveSnapshotMessage(','PriorMethod(self,cmd,forwarded,reply);'])assert.ok(body.indexOf(s)>allowed,s);
 assert.equal([...body.matchAll(/PriorMethod\(/g)].length,1);
 // Runtime evidence: MethodHook records a stock rayneonet call before the guard stage can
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
 // The install resolves both targets through the tested check and swaps nothing on failure.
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
 assert.deepEqual(callers,{'BatteryInfoUI.m':1,'BoardSend.m':1,'ClenchLabUI.m':1,'FlashDumpUI.m':1,'GlassesLockUI.m':1,'GlassesShellSend.m':1,'GlassesShotSend.m':1,'HeadingProbeSend.m':1,'LanguageFlagRuntime.m':1,'MediaRuntime.m':3,'RemindersRuntime.m':1});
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
  'BoardSend.m':'board','ClenchLabUI.m':'clench','FlashDumpUI.m':'flashCopy','GlassesShellSend.m':'glassesShell','GlassesShotSend.m':'screenshot','HeadingProbeSend.m':'headingProbe','LanguageFlagRuntime.m':'glassesLanguage','MediaRuntime.m':'music','RemindersRuntime.m':'reminders','BatteryInfoUI.m':'SenderOf(data)','GlassesLockUI.m':'SenderOf(data)'};
 const used={};
 for(const [f,t] of text)if(f!=='ProtocolContext.m'&&f!=='ProtocolContext.h')for(const m of t.matchAll(/\bTIOProtocol(?:Plugin|SendBusiness)\((SenderOf\(data\)|[^),]*)/g))(used[f]??=new Set()).add(m[1]);
 assert.deepEqual(Object.fromEntries(Object.entries(used).map(([f,s])=>[f,[...s]])),Object.fromEntries(Object.entries(feature).map(([f,n])=>[f,[n.includes('(')?n:'TIOFeature_'+n]])));
 assert.match(text.get('BatteryInfoUI.m'),/q\.op==TBQ_OP_LIMIT\?TIOFeature_chargeLimit:TIOFeature_battery;/);
 assert.match(text.get('GlassesLockUI.m'),/q\.op==TLK_OP_MOTION_ON\?TIOFeature_stayUnlocked:TIOFeature_lock;/);
 // Those that follow RayNeo's messages, and every other reader that a message could wake, ask for their feature's name in the hook
 // (tests/FeaturesOffHookTests.m runs it with one name on at a time).
 const hookText=text.get('GlassesChannelHook.m');
 for(const [n,call] of [['cards','TIOA2UIObserveCall'],['crashRecord','TIOGlassesLogObserveCall'],['sensorLog','TIOSyslogObserveCall'],['captions','TIOSubtitleObserveCall'],['glassesLanguage','TIOLanguageFlagObserveCall']])
  assert.ok(hookText.split(call+'(').length===2&&hookText.includes(`if(TIOFeatureOn(TIOFeature_${n}))${call}(plugin,method,args);`),call);
 assert.match(hookText,/TIOProtocolObserveCall\(self,method,args\);ObserveCall\(self,method,args\);/);
}
// The name of the running firmware is for display. The files that install firmware or decide about it don't ask for it, and the table of
// build codes has one reader, so no check can come to rest on the name.
test('the running firmware\'s name reaches only the two pages that show it',()=>{
 const text=senderSources(),files=re=>[...text].filter(([,t])=>re.test(t)).map(([f])=>f).sort();   // comments count too
 assert.deepEqual(files(/\bTIO_KNOWN_BUILDS\b/),['FirmwareNames.h','FirmwareNames.m','FirmwarePins.h']);
 assert.deepEqual(files(/\bTIOFirmwareShown\(/),['FirmwareNames.h','FirmwareNames.m','OTAWizardLook.m','TDPhoneUI.m']);
 assert.deepEqual(files(/\bTIOFirmwareShownIn\(/),['ExperimentalOTAUI.m','FirmwareNames.h','FirmwareNames.m']);   // the preview's glasses
 assert.deepEqual(files(/\bcurrentBuild\b/),['FirmwareNames.h','OTAWizardLook.m','TDPhoneRun.h','TDPhoneRun.m','TDPhoneUI.m']);
 // On the firmware page it is drawn into the card and goes nowhere else: not into the wizard's inputs, which its checks read.
 const page=text.get('ExperimentalOTAUI.m');
 assert.deepEqual(files(/\bTIOOTALookFirmware\(/),['ExperimentalOTAUI.m','OTAWizardLook.h','OTAWizardLook.m']);
 assert.equal(page.split('TIOOTALookFirmware(').length,2);assert.equal(page.split('GlassesFirmware(').length,2);
 assert.match(page,/\n    NSString \*firmware=stage==0\?GlassesFirmware\(\):@"";\n/);
});
// The dashboard's layout: one place hands its bytes over, behind the checks that nothing is sent during an update or to glasses that did not say
// that they take one, and RayNeo's own widget list is only read.
test('the dashboard layout leaves the phone in one place, and nothing of it writes the widget list',()=>{
 const text=senderSources(),board=[...text].filter(([f])=>/^Board/.test(f));assert.ok(['BoardSend.m','BoardLink.m','BoardWidgets.m'].every(f=>text.has(f)));
 assert.deepEqual(board.filter(([,t])=>/\bTIOProtocol(SendBusiness|Deliver|Plugin|Route|StatusPlugin)\(/.test(t)).map(([f])=>f),['BoardSend.m']);
 assert.match(text.get('BoardSend.m'),/\nstatic BOOL Deliver\(NSData \*wire\)\{\n if\(!NSThread\.isMainThread\|\|!Allowed\(\)\|\|TIOBoardAbilityNow\(\)!=TIOBoardAbilityReady\)return NO;\n[^\n]*\n[^\n]*&&!TIOBoardWidgetsIsQuestion\(wire\)\)return NO;\n return TIOProtocolSendBusiness\(TIOFeature_board,15,wire\);\n\}\n/);
 for(const [f,t] of board)assert.doesNotMatch(t,/dashboard_update/,f);
 assert.deepEqual([...text].filter(([,t])=>/\bTDGlassesCapsRefresh\(\)/.test(t)&&/\bTIOBoard/.test(t)).map(([f])=>f),['BoardSend.m']);   // the pages ask through it
});
test('the list of senders: 17 places, 13 callers of the shared one, two users of the status connection',()=>checkSenders(senderSources()));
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
 assert.equal(copies,30);   // 17 uses of the connection, 13 of the shared function
 // And one in which a file looks at the glasses that are connected, known or not.
 const allowed=['Addon.m','GlassesVersion.m','TDPhoneBridge.m'];copies=0;
 for(const [f,t] of text){
  if(f.startsWith('ProtocolContext.')||allowed.includes(f)||!/\bTIOProtocolDevice\(\)/.test(t))continue;
  const copy=new Map(text);copy.set(f,t.replace(/\bTIOProtocolDevice\(\)/,'TIOProtocolConnectedDevice()'));copies++;
  assert.throws(()=>checkSenders(copy),e=>[e.message,JSON.stringify(e.actual??'')].join().includes(f),f);
 }
 assert.equal(copies,31);   // InstallerCheck.m names it in a comment; GlassesShellUI.m is one
});
// Developer's (i) lists what the custom model gets. No feature gives it create_todo (Addon.m sets createTodo only with todoCreate).
test('the help on model tools names no to-do tool while no build has one',()=>{
 assert.match(fs.readFileSync(new URL('./FeatureList.h',import.meta.url),'utf8'),/\n    X\(todoCreate, +NO\)/);
 const help=fs.readFileSync(new URL('./i18n/strings.jsonl',import.meta.url),'utf8').split('\n').filter(Boolean).map(l=>JSON.parse(l)).find(e=>e.key==='hub.info.topic.tools');
 for(const t of [help.en,help.zh]){assert.match(t,/knowledge_query[\s\S]*web_search/);assert.doesNotMatch(t,/create_todo|to-do|待办/i);assert.equal(t.split('%@').length,2);}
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
 // A question without an answer is no proof of RayNeo's own firmware: it offers the list back, and nothing else reads it, no flash check either.
 assert.deepEqual([...senderSources()].filter(([,t])=>/\bTDGlassesSilent\(/.test(t)).map(([f])=>f).sort(),['RemindersRuntime.m','TDPhoneBridge.h','TDPhoneBridge.m']);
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
 // No call is held back and sent later: the prior method runs in one place.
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
// A package run builds the addon itself, so a stale build/mapkit dylib is never packaged.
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
 const guard=pos('run_logged full-host-guard full_host_guard "$ADDON"\n# The tag rule');
 const copy=pos('cp -p "$ADDON" "$LOG_DIR/addon/TurboIOPrivateAddon.dylib"\nADDON=$LOG_DIR/addon/TurboIOPrivateAddon.dylib');
 assert.ok(sourced<scrub&&scrub<remove&&remove<build&&build<built&&built<check&&check<copy&&copy<buildOnly&&buildOnly<sign&&sign<guard);
 // The signed dylib is the checked copy: its SHA-256 is checked again right before the one package.mjs run.
 assert.equal([...wrapper.matchAll(/run_logged addon-unchanged addon_unchanged\nrun_logged package node "\$ED\/package\.mjs"/g)].length,1);
 assert.equal([...wrapper.matchAll(/run_logged package node/g)].length,1);
 assert.ok(wrapper.includes("addon_sha=$(tail -n 1 \"$LOG_DIR/addon-check.log\")"));
 assert.deepEqual([...wrapper.matchAll(/^ *run_logged ([a-z-]+) [^\n]*build\.sh/gm)].map(m=>m[1]),['firmware-build','addon-build']);
 // Flag sets: the default is the gate's own build, --apple-ai keeps its earlier set; the wire log is always added.
 const gateFlags=gate.match(/build_stage\(\) \{\n  local release\n  release=\$\(newest_release listed\)\n  cd "\$ED"\n  ([^\n]*)\\\n    ([^\n]*)\\\n    ([^\n]*) bash build\.sh embedded/);assert.ok(gateFlags);
 const flags=t=>t.trim().split(/\s+/).filter(x=>x.startsWith('TIO_')).sort();
 const named=flags(gateFlags.slice(1).join(' '));assert.equal(named.filter(f=>f.startsWith('TIO_RELEASE=')).join(),'TIO_RELEASE="$release"'); // the first release, named
 const want=named.filter(f=>!f.startsWith('TIO_RELEASE='));
 const defaults=wrapper.match(/else\n  build_flags=\(([^)]*)\)\nfi/);assert.ok(defaults);
 assert.deepEqual(flags(defaults[1]),want);
 const apple=wrapper.match(/if \[\[ -n "\$apple_ai_out" \]\]; then\n  build_flags=\(([^)]*)\)/);assert.ok(apple);
 assert.deepEqual(flags(apple[1]),['TIO_APPLE_AI=1','TIO_CLASSIC_BINDINGS=1','TIO_DISPLAY_FLASH=1','TIO_DISPLAY_PHONE=1','TIO_IMAGE_RX_LAB=1','TIO_MAPKIT_ENABLED=1','TIO_OTA_FLASH_ENABLED=1']);
 assert.ok(wrapper.includes('\nbuild_flags+=(TIO_WIRE_LOG=1 TIO_RELEASE="$release")\n'));assert.match(wrapper,/\n\[\[ \$wire_log == 1 \]\] \|\| \{ echo 'PACKAGE FAIL: [^\n]*exit 2; \}\n/);
 assert.ok(!want.includes('TIO_WIRE_LOG=1'));
 // The built addon carries the recorder.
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
  cc(wire,['-DTIO_WIRE_LOG=1',...shared,path.join(packageTestDirectory,'WireLog.m'),path.join(packageTestDirectory,'lock_codec.c'),path.join(packageTestDirectory,'heading_codec.c')]);
  cc(plain,shared);
  const check=f=>spawnSync('bash',[path.join(packageTestDirectory,'../scripts/wirelog-absent.sh'),f],{encoding:'utf8'});
  const hit=check(wire);assert.equal(hit.status,1,hit.stdout+hit.stderr);assert.match(hit.stderr,/Unexpected wire log symbol/);
  const clean=check(plain);assert.equal(clean.status,0,clean.stderr);
  const piped=spawnSync('bash',['-c','set -o pipefail; if nm "$1" | grep -q WireLog; then exit 0; else exit 1; fi','x',wire]);
  assert.equal(piped.status,1,'the piped form should miss the match here, or this test proves nothing');
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
// The REC pill and the Wire log page show what WireLog.m says about the hook (tests/WireLogHookTests.m checks those texts in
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
// The lock page's link as GlassesLockUI.m builds it. tests/GlassesLockTests.m runs the link, TIOLockFlashWatch and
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
 // The arming: known glasses only (TIOProtocolDevice is nil for others), and its three triggers.
 assert.match(ui,/open:\^BOOL\{return TIOProtocolDevice\(\)\.length>0&&TIOGlassesLockHubVisible\(\);\}/);
 const start=ui.slice(ui.indexOf('void TIOGlassesLockStart(void){'),ui.indexOf('typedef NS_ENUM(NSInteger,TIOLockRow)'));
 assert.match(start,/addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue\.mainQueue usingBlock:\^\(NSNotification \*n\)\{\(void\)n;\[Arming\(\) arm\];\}\]/);
 assert.match(start,/if\(mine==upEpoch&&TIOProtocolLinkState\(\)==TIOProtocolLinkUp\)\[Arming\(\) arm\];/);
 assert.equal(start.split('[Arming() arm]').length-1,4);assert.doesNotMatch(start,/SendMotion\(/);assert.match(start,/\(void\)FlashWatch\(\);/);
 // The worn row's line from the reply flag.
 assert.match(ui,/NSString \*state=self\.link\.known\?TIOLockMotionLineId\(m\):nil;/);
});
// Nothing else uses the Home card's battery line, so the card's levels are TIOBatteryCardLevels alone.
test('battery: the Home card reads its levels without a lineTaken switch',()=>{
 const ui=fs.readFileSync(new URL('./BatteryInfoUI.m',import.meta.url),'utf8'),addon=fs.readFileSync(new URL('./Addon.m',import.meta.url),'utf8');
 assert.match(ui,/\nvoid TIOBatteryCachedState\(NSInteger \*left,NSInteger \*right,NSString \*\*line\)\{\n TIOBatteryLink \*l=Link\(\);TIOBatteryLevels v=TIOBatteryCardLevels\(l\);/);
 assert.match(addon,/TIOBatteryCachedState\(&left,&right,&line\);/);
 // Nor does its state line outlive the glasses' answer: the card shows no time.
 assert.match(ui,/\*line=TIOBatteryLevelsLine\(l\.limitStateCurrent\?LimitStatusNow\(l\):nil,v\);/);
 for(const f of ['BatteryInfo.h','BatteryInfo.m','BatteryInfoUI.h','BatteryInfoUI.m','Addon.m'])assert.doesNotMatch(fs.readFileSync(new URL('./'+f,import.meta.url),'utf8'),/lineTaken|CardLevelsForLine/,f);
});
// The display test app has one name, in both menu layouts of the glasses and on the phone.
test('the display test app is Display Test / 显示测试 everywhere',()=>{
 const strings=fs.readFileSync(new URL('./i18n/strings.jsonl',import.meta.url),'utf8').split('\n').filter(Boolean).map(l=>JSON.parse(l));
 for(const key of ['menu.tile.cuckooDisplay','tmg4.tile.7']){const e=strings.find(e=>e.key===key);assert.deepEqual([e.en,e.zh],['Display Test','显示测试'],key);}
 for(const e of strings)assert.doesNotMatch(e.en+(e.zh??e.key),/Cuckoo Display|咕咕 ?显示/,e.key);
 const glasses=fs.readFileSync(new URL('../firmware/src/common-v1/tio_text.c',import.meta.url),'utf8');
 for(const id of ['TT_TILE_DISPLAY','TT_GRID_DISPLAY'])assert.deepEqual([...glasses.matchAll(new RegExp(`\\[${id}\\]="([^"]*)"`,'g'))].map(m=>m[1]),['Display Test','显示测试'],id);
 assert.doesNotMatch(fs.readFileSync(new URL('../firmware/src/display-runtime-v1/native_display_page.c',import.meta.url),'utf8'),/Cuckoo Display/);
});
// The glasses write 咕咕导航 without a space since TMG27; the phone's own texts match. The release
// history (RELEASE.md, README-zh.md) keeps what those releases showed.
test('the Chinese tile names have no space after 咕咕',()=>{
 const strings=fs.readFileSync(new URL('./i18n/strings.jsonl',import.meta.url),'utf8').split('\n').filter(Boolean).map(l=>JSON.parse(l));
 const zh=k=>strings.find(e=>e.key===k).zh;assert.equal(zh('menu.tile.cuckooNav'),'咕咕导航');
 const root=new URL('.',import.meta.url);
 for(const f of fs.readdirSync(root,{recursive:true}))if(/\.(m|h|c|py|jsonl)$/.test(f)&&!/^build\//.test(f))assert.doesNotMatch(fs.readFileSync(new URL(f,root),'utf8'),/咕咕 (显示|导航)/,f);
});
// On the download-only host TIOOTAFlashBlockCall delegates before any flag-dependent code.
test('download-only refusal comes first in TIOOTAFlashBlockCall and depends on no flag',()=>{
 const flash=fs.readFileSync(new URL('./ExperimentalOTAFlash.m',import.meta.url),'utf8');
 const body=flash.slice(flash.indexOf('BOOL TIOOTAFlashBlockCallSnapshot(id call,'));
 // Then a RayNeo AI version the guard does not know takes the same refusal, again before any flag.
 // Next the full host's gate, chosen before any flag-dependent code: nothing above the full-host branch reads a build flag.
 const head=body.slice(0,body.indexOf('    if(!full&&!TIOOTAFlashBuild())return NO;')).replace(/\n\s*\/\/[^\n]*/g,'');
 assert.equal(head,'BOOL TIOOTAFlashBlockCallSnapshot(id call,NSDictionary **teleprompter){\n    if(teleprompter)*teleprompter=nil;\n    if(TIOOTADownloadOnlyHost())return DownloadOnlyBlock(call,teleprompter);\n    BOOL full=TIOOTAFullHost();\n    if(!full&&TIOOTARayNeoHost())return DownloadOnlyBlock(call,teleprompter);\n');
 for(const f of ['static void ObserveDisconnect(','static BOOL Business9Call(','BOOL TIOOTAFullHost(void){']){const fn=flash.slice(flash.indexOf(f),flash.indexOf('\n}\n',flash.indexOf(f)));assert.ok(fn.length>0,f);assert.doesNotMatch(fn,/#if|TIO_[A-Z_]+_ENABLED|TIO_DISPLAY_|TIOOTAFlashBuild/);}
 assert.match(flash,/\nBOOL TIOOTAFlashBlockCall\(id call\)\{return TIOOTAFlashBlockCallSnapshot\(call,NULL\);\}\n/);
 assert.match(flash,/\nBOOL TIOOTADownloadOnlyBlockCall\(id call\)\{return DownloadOnlyBlock\(call,NULL\);\}\n/);
 const pure=flash.slice(flash.indexOf('NSString *const TIOOTADownloadOnlyGuardMarker'),flash.indexOf('// Full host (profile ios1037 on 1.0.37/557)'));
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
 // An addon built before the businessId width check (marker 01) is refused.
 assert.match(packaging.DOWNLOAD_ONLY_GUARD_MARKER,/GUARD-04; flag-independent; businessId above 255 refused; stock teleprompter sendFile allow-listed$/);
 // An addon built before the teleprompter allow-list (marker 02) is refused.
 assert.throws(()=>packaging.validateDownloadOnlyAddon(symbols,Buffer.from('ota guard=IOS1011-DOWNLOAD-GUARD-02; flag-independent; businessId above 255 refused; business 9 refused except the empty version query')),/download_only_guard_missing:marker/);
 assert.throws(()=>packaging.validateDownloadOnlyAddon(symbols,Buffer.from('ota guard=IOS1011-DOWNLOAD-GUARD-01; flag-independent; business 9 refused except the empty version query')),/download_only_guard_missing:marker/);
 assert.throws(()=>packaging.validateDownloadOnlyAddon(symbols,undefined),/marker/);
 // An addon built before the guard covered 1.0.37 (marker 03) is refused, alone or beside 04, in either order, by the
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
 assert.match(s,/export function validateFullHostAddon\(symbols,addon\)\{\n  validateDownloadOnlyAddon\(symbols,addon\);\n/);
 // The wrapper and the gate check the same names before anything is packaged.
 const wrapper=fs.readFileSync(new URL('../scripts/turbo-package.sh',import.meta.url),'utf8'),gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8');
 for(const name of packaging.DOWNLOAD_ONLY_GUARD_SYMBOLS)assert.ok(wrapper.includes(name),name);
 for(const name of packaging.DOWNLOAD_ONLY_GUARD_SYMBOLS.filter(n=>!['_TIOOTAFlashBlockCall','_TIOInstallGlassesChannelHook'].includes(n)))assert.ok(gate.includes(name),name);
 assert.ok(wrapper.includes(packaging.DOWNLOAD_ONLY_GUARD_MARKER)&&gate.includes(packaging.DOWNLOAD_ONLY_GUARD_MARKER));
 assert.match(wrapper,/full_host_guard\(\) \{\n  local symbols name\n  download_only_guard "\$1" \|\| return 1\n/);
});
test('real addon build carries the download-only guard',t=>{
 const addon=path.join(packageTestDirectory,'build/mapkit/TurboIOPrivateAddon.dylib');if(!fs.existsSync(addon))return t.skip('build the embedded addon first');
 assert.ok(packaging.validateDownloadOnlyAddon(runFixtureCommand('/usr/bin/nm',['-g',addon],{encoding:'utf8',maxBuffer:64*1024*1024}),fs.readFileSync(addon)));
});
// The export panel reads Auto Update and never writes RayNeo's preferences.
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
// The full host gate check (validateFullHostAddon): the download-only guard, the flag-independent full-host gate (its marker and
// the functions it names) and the wire log are required, in the packager and in the wrapper.
test('full host gate check: the download-only guard, the full-host gate and the wire log are required',()=>{
 const check=packaging.validateFullHostAddon,names=[...packaging.DOWNLOAD_ONLY_GUARD_SYMBOLS,...packaging.FULL_HOST_GUARD_SYMBOLS],list=n=>n.map(x=>'0000000000000000 T '+x).join('\n');
 const symbols=list([...names,'_TIOWireLogStart']),addon=Buffer.from('x\0'+packaging.DOWNLOAD_ONLY_GUARD_MARKER+'\0'+packaging.FULL_HOST_GUARD_MARKER+'\0');
 assert.ok(check(symbols,addon));
 for(const n of names)assert.throws(()=>check(list([...names.filter(x=>x!==n),'_TIOWireLogStart']),addon),new RegExp('guard_missing:'+n+'$'),n);
 for(const other of [[],['_TIOWireLogStartLater']])assert.throws(()=>check(list([...names,...other]),addon),/^Error: wire_log_required$/);
 assert.throws(()=>check(symbols,Buffer.from(packaging.DOWNLOAD_ONLY_GUARD_MARKER)),/full_host_guard_missing:marker/);
 assert.throws(()=>check(symbols,Buffer.from(packaging.FULL_HOST_GUARD_MARKER)),/download_only_guard_missing:marker/);
 // An older addon (the arm markers, no full-host gate marker) is refused.
 const c20=Buffer.from('x\0'+packaging.DOWNLOAD_ONLY_GUARD_MARKER+'\0ota guard=FULL-DISARM-01; flag-independent\0ota guard=FULL1021-ARM-01\0');
 assert.throws(()=>check(symbols,c20),/full_host_guard_missing:marker/);
 // The native marker is the packager's string; the wrapper and the gate check the same names and marker.
 assert.ok(fs.readFileSync(new URL('./ExperimentalOTAFlash.m',import.meta.url),'utf8').includes('TIOOTAFullHostGuardMarker=@"'+packaging.FULL_HOST_GUARD_MARKER+'"'));
 const wrapper=fs.readFileSync(new URL('../scripts/turbo-package.sh',import.meta.url),'utf8'),gate=fs.readFileSync(new URL('../scripts/turbo-gate.sh',import.meta.url),'utf8');
 for(const n of packaging.FULL_HOST_GUARD_SYMBOLS){assert.ok(wrapper.includes(n),n);assert.ok(gate.includes(n),n);}
 assert.ok(wrapper.includes(packaging.FULL_HOST_GUARD_MARKER)&&gate.includes(packaging.FULL_HOST_GUARD_MARKER));
 assert.doesNotMatch(wrapper,/ARM-0|DISARM|_TIOOTAFlashArm|_TIOOTAArm/);assert.doesNotMatch(gate,/ARM-0|DISARM|_TIOOTAFlashArm|_TIOOTAArm|_TIOExperimentalOTAMemberCount/);
});
test('packager source: the build patches its own offsets, writes its profile marker and checks its pinned output',()=>{
 const s=fs.readFileSync(new URL('./package.mjs',import.meta.url),'utf8'),before=(a,b)=>assert.ok(s.indexOf(a)>0&&s.indexOf(a)<s.indexOf(b),a);
 before('validateResearchPair(symbols,release.name,firmware,release);validateStockPackage(stockFirmware,release);','fs.mkdirSync(destination');
 before('validateReleaseAddon(addon,release);validateFullHostAddon(symbols,addon);','fs.mkdirSync(destination');
 assert.match(s,/patchOTARoute\(fs\.readFileSync\(image\),host\.routeProfile\)\.output/);
 assert.match(s,/host\.stripStaleSignature\?\['--strip-stale-signature'\]:\[\]/);
 assert.match(s,/\n    run\('plutil',\['-insert','TIOHostProfile','-string',host\.hostProfileMarker,plist\]\);/);
 assert.doesNotMatch(s,/TIOExperimentalOTAQueryRouting|routingMarker|flashArmed|captureBeforeArming/);
 assert.match(s,/plist\.TIOHostProfile!==host\.hostProfileMarker\|\|plist\.TIOExperimentalOTABuild!==release\.name\|\|plist\.UISupportedDevices!==undefined\)throw Error\('full_host_bundle_mismatch'\)/);
 assert.match(s,/const output=routeProfile\(host\.routeProfile\)\.outputSHA;\n\s*if\(!output\|\|digest\(fs\.readFileSync\(path\.join\(app,'Frameworks\/App\.framework\/App'\)\)\)!==output\)throw Error\('full_host_route_output_mismatch'\)/);
 before("throw Error('full_host_route_output_mismatch')","run('codesign'");
 // The two route records are read again after signing.
 const after=s.lastIndexOf("run('codesign'"),verify=s.indexOf("  verifyRoute(fs.readFileSync(path.join(app,'Frameworks/App.framework/App')),host.routeProfile);");assert.ok(after>0&&verify>after);
 // No device-model list is ever written.
 assert.doesNotMatch(s,/UISupportedDevices\.0/);
});
test('turbo-package.sh: packages the full build with the release\'s two checked ZIPs',()=>{
 const wrapper=fs.readFileSync(new URL('../scripts/turbo-package.sh',import.meta.url),'utf8');
 const branch=wrapper.slice(wrapper.indexOf('\nfull_profile=ios1037\n'),wrapper.indexOf('\nactive=timings'));
 assert.ok(branch.length>1000);
 assert.match(branch,/run_logged full-host-guard full_host_guard "\$ADDON"/);
 assert.match(branch,/--host "\$full_profile" --app "\$TURBO_APP1037"/);assert.match(branch,/ --firmware "\$firmware" --stock-firmware "\$stock_firmware" --release "\$release" /);
 assert.match(branch,/assert profile=='ios1037', 'unknown full host profile'\n/);assert.match(branch,/\nassert pins\['stockBase'\]=='1\.0\.7\.22', /);assert.doesNotMatch(branch,/routing/);
 // Without --release the build is the only release in releases.json (several: --release required). Both ZIPs are the checked
 // ones of releases.json, and the release must list the host.
 assert.doesNotMatch(wrapper,/release_built_for default|release:-default|'firmware-pins\.json'/);
 assert.match(wrapper,/if len\(names\)!=1: sys\.exit\("several releases in releases\.json: pass --release cN"\)/);
 assert.match(wrapper,/\nrelease_built_for "\$release" "\$host" \|\| \{[^\n]*exit 2; \}\n/);assert.match(wrapper,/\n    firmware=\$\(python3 -I "\$PINS" --resolve "\$release" --inputs "\$TURBO_INPUTS"\) \|\| \{[^\n]*exit 1; \}\n/);
 assert.match(wrapper,/\nstock_firmware=\$\(python3 -I "\$PINS" --resolve "\$release" --package "\$stock_label" --inputs "\$TURBO_INPUTS"\) \|\| \{[^\n]*exit 1; \}\n/);
 assert.match(wrapper,/sys\.argv\[3\] in r\["hosts"\]/);
 assert.match(wrapper,/if \[\[ \$build_only == 1 \]\]; then\n  run_logged full-host-guard full_host_guard "\$ADDON"\n/);
 for(const n of packaging.FULL_HOST_GUARD_SYMBOLS)assert.ok(wrapper.includes(n),n);assert.ok(wrapper.includes(packaging.FULL_HOST_GUARD_MARKER));
 assert.match(branch,/'firmware-pins-'\+sys\.argv\[2\]\+'\.json'/);
 assert.match(branch,/report\['release'\]==sys\.argv\[2\]/);
 assert.match(branch,/ipa\.read\('Payload\/Runner\.app\/'\+first\)/);assert.match(branch,/\nfirst='TurboWeReadCandidate\.zip'\n/);assert.match(branch,/bundled ZIP in the signed IPA is not the release ZIP/);
 assert.match(branch,/report\['hostProfile'\]==profile and report\['flashAuthorized'\] is False, 'unexpected host profile or flash authorization'/);
 assert.match(branch,/info\.get\('TIOHostProfile'\)==profile/);
 assert.match(branch,/'UISupportedDevices' not in info/);
});

// The release configuration (releases.json, firmware/tools/phone_pins.py): C41, TMG27 first and RayNeo's own 1.0.7.22 second. A released
// entry stays as it is, whatever other release is listed beside it.
const packageOptions=(out,extra={})=>({app:'/a/Runner.app',addon:'/a/x.dylib',profile:'/a/p',out:'/a/new-out-'+out+'-'+Date.now(),identity:'a'.repeat(40),device:'device-1234',bundle:'com.rayneo.venus.pub',firmware:'/a/f.zip','stock-firmware':'/a/s.zip',host:'ios1037',release:'c41',...extra});
// A phone build refuses the whole status of glasses that set a bit it doesn't know. Its wizard then has no answer about the recovery
// backup, and the only way on is to go on unchecked. So a release text that sends the reader back over such a build says, in the app's
// own words and in this order: the check in the newer build, no restart after it, the row without an answer, and the button.
test('a way back over a phone build that cannot read the glasses\' status has the recovery backup checked before that build goes on',()=>{
 const strings=fs.readFileSync(new URL('./i18n/strings.jsonl',import.meta.url),'utf8').split('\n').filter(Boolean).map(l=>JSON.parse(l)),en=k=>strings.find(e=>e.key===k).en;
 for(const k of ['ota.look.silent','ota.look.silentKnown'])assert.match(en(k),/^No answer\b/,k);
 const steps=[en('hub.row.diagnosticsRuntime')+' must show "'+en('backup.verdict.verified')+'"',"don't restart or update the glasses",'the row '+en('ota.look.title')+' then says "No answer"','"'+en('ota.look.goOn')+'"'];
 const missing=text=>{
  const back=text.indexOf('going back starts with installing C');if(back<0||!text.includes('refuse a whole status'))return null;
  let at=back;return steps.find(step=>(at=text.indexOf(step,at))<0)??'';
 };
 const old='C42 and older refuse a whole status that has a bit they don\'t know. C43 can\'t flash TMG28, so going back starts with installing C42. ';
 assert.equal(missing(old+'Known limit: none.'),steps[0]);assert.equal(missing(old+steps.join('. ')),'');assert.equal(missing(old+[...steps].reverse().join('. ')),steps[1]);
 assert.equal(missing('C42 can\'t flash TMG27, so going back starts with installing C41.'),null);   // C41 reads TMG28's status
 const {releases}=JSON.parse(fs.readFileSync(new URL('./releases.json',import.meta.url),'utf8'));
 for(const [name,{builds}] of Object.entries(releases))assert.ok(!missing(builds),`${name}: its way back lacks: ${missing(builds)}`);
});
test('the release C41: its two packages and their pins, its host, the options and the addon release marker',async()=>{
 const m=await import('./package.mjs'),c41=m.releasePins('c41');
 assert.ok(m.releaseNames().includes('c41'));assert.deepEqual(m.releaseHosts('c41'),['1037-full']);
 // One pins file per release that lists its ZIP: no firmware-pins.json, none for a release that is not listed, and none for one whose
 // firmware is still built from the tree.
 const releases=JSON.parse(fs.readFileSync(new URL('./releases.json',import.meta.url),'utf8')).releases;
 assert.deepEqual(fs.readdirSync(new URL('.',import.meta.url)).filter(f=>/^firmware-pins.*\.json$/.test(f)).sort(),m.releaseNames().filter(n=>'zip' in releases[n].packages[0]).map(n=>`firmware-pins-${n}.json`).sort());
 for(const bad of ['c99','c20','c38','c39','c40','C41','default','default ','../c41','','__proto__',null,1]){assert.throws(()=>m.releasePins(bad),/unknown_release/);assert.throws(()=>m.releaseHosts(bad),/unknown_release/);}
 assert.deepEqual(m.releasePackages(c41).map(e=>[e.name,e.kind,e.resource,e.zipBytes,e.zipSHA256]),[
  ['TMG27','TMG','TurboWeReadCandidate.zip',11104081,'2ab6d60e84c97d4ddc47d7fb12be660fb079a6a0032187cc7b2cfeefba04b602'],
  ['STOCK-1.0.7.22','STOCK','TurboStockFirmware.zip',10720077,'2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b']]);
 assert.deepEqual([c41.release,c41.name,c41.zipBytes,c41.stockBase,c41.otaVersion,c41.folder,c41.hosts],['c41','TMG27',11104081,'1.0.7.22','Strix OS 1.0.7.22','Strix_OS_1.0.7.22',['1037-full']]);
 assert.deepEqual([c41.feedVersionName,c41.feedVersionCode],['0100070022',100070022]);
 // TMG27 only for glasses on 1.0.7.22; the stock package also for those on 1.0.6.11.
 assert.deepEqual([c41.acceptOsVersions,c41.acceptQueryCodes],[['Strix OS 1.0.7.22'],['01.00.07.0022']]);
 assert.equal(m.stockPackage(c41),m.releasePackages(c41)[1]);assert.deepEqual(m.stockPackage(c41).acceptOsVersions,['Strix OS 1.0.6.11','Strix OS 1.0.7.22']);
 // Always a TMG build first and RayNeo's own firmware of the same base second, each under its own resource name.
 const tmg27=c41.packages[0],stock22=c41.packages[1],top=e=>({name:e.name,zipSHA256:e.zipSHA256,zipBytes:e.zipBytes});
 for(const [why,bad] of Object.entries({
  'no package':{...c41,packages:[]},
  'the TMG package alone':{...c41,packages:[tmg27]},
  'the stock package alone':{...c41,...top(stock22),packages:[stock22]},
  'the stock package first':{...c41,packages:[stock22,tmg27]},
  'the same with the stock package at the top level':{...c41,...top(stock22),packages:[stock22,tmg27]},
  'two TMG packages':{...c41,packages:[tmg27,tmg27]},
  'three packages':{...c41,packages:[tmg27,stock22,stock22]},
  'the stock package of another base':{...c41,packages:[tmg27,{...stock22,name:'STOCK-1.0.6.11'}]},
  'another base':{...c41,stockBase:'1.0.6.11'},
  'the stock package under the TMG resource name':{...c41,packages:[tmg27,{...stock22,resource:'TurboWeReadCandidate.zip'}]},
  'another ZIP at the top level':{...c41,zipSHA256:'0'.repeat(64)},
  'another first ZIP':{...c41,packages:[{...tmg27,zipSHA256:'0'.repeat(64)},stock22]}}))assert.throws(()=>m.releasePackages(bad),/release_packages_invalid/,why);
 // Options: both ZIPs; either missing is refused, and so is a host or a release that is not there.
 const base=packageOptions('c41');
 m.validateOptions(base);m.validateOptions({...base,'experimental-ota':'TMG27'});
 assert.throws(()=>m.validateOptions({...base,'experimental-ota':'TMG26'}),/^Error: only_exact_tmg27_supported$/);
 for(const firmware of [undefined,'f.zip'])assert.throws(()=>m.validateOptions({...base,firmware}),/^Error: exact_host_and_firmware_resource_required$/);
 for(const stock of [undefined,'s.zip'])assert.throws(()=>m.validateOptions({...base,'stock-firmware':stock}),/^Error: stock_firmware_resource_required$/);
 assert.throws(()=>m.validateOptions({...base,host:undefined}),/^Error: host_required$/);
 for(const host of ['ios107','ios1011','ios1021','ios1021-download'])assert.throws(()=>m.validateOptions({...base,host}),/^Error: unknown_host_profile$/);
 for(const release of ['c39','c40','c99'])assert.throws(()=>m.validateOptions({...base,release}),/^Error: unknown_release$/);
 // The addon names C41 and both packages; without the stock package's marker, or with another ZIP or release in it, it is refused.
 const tail='Strix OS 1.0.7.22; target Strix OS 1.0.7.22',addon=(...parts)=>Buffer.from('x\0'+parts.join(tail)+tail+'\0y');
 assert.ok(m.releaseMarker(c41).startsWith('ota release=c41; firmware=TMG27; zip=2ab6d60e'));
 assert.ok(m.validateReleaseAddon(addon(m.releaseMarker(c41),m.packageMarker(stock22)),c41));
 for(const parts of [[m.releaseMarker(c41)],[m.releaseMarker(c41),m.packageMarker({...stock22,zipSHA256:'0'.repeat(64)})],[m.releaseMarker({...c41,zipSHA256:'0'.repeat(64)}),m.packageMarker(stock22)],[m.releaseMarker({...c41,release:'c40'}),m.packageMarker(stock22)]])
  assert.throws(()=>m.validateReleaseAddon(addon(...parts),c41),/addon_release_mismatch/);
 assert.throws(()=>m.validateResearchPair('_TIOMenuLayoutController OBJC_CLASS_$_TIORoadMap',c41.name,Buffer.alloc(c41.zipBytes),c41),/navs3_firmware_identity_mismatch/);
 assert.throws(()=>m.validateStockPackage(Buffer.alloc(stock22.zipBytes),c41),/stock_firmware_identity_mismatch/);
});
// The same functions with a release list of one, and of three (two for this host and one that is not), each in a copy of the packager.
test('the only release needs no name; with several, each build names its own, on its own host',async()=>{
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'package-releases-')),read=f=>JSON.parse(fs.readFileSync(new URL('./'+f,import.meta.url),'utf8'));
 try{
  for(const sub of ['.','local-translation','apple-ai']){const from=path.join(packageTestDirectory,sub);fs.mkdirSync(path.join(dir,sub),{recursive:true});
   for(const f of fs.readdirSync(from))if(/\.mjs$/.test(f)&&!/\.test\.mjs$/.test(f))fs.copyFileSync(path.join(from,f),path.join(dir,sub,f));}
  const list=read('releases.json'),pins=read('firmware-pins-c41.json'),write=releases=>fs.writeFileSync(path.join(dir,'releases.json'),JSON.stringify({...list,releases}));
  for(const n of ['c41','c42','c43'])fs.writeFileSync(path.join(dir,`firmware-pins-${n}.json`),JSON.stringify({...pins,release:n}));
  write({c41:list.releases.c41});
  const one=await import(path.join(dir,'package.mjs')+'?one');
  assert.deepEqual(one.releaseNames(),['c41']);assert.equal(one.soleRelease(),'c41');assert.deepEqual(one.releasePins(),one.releasePins('c41'));assert.deepEqual(one.releaseHosts(),['1037-full']);
  one.validateOptions({...packageOptions('one'),release:undefined});for(const n of ['c42','c43'])assert.throws(()=>one.releasePins(n),/^Error: unknown_release$/);
  const stock=list.releases.c41.packages[1],candidate={...list.releases.c41,packages:[{label:'TMG28',acceptCurrent:['1.0.7.22']},stock]};
  write({c41:list.releases.c41,c42:list.releases.c41,c43:{...list.releases.c41,hosts:['1099-full']}});
  const m=await import(path.join(dir,'package.mjs')),base=packageOptions('several');
  assert.deepEqual(m.releaseNames(),['c41','c42','c43']);
  for(const call of [()=>m.soleRelease(),()=>m.releasePins(),()=>m.releaseHosts(),()=>m.validateOptions({...base,release:undefined})])assert.throws(call,/^Error: release_required$/);
  m.validateOptions(base);m.validateOptions({...base,release:'c42'});assert.throws(()=>m.validateOptions({...base,release:'c43'}),/^Error: release_not_built_for_host$/);
  // The pins of a run (--pins-dir) come from that folder alone, and without the option from this folder alone.
  const own=path.join(dir,'pins');fs.mkdirSync(own);
  const made=(first,second={},release='c42')=>{const packages=[{...pins.packages[0],name:'TMG28',zipBytes:5,zipSHA256:'a'.repeat(64),...first},{...pins.packages[1],...second}],{name,zipBytes,zipSHA256}=packages[0];
   fs.writeFileSync(path.join(own,`firmware-pins-${release}.json`),JSON.stringify({...pins,release,name,zipBytes,zipSHA256,packages}));};
  write({c41:list.releases.c41,c42:candidate,c43:{...list.releases.c41,hosts:['1099-full']}});made();
  assert.deepEqual([m.releasePins('c42',own).name,m.releasePins('c42',own).zipBytes],['TMG28',5]);assert.throws(()=>m.releasePins('c41',own),/^Error: unknown_release$/);
  // Pins of other packages than releases.json lists are refused from either folder: another label, another ZIP under a label that lists
  // one, and another stock ZIP.
  const other=(...a)=>assert.throws(()=>m.releasePins(...a),/^Error: pins_are_not_the_listed_release$/);
  other('c42');made({name:'TMG29'});other('c42',own);made({},{zipSHA256:'b'.repeat(64)});other('c42',own);made({},{zipBytes:1});other('c42',own);
  const {name,zipBytes,zipSHA256}=pins.packages[0];made({name,zipBytes,zipSHA256},{},'c41');assert.equal(m.releasePins('c41',own).zipSHA256,zipSHA256);
  for(const change of [{name:'TMG28'},{zipBytes:1},{zipSHA256:'a'.repeat(64)}]){made({name,zipBytes,zipSHA256,...change},{},'c41');other('c41',own);assert.throws(()=>m.validateOptions({...base,'pins-dir':own}),/^Error: pins_are_not_the_listed_release$/);}
  fs.rmSync(path.join(own,'firmware-pins-c41.json'));made();
  assert.throws(()=>m.releasePins('c42','pins'),/^Error: absolute_paths_required$/);fs.rmSync(path.join(dir,'firmware-pins-c42.json'));assert.throws(()=>m.releasePins('c42'),/^Error: unknown_release$/);
  // They are a candidate's: the commit goes with them, whole, and with nothing else.
  const commit='c'.repeat(40);m.validateOptions({...base,release:'c42','pins-dir':own,'firmware-commit':commit,'phone-commit':commit});
  for(const bad of ['','HEAD',commit.slice(1)])assert.throws(()=>m.validateOptions({...base,release:'c42','pins-dir':own,'firmware-commit':commit,'phone-commit':bad}),/^Error: phone_commit_must_be_a_full_hash$/);
  for(const bad of [{release:'c42','pins-dir':own},{'firmware-commit':commit},{release:'c42','pins-dir':own,'firmware-commit':'HEAD'},{release:'c42','pins-dir':own,'firmware-commit':''}])assert.throws(()=>m.validateOptions({...base,...bad}),/^Error: candidate_needs_pins_and_commit$/);
  assert.throws(()=>m.validateOptions({...base,release:'c42'}),/^Error: unknown_release$/);assert.throws(()=>m.validateOptions({...base,'pins-dir':own}),/^Error: unknown_release$/);
  // An addon that also carries the other release's marker is refused.
  const c41=m.releasePins('c41'),mark=n=>m.releaseMarker({...c41,release:n})+'x'+m.packageMarker(c41.packages[1])+'x\0';
  assert.ok(m.validateReleaseAddon(Buffer.from(mark('c41')),c41));
  for(const both of [mark('c41')+mark('c42'),mark('c42')+mark('c41'),mark('c42')])assert.throws(()=>m.validateReleaseAddon(Buffer.from(both),c41),/addon_release_mismatch/);
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
// The finished app holds exactly the release's two firmware ZIPs, found by what is in them.
test('the finished app holds the release\'s two firmware ZIPs and no other, under any name and in any folder',async()=>{
 const m=await import('./package.mjs'),dir=fs.mkdtempSync(path.join(os.tmpdir(),'two-firmware-')),app=path.join(dir,'Runner.app'),deep=path.join(app,'Frameworks/A.framework');
 const zip=t=>Buffer.from('PK\x03\x04 made-up '+t+' OtaFileInfo.json','latin1'),stock=zip('stock'),tmg=zip('tmg'),put=(n,b)=>fs.writeFileSync(path.join(app,n),b);
 const pins=m.releasePins('c41'),packages=pins.packages.map((e,i)=>({...e,zipBytes:[tmg,stock][i].length,zipSHA256:sha256([tmg,stock][i])})),c41={...pins,zipBytes:packages[0].zipBytes,zipSHA256:packages[0].zipSHA256,packages};
 const no=why=>assert.throws(()=>m.validateBundledFirmware(app,c41),/^Error: bundled_firmware_is_not_the_release$/,why);
 try{
  fs.mkdirSync(deep,{recursive:true});put('res.zip',Buffer.from('PK\x03\x04 a map ZIP of RayNeo','latin1'));put('notes.txt','OtaFileInfo.json');
  no('none');put('TurboStockFirmware.zip',stock);no('stock alone');
  put('TurboWeReadCandidate.zip',tmg);assert.ok(m.validateBundledFirmware(app,c41));
  for(const n of ['other.zip','picture.png','Frameworks/A.framework/x'])for(const bytes of [zip('other'),tmg,stock]){put(n,bytes);no(n);fs.rmSync(path.join(app,n));} // hidden, or the same ZIP twice
  put('TurboStockFirmware.zip',tmg);no('TMG twice');put('TurboWeReadCandidate.zip',stock);no('names changed over');
  put('TurboStockFirmware.zip',stock);no('stock twice');fs.rmSync(path.join(app,'TurboStockFirmware.zip'));no('stock under the TMG name');
  put('TurboWeReadCandidate.zip',tmg);no('TMG alone');put('TurboStockFirmware.zip',stock);assert.ok(m.validateBundledFirmware(app,c41));
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
 const s=fs.readFileSync(new URL('./package.mjs',import.meta.url),'utf8'),at=s.indexOf('\n    validateBundledFirmware(app,release);\n');
 assert.ok(at>s.indexOf('path.join(app,STOCK_RESOURCE),stockFirmware')&&at<s.indexOf("run('codesign'")); // after the last ZIP, before signing
});
// The script itself, stopped by its own checks long before a build: an empty inputs folder and made-up settings.
test('turbo-package.sh: a missing or changed release ZIP, another host or release, no wire log or no app stops the run',()=>{
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'package-entry-')),scripts=path.join(packageTestDirectory,'../scripts'),script=path.join(dir,'repo/scripts/turbo-package.sh');
 // The script beside a list with C41 alone, so that it is the newest; phone_pins.py is this repository's, with its tags and its own list.
 fs.mkdirSync(path.join(dir,'repo/ios-addon'),{recursive:true});fs.cpSync(scripts,path.dirname(script),{recursive:true});fs.symlinkSync(path.join(packageTestDirectory,'../firmware'),path.join(dir,'repo/firmware'));
 const list=JSON.parse(fs.readFileSync(path.join(packageTestDirectory,'releases.json')));fs.writeFileSync(path.join(dir,'repo/ios-addon/releases.json'),JSON.stringify({...list,releases:{c41:list.releases.c41}}));
 fs.writeFileSync(path.join(dir,'package.env'),'TURBO_PROFILE=/none\nTURBO_SIGN_ID=none\nTURBO_DEVICE=none\n');
 const logs=path.join(dir,'tmp');fs.mkdirSync(logs);
 const run=(args,env={TURBO_APP1037:'/none'})=>{const {TURBO_APP1037,...rest}=process.env;return spawnSync('bash',[script,...args,'--build-only','entry-test'],{encoding:'utf8',env:{...rest,TURBO_INPUTS:dir,TMPDIR:logs,...env}});};
 const put=(from,to)=>{fs.mkdirSync(path.dirname(path.join(dir,to)),{recursive:true});fs.copyFileSync(from,path.join(dir,to));};
 const full=['--host','1037-full','--wire-log','--release','c41'],tmg='tmg27/StrixOS-1.0.7.22-CuckooOS-TMG27-CANDIDATE-NOT-APPROVED.zip',stock='stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip';
 const stops=(want,args=full)=>{const r=run(args);assert.equal(r.status,1,r.stderr);assert.match(r.stderr,want);};
 try{
  // The TMG ZIP first; a ZIP of the right name with other bytes is no ZIP.
  stops(/PACKAGE FAIL: no checked ZIP for release c41\n/);
  put(script,tmg);stops(/does not match its pin[^\n]*\nPACKAGE FAIL: no checked ZIP for release c41\n/);
  // Then RayNeo's own ZIP in the same way. C41's ZIP is the one given for the release under test, or for a newer release the stored one.
  const own=[process.env.TIO_TEST_RELEASE_ZIP,process.env.TURBO_INPUTS&&path.join(process.env.TURBO_INPUTS,tmg)].filter(Boolean).find(f=>fs.existsSync(f)&&sha256(fs.readFileSync(f))==='2ab6d60e84c97d4ddc47d7fb12be660fb079a6a0032187cc7b2cfeefba04b602');
  if(own){put(own,tmg);stops(/PACKAGE FAIL: no checked ZIP for package STOCK-1\.0\.7\.22 of release c41\n/);
   put(script,stock);stops(/does not match its pin[^\n]*\nPACKAGE FAIL: no checked ZIP for package STOCK-1\.0\.7\.22 of release c41\n/);}
  for(const [args,want] of [[[...full.slice(0,3),'--release','c40'],/release c40 is not built for --host 1037-full/],[['--host','1037-full'],/--host 1037-full is the recorder: add --wire-log/],[['--wire-log'],/--host is required/],
   [['--host','1037','--wire-log'],/--host 1037 \(download-only\) is not packaged/],...['107','1011','1011-full','1021','1021-full'].map(h=>[['--host',h,'--wire-log'],new RegExp(`--host ${h} is no longer supported; the host is 1037-full`)])]){
   const r=run(args);assert.equal(r.status,2,args.join(' ')+r.stderr);assert.match(r.stderr,want);}
  const r=run(full,{});assert.equal(r.status,1);assert.match(r.stderr,/package\.env must set TURBO_APP1037/);
  const kept=fs.readdirSync(logs);assert.ok(kept.length>0&&kept.every(n=>n.startsWith('turbo-package-entry-test.')),kept.join());
  assert.deepEqual(kept.flatMap(n=>fs.readdirSync(path.join(logs,n))).filter(n=>n!=='harness-report.json'),[]); // nothing was built
  assert.ok(!fs.existsSync(path.join(dir,'package-logs')));
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
// Where a package run writes: the script itself in a made-up repo and inputs folder. The build, package.mjs, nm, unzip, the Xcode tools and
// codesign are stand-ins; the codesign one only notes its calls, so nothing is signed. STAND_IN_FAIL names the step that goes wrong; the
// python3 and rm stand-ins run the real tool and add what another process or a second signal does at that moment.
const packageRig=()=>{
 const root=fs.mkdtempSync(path.join(os.tmpdir(),'package-output-')),at=(...p)=>path.join(root,...p),inputs=at('inputs'),tmp=at('tmp'),calls=at('codesign-calls');
 const put=(p,text,mode=0o644)=>{fs.mkdirSync(path.dirname(at(p)),{recursive:true});fs.writeFileSync(at(p),text);fs.chmodSync(at(p),mode);};
 const names=d=>fs.readdirSync(d).sort();
 const ipa=d=>fs.readFileSync(path.join(d,'TurboIO-local-only.ipa'),'latin1').split('|').pop(); // the made-up IPA ends with its name
 for(const f of ['turbo-package.sh','clean-commit.sh','wirelog-absent.sh'])put('repo/scripts/'+f,fs.readFileSync(path.join(packageTestDirectory,'../scripts',f)));
 const releases=JSON.parse(fs.readFileSync(path.join(packageTestDirectory,'releases.json')));put('repo/ios-addon/releases.json',JSON.stringify({...releases,releases:{c41:releases.releases.c41}})); // C41 alone, so a run needs no --release
 // Two made-up release ZIPs, the pins that name them, and a phone_pins.py that prints their paths. It answers --source with STAND_IN_SOURCE
 // and notes its calls; for a build of the tree it makes the pins of that build's ZIP.
 const zips=['TMG','STOCK'].map(kind=>Buffer.from('PK\x03\x04 made-up '+kind+' OtaFileInfo.json','latin1')),packages=zips.map((b,i)=>({name:['TMG27','STOCK-1.0.7.22'][i],kind:['TMG','STOCK'][i],resource:['TurboWeReadCandidate.zip','TurboStockFirmware.zip'][i],zipBytes:b.length,zipSHA256:sha256(b)}));
 zips.forEach((b,i)=>put('zips/'+packages[i].resource,b));put('repo/ios-addon/firmware-pins-c41.json',JSON.stringify({...packages[0],stockBase:'1.0.7.22',packages}));
 const pinsCalls=at('pins-calls');
 put('repo/firmware/tools/phone_pins.py',`import hashlib,json,os,pathlib,sys
a=sys.argv[1:];open(${JSON.stringify(pinsCalls)},'a').write(' '.join(a)+'\\n')
if a[0]=='--source': print(os.environ['STAND_IN_SOURCE'])
elif a[0]=='--resolve': print(${JSON.stringify(at('zips'))}+('/TurboStockFirmware.zip' if 'STOCK-1.0.7.22' in a else '/TurboWeReadCandidate.zip'))
elif a[0]=='--check': sys.exit(os.environ['STAND_IN_FAIL']=='tag-rule')
elif a[0]=='--tree':
    out=pathlib.Path(a[a.index('--out')+1]);out.mkdir();zip=next(pathlib.Path(a[1]).glob('*.zip')).read_bytes();name=a[a.index('--release')+1]
    first={'name':'TMG28','kind':'TMG','resource':'TurboWeReadCandidate.zip','zipBytes':len(zip),'zipSHA256':hashlib.sha256(zip).hexdigest()}
    (out/('firmware-pins-'+name+'.json')).write_text(json.dumps({**first,'stockBase':'1.0.7.22','packages':[first,${JSON.stringify(packages[1])}]}));(out/'FirmwarePins.h').write_text('')
`);
 put('repo/ios-addon/build.sh',`mkdir -p "$(dirname "$0")/build/mapkit"\nprintf '%s\\n' 'ota release='"$TIO_RELEASE"'; x target Strix OS 1.0.7.22; package=STOCK-1.0.7.22; zip=x' '${packaging.DOWNLOAD_ONLY_GUARD_MARKER}' '${packaging.FULL_HOST_GUARD_MARKER}' >"$(dirname "$0")/build/mapkit/TurboIOPrivateAddon.dylib"\necho "$TIO_PINS_DIR" >'${at('build-pins')}'\n[[ -z $TIO_PINS_DIR || -f $TIO_PINS_DIR/FirmwarePins.h ]]\n`);
 put('repo/ios-addon/package.mjs',`import fs from 'node:fs';import {createHash} from 'node:crypto';import {execFileSync} from 'node:child_process';
const arg=n=>process.argv[process.argv.indexOf(n)+1],out=arg('--out'),ipa=out+'/TurboIO-local-only.ipa',fail=process.env.STAND_IN_FAIL;
fs.mkdirSync(out);fs.mkdirSync(out+'/Payload/Runner.app',{recursive:true});
fs.writeFileSync(out+'/Payload/Runner.app/Info.plist','<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>TIOHostProfile</key><string>ios1037</string></dict></plist>');
fs.copyFileSync(arg('--firmware'),out+'/Payload/Runner.app/TurboWeReadCandidate.zip');fs.copyFileSync(arg('--stock-firmware'),out+'/Payload/Runner.app/TurboStockFirmware.zip');
if(fail==='package')process.exit(1);if(fail==='link'){const fixed=process.env.TURBO_INPUTS+'/package';fs.renameSync(fixed,fixed+'-moved');fs.symlinkSync(fixed+'-moved',fixed);}if(fail==='replaced')fs.appendFileSync(process.env.TURBO_INPUTS+'/package/TurboIO-local-only.ipa','X');if(fail==='signal')process.kill(process.ppid,'SIGTERM');
fs.writeFileSync(out+'/signing-entitlements.plist','x');
execFileSync('python3',['-I','-c','import pathlib,sys,zipfile\\nout=pathlib.Path(sys.argv[1])\\nwith zipfile.ZipFile(sys.argv[2],"w") as z:\\n    z.comment=("|"+sys.argv[3]).encode()\\n    for p in sorted(out.joinpath("Payload").rglob("*")): z.write(p,p.relative_to(out))',out,ipa,process.env.STAND_IN_IPA]);
const packages=process.argv.includes('--pins-dir')?JSON.parse(fs.readFileSync(arg('--pins-dir')+'/firmware-pins-'+arg('--release')+'.json')).packages:${JSON.stringify(packages)};
const commit=process.argv.includes('--firmware-commit')&&fail!=='commit'?arg('--firmware-commit'):undefined;
fs.writeFileSync(out+'/report.json',JSON.stringify({status:'SIGNED_NOT_DEVICE_ACCEPTED',release:arg('--release'),candidate:commit!==undefined,firmwareCommit:commit,phoneCommit:fail==='phone-commit'?undefined:arg('--phone-commit'),hostProfile:arg('--host'),flashAuthorized:false,firmwareBundled:true,firmwareSHA256:packages[0].zipSHA256,packages,routePatched:true,postSigningRouteVerified:true,ipaSHA256:fail==='report'?'0':createHash('sha256').update(fs.readFileSync(ipa)).digest('hex')}));
`);
 put('bin/nm',`#!/bin/bash\nprintf '0 T %s\\n' ${[...packaging.DOWNLOAD_ONLY_GUARD_SYMBOLS,...packaging.FULL_HOST_GUARD_SYMBOLS,'_TIOWireLogStart'].join(' ')}\n`,0o755);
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
 for(const tool of ['xcodebuild','xcrun'])put('bin/'+tool,`#!/bin/bash\n[[ $STAND_IN_FAIL != edited ]] || touch '${at('repo/edited')}'\n`,0o755);
 put('inputs/profile','');fs.mkdirSync(at('inputs/Runner.app'));fs.mkdirSync(tmp);
 put('inputs/package.env',`TURBO_PROFILE='${inputs}/profile'\nTURBO_SIGN_ID=none\nTURBO_DEVICE=none\nTURBO_APP1037='${inputs}/Runner.app'\n`);
 const start=names(inputs),fixed=path.join(inputs,'package');
 const run=(ipa,args=[],fail='',env={})=>{for(const f of [calls,pinsCalls])fs.rmSync(f,{force:true});return spawnSync('/bin/bash',[at('repo/scripts/turbo-package.sh'),'--host','1037-full','--wire-log',...args,'out-test'],{encoding:'utf8',cwd:root,env:{...process.env,PATH:at('bin')+':'+process.env.PATH,TURBO_INPUTS:inputs,TMPDIR:tmp+'/',STAND_IN_IPA:ipa,STAND_IN_FAIL:fail,STAND_IN_SOURCE:'released',...env}});};
 const failed=(r,want,code=1)=>{ // a failed run names its kept logs by their full path
  assert.equal(r.status,code,r.stderr);assert.match(r.stderr,want);const dir=r.stderr.match(/^logs: (\/.*)$/m)[1];
  assert.equal(path.dirname(dir),tmp);const report=JSON.parse(fs.readFileSync(path.join(dir,'harness-report.json')));assert.equal(report.status,'FAIL');assert.equal(report.output,'');
  fs.rmSync(dir,{recursive:true});assert.deepEqual(names(tmp),[]);};
 const repo=at('repo'),git=(...a)=>runFixtureCommand('git',['-C',repo,'-c','user.name=t','-c','user.email=t@example.invalid','-c','commit.gpgsign=false',...a],{encoding:'utf8',env:Object.fromEntries(Object.entries(process.env).filter(([k])=>!k.startsWith('GIT_')))}).trim();
 // The made-up repo as a git repository, with everything in it so far committed.
 const commitAll=()=>{put('repo/.gitignore','build/\n');git('init','-q');git('config','user.name','t');git('config','user.email','t@example.invalid');git('config','commit.gpgsign','false');git('config','tag.gpgsign','false');git('add','.');git('commit','-qm','x');return git('rev-parse','HEAD');};
 return {root,at,inputs,tmp,calls,pinsCalls,put,names,ipa,start,fixed,run,failed,git,commitAll};
};
test('turbo-package.sh: one output folder, replaced only by a package that passed; --out takes a new path; --build-only leaves nothing',()=>{
 const {root,at,inputs,tmp,calls,pinsCalls,put,names,ipa,start,fixed,run,failed,git,commitAll}=packageRig(),addon=at('repo/ios-addon/build/mapkit/TurboIOPrivateAddon.dylib');
 const keep=name=>fs.cpSync(fixed,path.join(inputs,name),{recursive:true}),unsaved=/PACKAGE FAIL: \S+\/inputs\/package holds a package that no signed-\* folder beside it has, and a run without --out replaces it\. Keep it first \(cp -Rc '\S+\/inputs\/package' '\S+\/inputs\/signed-<date-time>-<name>'\), or delete it\n/;
 commitAll();git('tag','-a','app/c41','-m','x');   // the checkout of a released phone build
 try{
  // --build-only: no log, no package, no codesign call; it takes no --out.
  let r=run('',['--build-only']);assert.equal(r.status,0,r.stderr);assert.match(r.stdout,/^built \S+\/build\/mapkit\/TurboIOPrivateAddon\.dylib \(/);assert.deepEqual(names(tmp),[]);assert.deepEqual(names(inputs),start);assert.ok(!fs.existsSync(calls));
  assert.equal(run('',['--build-only','--out',at('other')]).status,2);assert.ok(!fs.existsSync(at('other')));assert.deepEqual(names(tmp),[]);
  // Two runs, one folder: the second package stands in it, without Payload, and nothing is left next to it. The first one must be kept
  // before that, byte for byte, in a signed-* folder: without it nothing is built. --build-only and --out replace nothing and don't ask.
  for(const text of ['one','two']){
   if(text==='two'){
    fs.rmSync(addon);fs.mkdirSync(path.join(inputs,'signed-0-empty'));fs.mkdirSync(path.join(inputs,'signed-0-other'));fs.writeFileSync(path.join(inputs,'signed-0-other/TurboIO-local-only.ipa'),'other');keep('copy-of-one');
    failed(run(text),unsaved);assert.equal(ipa(fixed),'one');assert.ok(!fs.existsSync(addon)&&!fs.existsSync(calls));
    for(const args of [['--build-only'],['--out',at('beside')]]){r=run(text,args);assert.equal(r.status,0,r.stderr);assert.equal(ipa(fixed),'one');}
    for(const d of ['signed-0-empty','signed-0-other','copy-of-one'])fs.rmSync(path.join(inputs,d),{recursive:true});fs.rmSync(at('beside'),{recursive:true});keep('signed-1');}
   r=run(text);assert.equal(r.status,0,r.stderr);assert.equal(r.stdout.split('\n')[0],fixed);assert.equal(ipa(fixed),text);
   assert.deepEqual(names(fixed),['TurboIO-local-only.ipa','logs','report.json','signing-entitlements.plist']);
   assert.deepEqual(names(inputs),[...start,'baseline','package',...(text==='two'?['signed-1']:[])].sort());assert.deepEqual(names(tmp),[]);
   const logs=names(path.join(fixed,'logs'));assert.ok(logs.includes('report.log')&&logs.includes('addon-flags.txt')&&!logs.includes('addon'),logs.join());
   const report=JSON.parse(fs.readFileSync(path.join(fixed,'logs/harness-report.json')));assert.equal(report.status,'PASS');assert.equal(report.output,fixed);assert.equal(report.label,'out-test');assert.ok(report.stages.length>5);
  }
  // A run that fails, early or at the last check, or is stopped, leaves the old package and removes its own folder.
  keep('signed-2');const before=names(inputs);
  failed(run('three',[],'tag-rule'),/PACKAGE FAIL: phone-pins /);assert.equal(ipa(fixed),'two');
  for(const step of ['package','codesign','unzip','report']){failed(run('three',[],step),new RegExp('PACKAGE FAIL: '+step+' '));assert.equal(ipa(fixed),'two');assert.deepEqual(names(inputs),before);}
  failed(run('three',[],'signal'),/^logs: /,143);assert.equal(ipa(fixed),'two');assert.deepEqual(names(inputs),before);
  // The fixed folder is checked again before the move: here it became a link during the run.
  failed(run('three',[],'link'),/is not a package folder of this script/);assert.ok(fs.lstatSync(fixed).isSymbolicLink());assert.equal(ipa(fixed+'-moved'),'two');
  fs.unlinkSync(fixed);fs.renameSync(fixed+'-moved',fixed);
  // And here another run put its package there, which nobody has kept yet.
  failed(run('three',[],'replaced'),unsaved);assert.equal(ipa(fixed),'twoX');assert.deepEqual(names(inputs),before);fs.rmSync(fixed,{recursive:true});fs.cpSync(path.join(inputs,'signed-2'),fixed,{recursive:true});
  // Another run that takes the folder over right after the move: this run prints its own digest and writes nothing more into the folder.
  r=run('two',[],'overlap');assert.equal(r.status,0,r.stderr);assert.ok(r.stdout.includes('\nipaSHA256 '+sha256(fs.readFileSync(path.join(fixed,'TurboIO-local-only.ipa')))+'\n'),r.stdout);
  assert.equal(fs.readFileSync(path.join(fixed,'logs/harness-report.json'),'utf8'),'other\n');
  // --out: a new path gets the package and the fixed folder stays; a path that exists is refused before codesign runs.
  r=run('three',['--out','other']);assert.equal(r.status,0,r.stderr);assert.equal(r.stdout.split('\n')[0],fs.realpathSync(root)+'/other');assert.equal(ipa(at('other')),'three');assert.equal(ipa(fixed),'two');
  fs.mkdirSync(at('empty'));fs.symlinkSync(at('nowhere'),at('link'));fs.writeFileSync(at('file'),'');
  for(const taken of ['other','empty','empty/','link','file']){failed(run('four',['--out',at(taken)]),/PACKAGE FAIL: output already exists\n/);assert.ok(!fs.existsSync(calls),taken);}
  // A path that is taken only just before the move is refused too, and so is one inside the fixed folder, which the next run would replace.
  failed(run('four',['--out',at('late')],'late'),/PACKAGE FAIL: cannot move the package to /);assert.deepEqual(names(at('late')),['notes.txt']);fs.rmSync(at('late'),{recursive:true});
  for(const inside of ['mine','logs/mine']){failed(run('four',['--out',path.join(fixed,inside)]),/PACKAGE FAIL: --out is inside /);assert.ok(!fs.existsSync(calls),inside);}
  failed(run('four',['--out',at('nowhere/x')]),/the folder that --out goes into does not exist/);
  assert.equal(ipa(at('other')),'three');assert.deepEqual(names(at('empty')),[]);assert.deepEqual(names(root),['bin','build-pins','empty','file','inputs','link','other','pins-calls','repo','tmp','zips']);
  // The fixed folder is replaced only when it is a real folder with a package in it.
  fs.renameSync(fixed,at('moved'));fs.symlinkSync(at('moved'),fixed);failed(run('four'),/is not a package folder of this script/);assert.ok(!fs.existsSync(calls));assert.equal(ipa(at('moved')),'two');
  fs.unlinkSync(fixed);
  for(const file of ['notes.txt','report.json','TurboIO-local-only.ipa']){
   fs.mkdirSync(fixed);fs.writeFileSync(path.join(fixed,file),'mine');failed(run('four'),/is not a package folder of this script/);assert.ok(!fs.existsSync(calls));assert.deepEqual(names(fixed),[file]);fs.rmSync(fixed,{recursive:true});}
  // With two releases for this host a build names its own, and a release for another host is refused; nothing is built before that.
  const list=JSON.parse(fs.readFileSync(at('repo/ios-addon/releases.json'),'utf8'));fs.rmSync(addon);
  list.releases.c42=list.releases.c41;list.releases.c40={...list.releases.c41,hosts:['1099-full']};put('repo/ios-addon/releases.json',JSON.stringify(list));
  failed(run('',['--build-only']),/PACKAGE FAIL: no single release to build for this host; pass --release cN\n/,2);
  failed(run('',['--release','c40','--build-only']),/PACKAGE FAIL: release c40 is not built for --host 1037-full/,2);assert.ok(!fs.existsSync(addon));
  r=run('',['--release','c42','--build-only']);assert.equal(r.status,0,r.stderr);assert.match(r.stdout,/, release c42\)\n$/);
 }finally{fs.rmSync(root,{recursive:true,force:true});}
});
// A release whose firmware is not released: the same made-up repo as a git repository, whose stand-in firmware build writes a ZIP that
// follows from the commit it is given.
test('turbo-package.sh: a candidate is built by the run from the clean commit that the last gate passed on, and no stored ZIP is read',()=>{
 const {root,at,inputs,calls,pinsCalls,put,names,ipa,fixed,run,failed,git,commitAll}=packageRig(),repo=at('repo'),gate=at('repo/ios-addon/build/gate');
 const name='StrixOS-TMG28.zip',built=c=>'PK\x03\x04 made-up tree '+c+' OtaFileInfo.json';
 put('repo/firmware/RELEASE','TMG28\n');put('repo/firmware/build.py',`print('${name}')\n`);
 put('repo/firmware/toolchain/build.sh',`[[ $# == 3 && $2 == --ref ]] && mkdir "$1" && cd "$1" && printf 'PK\\003\\004 made-up tree %s OtaFileInfo.json' "$3" >${name} && echo {} >audit.json && echo 0 >identity.sha256
[[ $STAND_IN_FAIL != moved ]] || git -C '${repo}' commit -q --allow-empty -m moved
[[ $STAND_IN_FAIL != changed ]] || touch '${repo}/new-file'
[[ $STAND_IN_FAIL != firmware-build ]]
`);
 const list=JSON.parse(fs.readFileSync(at('repo/ios-addon/releases.json')));list.releases.c42={...list.releases.c41,packages:[{label:'TMG28'},list.releases.c41.packages[1]]};put('repo/ios-addon/releases.json',JSON.stringify(list));
 commitAll();
 const go=(args=[],fail='',env={})=>run('own',['--release','c42',...args],fail,{STAND_IN_SOURCE:'tree',...env});
 // What a gate run leaves: its report with the commit that it tested, its build of the tree, and the pins that it made from that build for the release it tested.
 const passed=(report={status:'PASS',level:'candidate'},zip=built(git('rev-parse','HEAD')),tested='c42')=>{fs.rmSync(gate,{recursive:true,force:true});if(report)put('repo/ios-addon/build/gate/report.json',JSON.stringify({commit:git('rev-parse','HEAD'),...report}));
  if(zip!==null){put('repo/ios-addon/build/gate/fw-build/'+name,zip);if(tested)runFixtureCommand('python3',[at('repo/firmware/tools/phone_pins.py'),'--tree',path.join(gate,'fw-build'),'--release',tested,'--out',path.join(gate,'pins')]);}};
 const clean=()=>{assert.deepEqual(names(at('repo/ios-addon/build')).filter(n=>n.startsWith('candidate.')),[]);assert.ok(!fs.existsSync(calls)||!/--force/.test(fs.readFileSync(calls,'utf8')));};
 const stops=(want,args,fail,env,code=1)=>{failed(go(args,fail,env),want,code);clean();assert.ok(!fs.existsSync(fixed));};
 // A ZIP under the name that such a release would have in $TURBO_INPUTS: never read, so never in the package.
 put('inputs/tmg28/'+name,'PK\x03\x04 made-up old candidate OtaFileInfo.json');fs.chmodSync(at('inputs/tmg28/'+name),0);
 try{
  passed();const head=git('rev-parse','HEAD'),end=`CANDIDATE TMG28 built from commit ${head}, not released\n`;
  // --build-only runs the same whole path; the package holds the ZIP that this run built.
  let r=go(['--build-only']);assert.equal(r.status,0,r.stderr);assert.ok(r.stdout.endsWith(end),r.stdout);clean();assert.ok(!fs.existsSync(fixed));
  r=go();assert.equal(r.status,0,r.stderr);assert.ok(r.stdout.endsWith(end),r.stdout);clean();assert.equal(ipa(fixed),'own');
  const bundled=runFixtureCommand('/usr/bin/unzip',['-p',path.join(fixed,'TurboIO-local-only.ipa'),'Payload/Runner.app/TurboWeReadCandidate.zip'],{encoding:'latin1'});assert.equal(bundled,built(head));
  const logs=path.join(fixed,'logs');for(const f of ['audit.json','identity.sha256','firmware-commit.txt','pins'])assert.ok(names(logs).includes(f),f);assert.equal(fs.readFileSync(path.join(logs,'firmware-commit.txt'),'utf8'),head+'\n');
  const report=JSON.parse(fs.readFileSync(path.join(fixed,'report.json')));assert.deepEqual([report.candidate,report.firmwareCommit,report.phoneCommit],[true,head,head]);assert.ok(r.stdout.includes(`\nphone code: commit ${head}: the last full gate run passed on it\n`),r.stdout);
  const asked=fs.readFileSync(pinsCalls,'utf8').trim().split('\n');assert.ok(!asked.some(l=>l.startsWith('--resolve')&&!l.includes('STOCK-1.0.7.22')),asked.join('\n'));
  fs.rmSync(fixed,{recursive:true});passed({status:'PASS',level:'release'});assert.equal(go(['--build-only']).status,0);
  // The gate: its last full run, passed, with every check, on this very firmware.
  for(const report of [null,{status:'FAIL',level:'candidate'},{status:'RUNNING',level:'candidate'},{status:'PASS',level:'commit'},{status:'PASS'}]){passed(report);stops(/the last full gate run is |there is no report of a full gate run/);stops(/run scripts\/turbo-gate\.sh --candidate on this commit/,['--build-only']);}
  passed(undefined,null);stops(/not the one that the last full gate run tested/);passed(undefined,built(head).slice(0,-1)+'O');stops(/not the one that the last full gate run tested/);
  // The commit: a later one that changes phone code alone has the same firmware and the same pins, and no test ran on it.
  for(const commit of ['',undefined]){passed({status:'PASS',level:'candidate',commit});stops(/the last full gate run names no commit: [^\n]*\nPACKAGE FAIL: run scripts\/turbo-gate\.sh --candidate on this commit/);}
  fs.appendFileSync(at('repo/ios-addon/build.sh'),'# a later change\n');git('commit','-qam','phone code');const later=git('rev-parse','HEAD');assert.deepEqual(git('diff','--name-only',head,later).split('\n'),['ios-addon/build.sh']);
  passed({status:'PASS',level:'candidate',commit:head});for(const args of [[],['--build-only']])stops(new RegExp(`the last full gate run tested commit ${head}, not ${later}\nPACKAGE FAIL: run scripts/turbo-gate\\.sh --candidate on this commit`),args);
  passed();assert.equal(go(['--build-only']).status,0);git('reset','-q','--hard',head);
  // A report without the candidate's commit is no package.
  passed();stops(/PACKAGE FAIL: report /,[],'commit');
  // An older release of the list: its pins with this tree's code would be another app than the one that was released.
  for(const args of [[],['--build-only']]){failed(run('own',['--release','c41',...args]),/PACKAGE FAIL: this tree packages c42; check out app\/c41 to package c41\n/,2);clean();assert.ok(!fs.existsSync(fixed));}
  // The release: the gate tests the newest one, so its run may have tested another release, or another state of this one, on the same firmware.
  for(const tested of [null,'c41','c43']){passed(undefined,undefined,tested);for(const args of [[],['--build-only']])stops(/PACKAGE FAIL: the last full gate run did not test release c42 as it is now: run scripts\/turbo-gate\.sh --candidate/,args);}
  passed();fs.appendFileSync(path.join(gate,'pins/firmware-pins-c42.json'),' ');stops(/did not test release c42 as it is now/);
  // The commit: a changed or untracked file before the build, and a checkout that changes during the run.
  passed();put('repo/firmware/x','');stops(/changes or untracked files:\n\?\? firmware\/x\nPACKAGE FAIL: the firmware of release c42 is not released/);fs.rmSync(at('repo/firmware/x'));
  put('repo/firmware/RELEASE','TMG28 \n');stops(/built only from a clean commit/);git('checkout','-q','firmware/RELEASE');
  // A change that git status does not show: a file that git is told to ignore, and a commit that a local replacement gives other files.
  for(const mark of ['assume-unchanged','skip-worktree']){git('update-index','--'+mark,'ios-addon/build.sh');fs.appendFileSync(at('repo/ios-addon/build.sh'),'# changed\n');assert.equal(git('status','--porcelain'),'');
   stops(/git is told to ignore changes to these files [^\n]*\n[hS] ios-addon\/build\.sh\nPACKAGE FAIL: the firmware of release c42 is not released: it is built only from a clean commit/);git('update-index','--no-'+mark,'ios-addon/build.sh');git('checkout','-q','ios-addon/build.sh');}
  fs.appendFileSync(at('repo/ios-addon/build.sh'),'# changed\n');git('add','.');git('replace',head,git('commit-tree','-m','x',git('write-tree')));assert.equal(git('status','--porcelain'),'');
  stops(/changes or untracked files:\nM  ios-addon\/build\.sh\n/);git('replace','-d',head);git('reset','-q','--hard',head);
  stops(/PACKAGE FAIL: commit-unchanged /,[],'changed');fs.rmSync(at('repo/new-file'));stops(/PACKAGE FAIL: commit-unchanged /,['--build-only'],'changed');fs.rmSync(at('repo/new-file'));
  stops(/PACKAGE FAIL: commit-unchanged /,[],'moved');git('reset','-q','--hard',head);stops(/PACKAGE FAIL: firmware-build /,[],'firmware-build');
  // Another repository that the caller's variables name changes nothing.
  assert.equal(go(['--build-only'],'',{GIT_DIR:'/nowhere',GIT_WORK_TREE:'/nowhere'}).status,0);
  // No clear answer where the firmware comes from, and a repository that git cannot read: no build.
  for(const none of ['','released\ntree','candidate'])stops(/gave no clear answer for release c42/,[],'',{STAND_IN_SOURCE:none});
  fs.renameSync(at('repo/.git'),at('git-away'));stops(/git status failed\n/,[],'',{GIT_CEILING_DIRECTORIES:fs.realpathSync(root)});fs.renameSync(at('git-away'),at('repo/.git'));
  // --pins-dir is for the gate: only with --build-only, only for such a release, and it builds no firmware.
  put('pins/FirmwarePins.h','');
  for(const [args,want] of [[['--pins-dir',at('pins')],/--pins-dir goes only with --build-only/],[['--build-only','--pins-dir',at('none')],/no such folder for --pins-dir/]]){r=go(args);assert.equal(r.status,2);assert.match(r.stderr,want);clean();}
  stops(/the firmware of release c42 is released: leave out --pins-dir/,['--build-only','--pins-dir',at('pins')],'',{STAND_IN_SOURCE:'released'},2);
  passed(null,null);r=go(['--build-only','--pins-dir',at('pins')]);assert.equal(r.status,0,r.stderr);assert.doesNotMatch(r.stdout,/CANDIDATE/);assert.equal(fs.readFileSync(at('build-pins'),'utf8'),fs.realpathSync(at('pins'))+'\n');
  assert.deepEqual(names(inputs).filter(n=>n.startsWith('package')&&n!=='package.env'),[]);
 }finally{fs.rmSync(root,{recursive:true,force:true});}
});
// A release whose firmware is released: its ZIP is checked against its tag, and nothing in the ZIP says which phone code it is packaged with.
test('turbo-package.sh: with released firmware too, only the tag app/cN or a commit that the last gate passed on is signed',()=>{
 const {root,at,put,names,calls,ipa,fixed,run,failed,git,commitAll}=packageRig(),head=commitAll(),addon=at('repo/ios-addon/build/mapkit/TurboIOPrivateAddon.dylib');
 const passed=report=>{fs.rmSync(at('repo/ios-addon/build/gate'),{recursive:true,force:true});if(report)put('repo/ios-addon/build/gate/report.json',JSON.stringify({status:'PASS',level:'candidate',commit:head,...report}));};
 const stops=want=>{failed(run('own'),want);assert.ok(!fs.existsSync(fixed)&&!fs.existsSync(addon)&&!fs.existsSync(calls));};   // before anything is built
 const goes=rule=>{const r=run('own');assert.equal(r.status,0,r.stderr);const line=`phone code: commit ${git('rev-parse','HEAD')}: ${rule}\n`;assert.ok(r.stdout.endsWith('\n'+line),r.stdout);assert.equal(ipa(fixed),'own');
  const report=JSON.parse(fs.readFileSync(path.join(fixed,'report.json')));assert.deepEqual([report.candidate,report.firmwareCommit,report.phoneCommit],[false,undefined,git('rev-parse','HEAD')]);
  assert.equal(fs.readFileSync(path.join(fixed,'logs/phone-commit.txt'),'utf8'),line);fs.rmSync(fixed,{recursive:true});fs.rmSync(addon);fs.rmSync(calls);};
 const byGate='the last full gate run passed on it',byTag='it is the tag app/c41, so the gate was not asked';
 try{
  // No tag app/c41: the gate decides.
  const gateFirst='PACKAGE FAIL: release c41 is packaged only from the tag app/c41, or after scripts/turbo-gate\\.sh --candidate on this commit, as the last gate run\n';
  for(const [report,why] of [[null,'there is no report of a full gate run'],[{status:'FAIL'},'the last full gate run is FAIL at the candidate level'],[{level:'commit'},'the last full gate run is PASS at the commit level'],
   [{commit:''},'the last full gate run names no commit: [^\n]*'],[{commit:'d'.repeat(40)},`the last full gate run tested commit d{40}, not ${head}`]]){passed(report);stops(new RegExp(why+'\n'+gateFirst));}
  for(const level of ['candidate','release']){passed({level});goes(byGate);}
  // A change that is not committed is in no gate run and in no tag; --build-only writes no package and still builds it, as the gate itself does.
  const changed=/changes or untracked files:\n[^\n]*\nPACKAGE FAIL: release c41 is packaged only from a clean commit\n/;
  const change=()=>fs.appendFileSync(at('repo/ios-addon/build.sh'),'# changed\n'),undo=()=>git('checkout','-q','ios-addon/build.sh');
  change();stops(changed);undo();
  git('tag','-a','app/c41','-m','x');passed(null);goes(byTag);
  change();stops(changed);let r=run('',['--build-only']);assert.equal(r.status,0,r.stderr);assert.doesNotMatch(r.stdout,/phone code/);fs.rmSync(addon);undo();
  put('repo/ios-addon/new.m','');stops(changed);fs.rmSync(at('repo/ios-addon/new.m'));
  // A checkout that changes during the run, and a report that does not name the commit.
  failed(run('own',[],'edited'),/PACKAGE FAIL: commit-unchanged /);assert.ok(!fs.existsSync(fixed));fs.rmSync(at('repo/edited'));
  failed(run('own',[],'phone-commit'),/PACKAGE FAIL: report /);assert.ok(!fs.existsSync(fixed));fs.rmSync(addon);fs.rmSync(calls);
  // A later commit is not the tag, and neither is a branch of the tag's name.
  git('commit','-q','--allow-empty','-m','later');stops(new RegExp('there is no report of a full gate run\n'+gateFirst));
  git('tag','-d','app/c41');git('branch','app/c41');stops(new RegExp(gateFirst));
 }finally{fs.rmSync(root,{recursive:true,force:true});}
});
// The check that turbo-package.sh makes on the signed IPA, cut out of the script and run on made-up packages: the release's two ZIPs
// pass, and a missing, changed or further firmware ZIP stops the run, whatever its name and wherever it is.
test('turbo-package.sh: one more firmware ZIP in the signed IPA stops the run',()=>{
 const text=fs.readFileSync(new URL('../scripts/turbo-package.sh',import.meta.url),'utf8'),head='run_logged report python3 - "$OUT" "$release" "${pins_dir:-$ED}" "$full_profile" "$commit" "$phone_commit" <<\'PY\'\n',at=text.indexOf(head);
 assert.ok(at>0);const check=text.slice(at+head.length,text.indexOf('\nPY\n',at)+1),dir=fs.mkdtempSync(path.join(os.tmpdir(),'ipa-check-'));let n=0;
 const zip=t=>Buffer.from('PK\x03\x04 made-up '+t+' OtaFileInfo.json','latin1'),stock=zip('stock'),tmg=zip('tmg'),other=zip('unknown');
 const pack=`import pathlib,plistlib,sys,zipfile
out=pathlib.Path(sys.argv[1]);app=out/'Payload/Runner.app';app.joinpath('Info.plist').write_bytes(plistlib.dumps({'TIOHostProfile':sys.argv[2]}))
with zipfile.ZipFile(out/'TurboIO-local-only.ipa','w') as z:
    for p in sorted(out.joinpath('Payload').rglob('*')): z.write(p,p.relative_to(out))
`;
 const entry=(name,kind,resource,bytes)=>({name,kind,resource,zipBytes:bytes.length,zipSHA256:sha256(bytes)}),first=entry('TMG27','TMG','TurboWeReadCandidate.zip',tmg),second=entry('STOCK-1.0.7.22','STOCK','TurboStockFirmware.zip',stock);
 const phone='e'.repeat(40),run=(files,{report={},packages=[first,second],base='1.0.7.22',profile='ios1037',asked='ios1037',commit=''}={})=>{
  const out=path.join(dir,String(n++)),app=path.join(out,'Payload/Runner.app');fs.mkdirSync(app,{recursive:true});
  for(const [name,bytes] of Object.entries(files)){fs.mkdirSync(path.dirname(path.join(app,name)),{recursive:true});fs.writeFileSync(path.join(app,name),bytes);}
  runFixtureCommand('python3',['-I','-c',pack,out,profile]);
  fs.writeFileSync(path.join(out,'firmware-pins-x.json'),JSON.stringify({...packages[0],stockBase:base,packages}));
  fs.writeFileSync(path.join(out,'report.json'),JSON.stringify({status:'SIGNED_NOT_DEVICE_ACCEPTED',release:'x',candidate:false,phoneCommit:phone,hostProfile:profile,flashAuthorized:false,routePatched:true,firmwareBundled:true,firmwareSHA256:packages[0].zipSHA256,packages,postSigningRouteVerified:true,
   ipaSHA256:sha256(fs.readFileSync(path.join(out,'TurboIO-local-only.ipa'))),...report}));
  return spawnSync('python3',['-I','-c',check,out,'x',out,asked,commit,phone],{encoding:'utf8'});
 };
 const stops=(want,...args)=>{const r=run(...args);assert.equal(r.status,1,String(want));assert.match(r.stderr,want);};
 try{
  const map=Buffer.from('PK\x03\x04 a map ZIP of RayNeo','latin1'),own={'TurboWeReadCandidate.zip':tmg,'TurboStockFirmware.zip':stock},all={...own,'notes.txt':Buffer.from('OtaFileInfo.json'),'Frameworks/A.framework/map.zip':map};
  const good=run(all);assert.equal(good.status,0,good.stderr);assert.match(good.stdout,/^[0-9a-f]{64}\n$/);
  for(const name of ['other.zip','OTHER.ZIP','picture.png','Frameworks/A.framework/x','Frameworks/A.framework/other.zip'])for(const bytes of [other,stock]){
   stops(/^AssertionError: (other ZIPs in the app: |the signed IPA holds )/m,{...all,[name]:bytes});
   if(!/zip$/i.test(name)||name.includes('/'))stops(new RegExp(`holds 3 firmware ZIPs, not the 2 of the release: .*${name.replaceAll('.','\\.')}`),{...all,[name]:bytes});}
  stops(/other ZIPs in the app: [^\n]*map\.zip/,{...all,'map.zip':map}); // no ZIP of any kind beside them
  stops(/bundled ZIP in the signed IPA is not the release ZIP/,{...all,'TurboWeReadCandidate.zip':other});
  stops(/bundled ZIP in the signed IPA is not package STOCK-1\.0\.7\.22/,{...all,'TurboStockFirmware.zip':other});
  stops(/TurboStockFirmware\.zip/,{'TurboWeReadCandidate.zip':tmg});stops(/missing firmware resource/,{'TurboStockFirmware.zip':stock});
  stops(/report lists other packages/,all,{report:{packages:[]}});stops(/report names another ZIP/,all,{report:{firmwareSHA256:second.zipSHA256}});stops(/IPA digest mismatch/,all,{report:{ipaSHA256:'0'}});
  // The report says that the firmware is a candidate, and of which commit; a released one is none.
  const commit='c'.repeat(40);assert.equal(run(all,{commit,report:{candidate:true,firmwareCommit:commit}}).status,0);
  for(const [asked,report] of [[commit,{}],[commit,{candidate:true}],[commit,{candidate:true,firmwareCommit:'d'.repeat(40)}],[commit,{firmwareCommit:commit}],['',{candidate:true}],['',{candidate:true,firmwareCommit:commit}],['',{firmwareCommit:commit}]])
   stops(/the report does not say whether the firmware is a candidate, or names another commit/,all,{commit:asked,report});
  for(const phoneCommit of [undefined,'',commit])stops(/the report does not name the commit of the phone code/,all,{report:{phoneCommit}});
  // A release is always a TMG build first and RayNeo's own 1.0.7.22 second, on this host.
  for(const packages of [[first],[second],[second,first],[first,first],[first,second,second],[first,{...second,name:'STOCK-1.0.6.11'}]])stops(/a release must carry a TMG build and RayNeo's 1\.0\.7\.22 second/,all,{packages});
  stops(/release and host profile do not belong together/,all,{base:'1.0.6.11'});stops(/unexpected host profile/,all,{profile:'ios1037-download'});stops(/unknown full host profile/,all,{profile:'ios1021',asked:'ios1021'});
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
// Creating a to-do by voice is off in this app. Nothing compiles TodoRuntime.m for the host, so its source is read: the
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
// The plain build of the gate has no wire log, so the packager's own check refuses it for that alone.
test('real addon build carries the full-host gate',t=>{
 const addon=path.join(packageTestDirectory,'build/mapkit/TurboIOPrivateAddon.dylib');if(!fs.existsSync(addon))return t.skip('build the embedded addon first');
 const symbols=runFixtureCommand('/usr/bin/nm',['-g',addon],{encoding:'utf8',maxBuffer:64*1024*1024}).replaceAll(/^.* _TIOWireLogStart\n/gm,''),bytes=fs.readFileSync(addon);
 assert.throws(()=>packaging.validateFullHostAddon(symbols,bytes),/^Error: wire_log_required$/);
 assert.ok(packaging.validateFullHostAddon(symbols+'0000000000000000 T _TIOWireLogStart\n',bytes));
});
test('real 1.0.37 input: the inspected image; route patch profile ios1037 gives the pinned output; one byte off the pin is refused',t=>{
 const p=process.env.IOS1037_TEST_APP;if(!p)return t.skip('set IOS1037_TEST_APP');
 const r=fs.readFileSync(p+'/Runner'),a=fs.readFileSync(p+'/Frameworks/App.framework/App');
 const plist=JSON.parse(runFixtureCommand('plutil',['-convert','json','-o','-',p+'/Info.plist'],{encoding:'utf8'}));
 assert.equal(inspectedHost(plist,inspectMachO(r).uuid).profile,'ios1037-download');
 // The packager takes exactly this app as ios1037: its frameworks are checked too, and one changed byte is refused.
 const frameworks=Object.fromEntries(Object.keys(HOST_PROFILES.ios1037.frameworks).map(n=>[n,fs.readFileSync(p+'/Frameworks/'+n)]));
 validateHost(plist,r,a,'ios1037',frameworks);assert.throws(()=>validateHost(plist,r,a,'ios1037'),/host_framework_identity_mismatch/);
 for(const part of ['runner','app']){const bad=Buffer.from(part==='runner'?r:a);bad[4096]^=1;assert.throws(()=>validateHost(plist,part==='runner'?bad:r,part==='app'?bad:a,'ios1037',frameworks),part);}
 for(const n of Object.keys(frameworks)){const bad=Buffer.from(frameworks[n]);bad[4096]^=1;assert.throws(()=>validateHost(plist,r,a,'ios1037',{...frameworks,[n]:bad}),/host_framework_identity_mismatch/,n);}
 assert.throws(()=>validateHost({...plist,TIOHostProfile:'ios1037'},r,a,'ios1037',frameworks),/requires_original_ios1037_557/);
 for(const name of ['ios1037-download','ios1021',undefined])assert.throws(()=>validateHost(plist,r,a,name,frameworks),/unknown_host_profile/);
 const {output,report}=patch(a,'ios1037');
 assert.equal(sha256(output),routeProfile('ios1037').outputSHA);assert.equal(report.profile,'ios1037');assert.equal(report.host,'1.0.37');assert.equal(report.build,557);
 assert.deepEqual(report.changes.map(c=>c.offset),[52951584,43249952]);assert.equal(report.deviceIO,false);assert.equal(output.length,a.length);
 assert.ok(verifyRoute(output,'ios1037'));assert.throws(()=>verifyRoute(a,'ios1037'));
 for(const bad of ['ios1021',undefined]){assert.throws(()=>verifyRoute(output,bad),/Unknown route profile/);assert.throws(()=>patch(a,bad),/Unknown route profile/);}
 assert.throws(()=>patch(output,'ios1037'),/requires pinned 1\.0\.37\/557/);
 for(const at of [4096,52951584+3]){const near=Buffer.from(a);near[at]^=1;assert.throws(()=>patch(near,'ios1037'),/requires pinned 1\.0\.37\/557/,String(at));}
 let differing=0;for(let i=0;i<a.length;i++)if(a[i]!==output[i])differing++;assert.ok(differing>0&&differing<=report.changes.reduce((n,c)=>n+c.bytes,0));
});
test('real 1.0.37 input: the stale signature is stripped the same way every time, and nothing but the addon is added',t=>{
 const p=process.env.IOS1037_TEST_APP;if(!p)return t.skip('set IOS1037_TEST_APP');
 const r=fs.readFileSync(p+'/Runner'),h=inspectMachO(r),one=stripCodeSignature(r),two=stripCodeSignature(r);
 // Strip: deterministic, idempotent, removes exactly LC_CODE_SIGNATURE and its blob; the input stays as it was.
 assert.equal(one.stripped,true);assert.ok(one.output.equals(two.output));assert.equal(stripCodeSignature(one.output).stripped,false);
 assert.equal(sha256(one.output),'0e8fa7c855f8a28203b74aafb0d80f5652052909cec5ee6a1d893b295abd741b');assert.equal(sha256(r),HOST_PROFILES.ios1037.acceptedPairs[0][0]);
 const u=inspectMachO(one.output);assert.equal(u.uuid,h.uuid);assert.equal(u.count,h.count-1);assert.equal(u.encrypted,false);assert.equal(one.output.length,79594624);
 const embedded=inspectMachO(addEmbeddedLoad(one.output));assert.equal(embedded.uuid,h.uuid);assert.equal(embedded.count,h.count);
 assert.deepEqual(embedded.dependencies.filter(x=>!h.dependencies.includes(x)),['@executable_path/Frameworks/TurboIOPrivateAddon.dylib']);
});
test('real 1.0.37 input: unsigned preparation leaves App.framework byte-identical to stock',t=>{
 const p=process.env.IOS1037_TEST_APP,addon=path.join(packageTestDirectory,'build/mapkit/TurboIOPrivateAddon.dylib');
 if(!p)return t.skip('set IOS1037_TEST_APP');if(!fs.existsSync(addon))return t.skip('build the embedded addon first');
 const root=fs.mkdtempSync(path.join(packageTestDirectory,'build','h1037-prepare-'));
 try{
  // Minimal fixture copied from the real input: Info.plist, Runner, App.framework and the stale seal.
  const src=path.join(root,'src/Runner.app');fs.mkdirSync(path.join(src,'Frameworks/App.framework'),{recursive:true});fs.mkdirSync(path.join(src,'_CodeSignature'));
  for(const f of ['Info.plist','Runner','Frameworks/App.framework/App','Frameworks/App.framework/Info.plist','_CodeSignature/CodeResources'])fs.copyFileSync(path.join(p,f),path.join(src,f));
  const embed=path.join(packageTestDirectory,'macho-embed.mjs');
  assert.throws(()=>runFixtureCommand(process.execPath,[embed,src,path.join(root,'plain/Runner.app'),addon,'com.rayneo.venus.pub'],{stdio:'pipe'}),e=>/require --strip-stale-signature/.test(String(e.stderr)));
  assert.equal(fs.existsSync(path.join(root,'plain')),false);
  const out=path.join(root,'out/Runner.app');
  runFixtureCommand(process.execPath,[embed,src,out,addon,'com.rayneo.venus.pub','--strip-stale-signature'],{stdio:'pipe'});
  const [runnerSHA,appSHA]=HOST_PROFILES.ios1037.acceptedPairs[0];
  assert.equal(sha256(fs.readFileSync(path.join(out,'Frameworks/App.framework/App'))),appSHA);
  assert.equal(fs.existsSync(path.join(out,'_CodeSignature')),false);assert.ok(fs.existsSync(path.join(src,'_CodeSignature/CodeResources')));
  const runner=fs.readFileSync(path.join(out,'Runner')),report=JSON.parse(fs.readFileSync(path.join(out,'TurboIOPrivatePreparation.json'),'utf8'));
  assert.equal(stripCodeSignature(runner).stripped,false);assert.equal(inspectMachO(runner).uuid,uuid1037);
  assert.equal(report.hostImage,'1.0.37/557');assert.equal(report.hostProfile,undefined);assert.equal(report.staleSignatureRemoved,true);
  assert.equal(report.originalExecutableSHA256,runnerSHA);assert.equal(report.unsignedExecutableSHA256,sha256(stripCodeSignature(fs.readFileSync(path.join(p,'Runner'))).output));
  assert.equal(report.preparedExecutableSHA256,sha256(runner));
  const plist=plistJSON(path.join(out,'Info.plist'));
  for(const k of ['TIOExperimentalOTAQueryRouting','TIOExperimentalOTABuild','UISupportedDevices','TIOHostProfile'])assert.equal(plist[k],undefined,k);
  assert.equal(fs.existsSync(path.join(out,leakGuard.CANDIDATE_RESOURCE)),false);
 }finally{fs.rmSync(root,{recursive:true,force:true});}
});
// The installer reading may be tapped only right before the install: step 1 says nothing of it, so nobody taps while RayNeo's own
// start is still being recorded.
test('the notice after choosing who answers comes once per phone, not again after every start',()=>{
 const addon=fs.readFileSync(new URL('./Addon.m',import.meta.url),'utf8'),notice="Alert(TIOText(@\"hub.notice.takeover.title\"),TIOText(@\"hub.notice.takeover.message\"));",key='@"takeoverNoticeShown"';
 assert.ok(addon.includes(`\n    if(i&&![Prefs boolForKey:${key}]){[Prefs setBool:YES forKey:${key}];${notice}}\n`));assert.equal(addon.split('hub.notice.takeover.title').length,2);
 // Nothing sets the stored mark back, as Load does with the choice itself and with the domain that the first answered question confirms.
 assert.equal(addon.split(key).length,3);assert.match(addon,/\n            \[Prefs setInteger:0 forKey:@"mode"\];/);
});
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
// A version that was read but that the chosen package doesn't take (the snapshot's versionText) stands in the version row on steps 1 and 3, in
// full, after the text for glasses that run it already and before "read it"; the row's height follows it, and Fix stays.
test('the version row says in full which version was read when the chosen package does not take it',()=>{
 const t=fs.readFileSync(new URL('./ExperimentalOTAUI.m',import.meta.url),'utf8'),body=(from,to)=>{const i=t.indexOf(from),n=t.indexOf(to,i);assert.ok(i>0&&n>i,from);return t.slice(i,n);};
 assert.match(body('- (NSString *)versionStatus {','\n}\n'),/return TIOFormat\(@"ota\.version\.already",[^\n]*\n    if \(\[s\[@"versionText"\] length\]\) return s\[@"versionText"\];\n[^\n]*return TIOText\(@"ota\.version\.stale"\);/);
 for(const id of ['ota-check-version','ota-install-version']){
  const end=t.indexOf(`cell.accessibilityIdentifier=@"${id}";`),row=t.slice(t.lastIndexOf('title=TIOText(@"ota.check.version");',end),end);assert.ok(end>0&&row.length<900,id);
  assert.match(row,/\n\s*detail=\[self versionStatus\];\n\s*whole=\[s\[@"alreadyRuns"\] length\] \|\| \[s\[@"versionText"\] length\];\n/,id);
  assert.match(row,/\n\s*if \(!\[s\[@"alreadyRuns"\] length\] && state!=TIOOTACheckOK && !self\.actionBusy\) \[self put:\[self fixButton:TIOText\(@"ota\.fix"\) identifier:@"ota-fix-version" tag:3\] in:cell\];\n/,id);
 }
 assert.match(t,/\n    if \(whole \|\| [^\n]*\) cell\.detailTextLabel\.text=detail;/);
 assert.match(body('- (NSString *)layoutSignature {','\n}\n'),/self\.snapshot\[@"versionText"\]/);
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
// The two checks of turbo-package.sh on the addon itself, cut out of the script and run on made-up files: it is the build of the release
// asked for, with that release's stock package and the wire log, and what is signed is the very file that was checked.
test('turbo-package.sh: an addon of another release, or one that changed after its check, stops the run',()=>{
 const wrapper=fs.readFileSync(new URL('../scripts/turbo-package.sh',import.meta.url),'utf8'),part=(from,to)=>{const i=wrapper.indexOf('\n'+from),n=wrapper.indexOf(to,i);assert.ok(i>0&&n>i,from);return wrapper.slice(i,n+to.length);};
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'addon-check-')),good=(release='c41',stock='STOCK-1.0.7.22')=>`x\0ota release=${release}; firmware=TMG27; target Strix OS 1.0.7.22; package=${stock}; zip=x\0`;
 const script='release=c41 stock_label=STOCK-1.0.7.22\nnm(){ printf "%s\\n" "$SYMBOLS"; }\n'+part('addon_check() {','\n}\n')+part('addon_unchanged() {','; }\n')+'"$@"\n';
 const run=(call,text,env={})=>{const file=path.join(dir,'addon');fs.writeFileSync(file,text);return spawnSync('bash',['-uo','pipefail','-c',script,'x',call],{encoding:'utf8',env:{...process.env,ADDON:file,SYMBOLS:'0 T _TIOWireLogStart',...env}});};
 const stops=(want,...a)=>{const r=run(...a);assert.notEqual(r.status,0,String(want));assert.match(r.stderr,want);};
 try{
  const r=run('addon_check',good());assert.equal(r.status,0,r.stderr);assert.equal(r.stdout,sha256(Buffer.from(good()))+'\n');
  for(const text of [good('c410'),good()+good('c42')])stops(/addon is not release c41\n/,'addon_check',text);
  stops(/addon does not carry package STOCK-1\.0\.7\.22\n/,'addon_check',good('c41','STOCK-1.0.6.11'));
  stops(/the wire log is missing/,'addon_check',good(),{SYMBOLS:'0 T _TIOWireLogStartLater'});
  assert.equal(run('addon_unchanged',good(),{addon_sha:sha256(Buffer.from(good()))}).status,0);stops(/addon changed after its check/,'addon_unchanged',good()+'!',{addon_sha:sha256(Buffer.from(good()))});
 }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
