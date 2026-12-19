// Use npm's bundled terminal QR encoder when available, without downloading packages.
import {execFileSync} from 'node:child_process';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {mkdtemp,writeFile} from 'node:fs/promises';
import {crc32,deflateSync} from 'node:zlib';

export async function showQR(address) {
  const npm = execFileSync('npm',['root','-g'],{encoding:'utf8'}).trim();
  const require = createRequire(join(npm,'npm','package.json'));
  const terminal = require('qrcode-terminal');
  terminal.generate(address,{small:true});
  const QR = require('qrcode-terminal/vendor/QRCode');
  const qr = new QR(-1,terminal.error);
  qr.addData(address);
  qr.make();
  const size = (qr.getModuleCount()+8)*8;
  const pixels = Buffer.alloc(size*(size+1));
  for (let y=0; y<size; y++) {
    for (let x=0; x<size; x++) {
      pixels[y*(size+1)+1+x] = qr.modules[(y>>3)-4]?.[(x>>3)-4] ? 0 : 255;
    }
  }
  function uint(value) {
    const bytes = Buffer.alloc(4);
    bytes.writeUInt32BE(value);
    return bytes;
  }
  function chunk(name, bytes) {
    const payload = Buffer.concat([Buffer.from(name),bytes]);
    return Buffer.concat([uint(bytes.length),payload,uint(crc32(payload))]);
  }
  const file = join(await mkdtemp(join(tmpdir(),'jadwal-preview-')),'phone.png');
  await writeFile(file, Buffer.concat([Buffer.from('89504e470d0a1a0a','hex'),
    chunk('IHDR',Buffer.concat([uint(size),uint(size),Buffer.from([8,0,0,0,0])])),
    chunk('IDAT',deflateSync(pixels)),chunk('IEND',Buffer.alloc(0))]));
  console.log(file);
  return file;
}
