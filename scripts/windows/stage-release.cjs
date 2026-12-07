// Preserve the approved RishiFy source artwork; encode the existing PNG into an ICO container.
const fs=require('node:fs'), path=require('node:path'), crypto=require('node:crypto');
const png=Buffer.from(fs.readFileSync('branding/rishify_icon.b64','utf8').trim(),'base64');
if(png.subarray(1,4).toString()!=='PNG') throw Error('Invalid branding PNG');
const width=png.readUInt32BE(16), height=png.readUInt32BE(20);
if(width>256 || height>256) throw Error('ICO source must be at most 256px');
for(const file of ['composeApp/src/commonMain/composeResources/drawable/app_icon.png','composeApp/src/commonMain/composeResources/drawable/circle_app_icon.png','composeApp/icon/circle_app_icon.png']) fs.writeFileSync(file,png);
const header=Buffer.alloc(22); header.writeUInt16LE(1,2); header.writeUInt16LE(1,4);
header[6]=width===256?0:width;header[7]=height===256?0:height;
header.writeUInt16LE(1,10);header.writeUInt16LE(32,12);header.writeUInt32LE(png.length,14);header.writeUInt32LE(22,18);
fs.writeFileSync('composeApp/icon/circle_app_icon.ico',Buffer.concat([header,png]));
fs.writeFileSync('branding/windows-build-v0.2.txt','RishiFy Windows v0.2\nWindows Installer version: 2.2.1 (P0 Radio correction, RC2)\n');
console.log(JSON.stringify({brandingPngSha256:crypto.createHash('sha256').update(png).digest('hex'),width,height}));
