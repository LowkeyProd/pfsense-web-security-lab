// Enable the standard FreeBSD serial boot flag in a separate lab ISO copy.
// The downloaded, vendor-verified ISO and compressed archive remain intact.
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
const original = path.join(root, 'iso', 'netgate-installer-amd64.iso');
const destination = path.join(root, 'iso', 'netgate-installer-amd64-serial.iso');
fs.copyFileSync(original, destination);
const pattern = Buffer.from('-S115200 -D');
const fd = fs.openSync(destination, 'r+');
try {
  const pvd = Buffer.alloc(2048);
  fs.readSync(fd, pvd, 0, pvd.length, 16 * 2048);
  if (pvd.toString('ascii', 1, 6) !== 'CD001') throw new Error('Not ISO9660');
  const rootDir={offset:pvd.readUInt32LE(158)*2048,length:pvd.readUInt32LE(166)};
  function lookup(dir, wanted) {
    const directory=Buffer.alloc(dir.length);
    fs.readSync(fd,directory,0,directory.length,dir.offset);
    for(let pos=0;pos<directory.length;) {
      const length=directory[pos];
      if(!length){pos=(Math.floor(pos/2048)+1)*2048;continue;}
      const record=directory.subarray(pos,pos+length);
      const name=record.toString('ascii',33,33+record[32]).replace(/;\d+$/,'');
      if(name.toLowerCase()===wanted.toLowerCase())return {offset:record.readUInt32LE(2)*2048,length:record.readUInt32LE(10)};
      pos+=length;
    }
    throw new Error('ISO file not found: '+wanted);
  }
  const file=lookup(rootDir,'boot.config');
  const content=Buffer.alloc(file.length);
  fs.readSync(fd,content,0,content.length,file.offset);
  const index=content.indexOf(pattern);
  if(index<0)throw new Error('Unexpected boot.config content');
  const at = file.offset + index + pattern.indexOf('D');
  fs.writeSync(fd, Buffer.from('h'), 0, 1, at);
  const loaderFile=lookup(lookup(rootDir,'boot'),'loader.conf');
  const loader='console="comconsole"\nboot_serial="YES"\ncomconsole_speed="115200"\nhint.uart.0.flags="0x10"\nautoboot_delay="3"\nloader_conf_files="/boot/loader.conf.lua"\n';
  if(Buffer.byteLength(loader)+1>loaderFile.length)throw new Error('Serial loader configuration exceeds original file length');
  const replacement=Buffer.from(loader+'#'+' '.repeat(loaderFile.length-Buffer.byteLength(loader)-1));
  fs.writeSync(fd,replacement,0,replacement.length,loaderFile.offset);
  fs.writeFileSync(path.join(root, 'evidence', 'serial-iso-modification.json'), JSON.stringify({
    original, destination, change:'boot.config: -S115200 -D -> -S115200 -h; boot/loader.conf: serial console settings', byteOffset:at,loaderFile,
    purpose:'Serial console for the dedicated FreeBSD guest; no kernel or installation packages changed'
  }, null, 2));
} finally { fs.closeSync(fd); }
console.log('Prepared serial-console ISO copy: ' + destination);
