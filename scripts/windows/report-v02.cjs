const fs=require('node:fs'), path=require('node:path'), cp=require('node:child_process'), crypto=require('node:crypto');
const out=path.resolve(process.argv[2]||'output/RishiFy-Windows-v0.2-x64-RC2-P0-Final');
fs.mkdirSync(out,{recursive:true});
const git=(args,cwd=process.cwd())=>cp.execFileSync('git',args,{cwd,encoding:'utf8'}).trim();
const readJson=p=>fs.existsSync(p)?JSON.parse(fs.readFileSync(p,'utf8').replace(/^\uFEFF/,'')):null;
const tests=[];
for(const dir of ['core/domain/build/test-results/jvmTest','core/data/build/test-results/jvmTest','core/media/media-jvm/build/test-results/test','composeApp/build/test-results/jvmTest']){
 for(const file of fs.readdirSync(dir).filter(f=>f.endsWith('.xml'))){
  const xml=fs.readFileSync(path.join(dir,file),'utf8');
  const attributes=Object.fromEntries([...xml.match(/<testsuite\s+([^>]+)/)[1].matchAll(/([\w-]+)="([^"]*)"/g)].map(m=>[m[1],m[2]]));
  tests.push({suite:attributes.name,tests:+attributes.tests,failures:+attributes.failures,errors:+attributes.errors,skipped:+attributes.skipped,source:path.join(dir,file),timestamp:attributes.timestamp});
 }
}
const totals=tests.reduce((a,t)=>{for(const k of ['tests','failures','errors','skipped'])a[k]+=t[k];return a},{tests:0,failures:0,errors:0,skipped:0});
if(totals.failures||totals.errors||totals.skipped)throw Error('Automated verification is incomplete');
const reasons=p=> {
 if(p==='core')return 'Compared pinned core revisions separately; selective desktop implementation on an isolated core branch.';
 if(p==='.github/workflows/rishify-windows.yml')return 'Retained Windows workflow, moved its push trigger to v0.2 and added the desktop verification suites.';
 if(p.startsWith('.github/')||p.startsWith('scripts/rishify/')||p.startsWith('docs/rishify-')||p.startsWith('androidApp/'))return 'Android release/signing/CI material: not imported or modified for Windows.';
 if(p.startsWith('composeApp/src/commonMain/composeResources/values/'))return 'Imported six radio/queue strings only; retained RishiFy branding and device-login text.';
 if(p.startsWith('composeApp/src/commonMain/'))return 'Applicable UI/API improvement ported: quick EQ, queue Play Next, Refresh Radio, search-result Play Next, larger player buttons.';
 if(p==='.gitignore')return 'Kept baseline signing exclusions; added build-cache exclusion only.';
 return 'Desktop-specific difference inspected; retained Windows v0.1 storage, locking, branding, packaging and integration fixes; improved selectively.';
};
const coreReasons={
 'data/src/androidMain/kotlin/com/maxrave/data/mediaservice/MediaServiceHandlerImpl.kt':'Ported queue and radio behaviour into JVM handler; Android Media3 implementation not copied.',
 'data/src/jvmMain/kotlin/com/maxrave/data/dataStore/DataStoreManagerImpl.jvm.kt':'Retained Windows-safe protobuf preferences, locking and .rishify path; mobile revision would remove them.',
 'data/src/jvmMain/kotlin/com/maxrave/data/db/MusicDatabase.jvm.kt':'Retained .rishify database location; no schema or destructive migration changes.',
 'data/src/jvmMain/kotlin/com/maxrave/data/io/ExpectFileSystem.jvm.kt':'Retained Windows .rishify file directory.',
 'data/src/jvmMain/kotlin/com/maxrave/data/mediaservice/JvmMediaPlayerHandlerImpl.kt':'Ported cross-batch deduplication, expanded with persistent/session identity guard, bounded replenishment, moods, atomic refresh and manual queue preservation.',
 'domain/src/commonMain/kotlin/com/maxrave/domain/mediaservice/handler/MediaPlayerHandler.kt':'Ported opt-in queue/refresh API; JVM opts in; added observable mood and status.',
 'media/media-jvm/src/main/java/com/simpmusic/media_jvm/mpv/MpvPlayer.kt':'Retained bounded reconnect, cache-pause reserve and Windows reliability options.',
 'media/media-jvm/src/main/java/com/simpmusic/media_jvm/mpv/MpvPlayerAdapter.kt':'Retained source-only precaching, position recovery and stall watchdog; ported removal of redundant URL probes; added atomic queue edits.',
 'media/media3/src/main/java/com/maxrave/media3/di/Media3ServiceModule.kt':'Android-only buffering changes; Windows uses existing MPV cache and reconnect policy.',
 'media/media3/src/main/java/com/maxrave/media3/exoplayer/CrossfadeExoPlayerAdapter.kt':'Android-only network recovery; preserved and tested desktop MPV recovery equivalent.'
};
const diff=git(['diff','--name-only','origin/rishify-windows-v0.1','origin/personal-music-v0.5-mobile']).split('\n').filter(Boolean);
const coreDiff=git(['diff','--name-only','a776dfb2','d2153297'],path.resolve('core')).split('\n').filter(Boolean);
const audit={baseline:git(['rev-parse','origin/rishify-windows-v0.1']),android:git(['rev-parse','origin/personal-music-v0.5-mobile']),baselineCore:'a776dfb2ac82bca03cb8014cf0d93c75d51ee0ff',androidCore:'d215329706ff68949fba0253ff43431f375a0333',files:diff.map(file=>({file,decision:reasons(file)})),coreFiles:coreDiff.map(file=>({file,decision:coreReasons[file]||'Reviewed separately; no blind merge.'}))};
const benchmarks={
 baselineSystemJdk:readJson('output/baseline-startup-isolated/startup.json'),
 initialV02SystemJdk:readJson('output/startup-v02-initial-argfile/startup.json'),
 baselineBundledLauncher:readJson('output/baseline-launcher-corrected/startup.json'),
 preCdsV02Launcher:readJson('output/final-launcher/startup.json'),
 experimentalCdsLauncher:readJson('output/cds-launcher/startup.json'),
 interruptedPackageFinalLauncher:readJson('output/final-cds-launcher/startup.json'),
 resumedBaselineLauncher:readJson('output/baseline-launcher-verified/startup.json'),
 finalBundledLauncher:readJson('output/final-launcher-verified/startup.json'),
 finalMsiPayloadLauncher:readJson('output/msi-launcher-verified/startup.json'),
 caveats:['Fresh-profile runs are not OS-cold disk-cache benchmarks; OS caches were not flushed and the computer was not rebooted.','Main-window appearance is measured externally; it is not an automated interaction-latency benchmark.','Initial system-JDK measurements were exploratory and overlapped build activity; do not use them to claim a speedup. The actual bundled EXE samples were collected separately from build activity.','The 2–3 second interactive-UI target has not been established.']
};
const sha=p=>crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
const finalTimingKeys=['finalBundledLauncher','finalMsiPayloadLauncher','resumedBaselineLauncher'];
benchmarks.historicalRC1Summary=Object.fromEntries(finalTimingKeys.map(key=>{
 const samples=benchmarks[key];
 if(!Array.isArray(samples)||samples.length!==3||samples.some(s=>!s.launcher||!(s.mainWindowMs>0)||s.exited))throw Error('Incomplete final benchmark: '+key);
 return [key,{freshProfileMs:samples[0].mainWindowMs,warmSamplesMs:samples.slice(1).map(s=>s.mainWindowMs),warmMeanMs:samples.slice(1).reduce((n,s)=>n+s.mainWindowMs,0)/2}];
}));
benchmarks.correctedP0Launcher=readJson('output/p0-launcher-final/startup.json');
if(!Array.isArray(benchmarks.correctedP0Launcher)||benchmarks.correctedP0Launcher.some(s=>!s.mainWindowMs||s.exited))throw Error('P0 package startup evidence missing');
benchmarks.caveats.push('The historical RC1 summaries describe 2.2.0 only; correctedP0Launcher measures the 2.2.1 RC2 portable image.');
const librarySuite=tests.find(t=>t.source.endsWith('TEST-com.maxrave.simpmusic.DesktopLibraryUpgradeTest.xml'));
if(!librarySuite||librarySuite.tests!==3)throw Error('Real library regression evidence missing');
const schemaPath='data/schemas/com.maxrave.data.db.MusicDatabase/26.json';
const sameSchema=JSON.stringify(JSON.parse(git(['show','a776dfb2:'+schemaPath],path.resolve('core'))))===JSON.stringify(JSON.parse(fs.readFileSync(path.join('core',schemaPath),'utf8')));
if(!sameSchema)throw Error('Windows baseline database schema changed');
const libraryVerification={passed:true,scope:'Disposable real SQLite fixtures; Room reopen/migration and staged backup/restore',baselineSchema26Unchanged:sameSchema,schema26Sha256:sha(path.join('core',schemaPath)),tests:librarySuite,osInstalledUpgrade:'NOT PERFORMED; use disposable Windows account/VM for OS installation acceptance',userDataUsed:false};
const copy=(source,target)=>{fs.mkdirSync(path.dirname(target),{recursive:true});fs.copyFileSync(source,target);};
for(const t of tests)copy(t.source,path.join(out,'verification','final-tests',path.basename(t.source)));
for(const file of ['build-radio-p0-final.log','radio-p0-offline.log'])copy(path.join('.build-tools',file),path.join(out,'verification',file));
for(const [label,dir] of Object.entries({portable:'p0-launcher-final',historicalBaseline:'baseline-launcher-verified'})){
 for(const file of fs.readdirSync(path.join('output',dir)).filter(f=>/^(startup\.json|run-\d+\.(stdout|stderr)\.log)$/.test(f)))copy(path.join('output',dir,file),path.join(out,'verification','startup',label,file));
}
for(const [source,target] of Object.entries({'branding/windows-v0.2-engineering-report.txt':'windows-v0.2-engineering-report.txt','branding/windows-v0.2-radio-p0-report.txt':'radio-p0-report.txt','branding/windows-v0.2-changelog.txt':'windows-v0.2-changelog.txt','branding/windows-v0.2-runtime-tests.txt':'runtime-tests.txt','branding/windows-v0.2-testing.txt':'START-HERE.txt','scripts/windows/start-release-test.ps1':'Start-Isolated-Test.ps1'}))copy(source,path.join(out,target));
const onlineSuite=tests.find(t=>t.source.endsWith('TEST-com.maxrave.data.mediaservice.RadioOnlineAcceptanceTest.xml'));
const endToEndSuite=tests.find(t=>t.source.endsWith('TEST-com.maxrave.data.mediaservice.RadioEndToEndTest.xml'));
if(!onlineSuite||onlineSuite.tests!==1||!endToEndSuite||endToEndSuite.tests!==1)throw Error('Full Radio integration evidence missing');
const profile=fs.readFileSync('core/data/build/radio-online-profile.txt','utf8').trim();
if(!path.basename(profile).startsWith('rishify-radio-p0-'))throw Error('Unexpected online test profile');
const summary=fs.readFileSync(path.join(profile,'online-acceptance.txt'),'utf8');
if(!summary.includes('PASS ALL ONLINE SCENARIOS'))throw Error('Online acceptance scenario incomplete');
copy(path.join(profile,'online-acceptance.txt'),path.join(out,'verification/radio/online-acceptance.txt'));
const diagnosticFiles=fs.readdirSync(path.join(profile,'.rishify/diagnostics')).filter(f=>f.endsWith('.jsonl'));
const events=[];
for(const file of diagnosticFiles){
 const source=path.join(profile,'.rishify/diagnostics',file);
 copy(source,path.join(out,'verification/radio/diagnostics',file));
 events.push(...fs.readFileSync(source,'utf8').trim().split('\n').filter(Boolean).map(line=>JSON.parse(line)));
}
const radioVerification={passed:true,release:'2.2.1 RC2',productionReady:false,originalFailureSeed:'fmwThvi4VKs',onlineSuite,endToEndSuite,seeds:summary.split('\n').filter(l=>l.startsWith('SEED ')),scenarios:summary.split('\n').filter(l=>l.startsWith('PASS ')),diagnosticEvents:events.length,rawProviderEvents:events.filter(e=>e.stage==='provider.raw').length,batches:events.filter(e=>e.stage==='filter.batch').map(e=>e.detail),requestOutcomes:events.filter(e=>e.stage==='discovery.end').map(e=>e.detail),rootCauses:['Legacy mapper availability placeholder incorrectly treated as unplayability','Initial fetch races asynchronous MPV single-seed installation','Exclusions after artist-capped ranking and dropped continuation starve discovery'],priorCheckpointPreserved:git(['merge-base','--is-ancestor','21f83e8','HEAD'],path.resolve('core'))===''};
if(!radioVerification.rawProviderEvents)throw Error('Raw API diagnostic evidence missing');
const pendingUserAcceptance=['Extended continuous playback','Radio Refresh','Mood Switching','Play Next','Real network-loss recovery','Everyday usability and responsiveness'];
const manifest={createdAt:new Date().toISOString(),status:'RELEASE CANDIDATE RC2 - P0 FIX VERIFIED IN DEVELOPER SCENARIOS - PENDING USER ACCEPTANCE',productionReady:false,userAcceptance:pendingUserAcceptance.map(test=>({test,status:'PENDING USER ACCEPTANCE'})),branch:git(['branch','--show-current']),sourceCommit:git(['rev-parse','HEAD']),preservedCoreCheckpoint:'21f83e8b62c5013bfa0b4d38f39cf7eca9fb5c27',coreBranch:git(['branch','--show-current'],path.resolve('core')),coreCommit:git(['rev-parse','HEAD'],path.resolve('core')),installerVersion:'2.2.1',productRelease:'RishiFy Windows v0.2 x64 RC2 P0 correction',tests:totals,mpvArchiveSha256:sha('.build-tools/mpv-windows-x64.tar.gz'),mpvDllSha256:sha('mpv-natives/windows-x64/libmpv-2.dll'),protectedBaselines:{windows: audit.baseline,android:audit.android},installerPath:path.join(out,'RishiFy-Windows-v0.2-x64.msi'),executablePath:path.join(out,'portable','RishiFy','RishiFy.exe')};
for(const [file,obj] of Object.entries({'radio-p0-verification.json':radioVerification,'feature-parity-audit.json':audit,'automated-test-results.json':{totals,suites:tests},'library-upgrade-verification.json':libraryVerification,'startup-benchmarks.json':benchmarks,'release-manifest.json':manifest}))fs.writeFileSync(path.join(out,file),JSON.stringify(obj,null,2)+'\n');
fs.writeFileSync(path.join(out,'git-commits.txt'),'PARENT\n'+git(['log','--oneline','962c679a..HEAD'])+'\n\nCORE\n'+git(['log','--oneline','a776dfb2..HEAD'],path.resolve('core'))+'\n');
console.log(JSON.stringify({out,totals,rootAuditFiles:diff.length,coreAuditFiles:coreDiff.length,manifest},null,2));
if(totals.failures||totals.errors)process.exitCode=1;
