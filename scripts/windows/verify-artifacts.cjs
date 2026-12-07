const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const release=path.resolve(process.argv[2]||'output/RishiFy-Windows-v0.2-x64-RC2-P0-Final');
const app=path.join(release,'portable/RishiFy');
const hash=p=>crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
const machine=p=>{const b=fs.readFileSync(p);return b.readUInt16LE(b.readUInt32LE(0x3c)+4);};
const jars=fs.readdirSync(path.join(app,'app')).filter(f=>f.endsWith('.jar'));
const checks=[];
for(const module of ['core/domain','core/service/kotlinYtmusicScraper','core/media/media-jvm','core/data','composeApp','desktopApp']){
 const lib=path.join(module,'build/libs');
 const built=fs.readdirSync(lib).filter(f=>f.endsWith('.jar')&&!f.includes('-sources')&&!f.includes('-javadoc'));
 for(const name of built){
  const prefix=name.slice(0,-4)+'-';
  const candidates=jars.filter(j=>j.startsWith(prefix));
  const expected=hash(path.join(lib,name));
  const packaged=candidates.find(j=>hash(path.join(app,'app',j))===expected);
  if(!packaged)throw Error('Packaged module differs from tested build: '+module+'/'+name);
  checks.push({module,built:name,packaged,sha256:expected});
 }
}
const exe=path.join(app,'RishiFy.exe');
const dll=path.join(app,'app/resources/libmpv-2.dll');
if(machine(exe)!==0x8664||machine(dll)!==0x8664)throw Error('Expected x64 PE files');
if(hash(dll)!==hash('mpv-natives/windows-x64/libmpv-2.dll'))throw Error('Packaged MPV differs from verified source');
const cds=path.join(app,'runtime/bin/server/classes.jsa');
if(!fs.existsSync(cds))throw Error('Runtime CDS archive is missing');
const metadata=JSON.parse(fs.readFileSync(path.join(release,'installer-properties.json'),'utf8').replace(/^\uFEFF/,''));
if(metadata.ProductName!=='RishiFy'||metadata.ProductVersion!=='2.2.1'||metadata.UpgradeCode!=='{E050E261-8241-3849-AEAC-98D247188D8E}')throw Error('Installer identity changed unexpectedly');
const result={passed:true,architecture:'x64',packagedModules:checks,mpvSha256:hash(dll),cdsBytes:fs.statSync(cds).size,installerIdentity:metadata};
fs.writeFileSync(path.join(release,'artifact-verification.json'),JSON.stringify(result,null,2)+'\n');
console.log(JSON.stringify(result,null,2));
