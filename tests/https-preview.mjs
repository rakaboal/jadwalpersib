// Temporary, static PWA preview. No production Worker, D1, Git or scheduled jobs.
import {createServer} from 'node:http';
import {spawn} from 'node:child_process';
import {randomBytes} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {extname} from 'node:path';
import {createInterface} from 'node:readline';
import webpush from '../.preview-tools/node_modules/web-push/src/index.js';
import {showQR} from './phone-qr.mjs';

const base = '/' + randomBytes(16).toString('base64url') + '/';
const keys = webpush.generateVAPIDKeys();
let origin;
const types = {'.html':'text/html; charset=utf-8','.json':'application/json','.js':'text/javascript',
  '.png':'image/png','.avif':'image/avif'};
const read = path => readFile(new URL('../'+path,import.meta.url));
const providers = ['fcm.googleapis.com','web.push.apple.com','updates.push.services.mozilla.com'];
let nextSend = 0;

async function sendTest(req, res, delayed) {
  const reply = (code, error) => {
    res.writeHead(code,{'Content-Type':'application/json'});
    res.end(JSON.stringify({ok:code===200,error}));
  };
  if (req.headers.origin !== origin || !req.headers['content-type']?.startsWith('application/json'))
    return reply(403,'Buka dari JP Preview.');
  let body = '';
  for await (const part of req) {
    body += part;
    if (body.length > 8192) return reply(413,'Data terlalu besar.');
  }
  const sub = JSON.parse(body);
  const url = new URL(sub.endpoint);
  if (url.protocol !== 'https:' || url.port || url.username || url.password ||
      !providers.includes(url.hostname) || !sub.keys?.auth || !sub.keys?.p256dh)
    return reply(400,'Gunakan Safari, Chrome atau Firefox untuk tes ini.');
  if (Date.now() < nextSend) return reply(429,'Tunggu beberapa detik lalu coba lagi.');
  const payload = JSON.stringify({title:'JP Preview • Tes berhasil',body:'Notifikasi uji dari Mac. Tidak ada pengingat pertandingan aktif.',
    url:base,tag:'jp-preview'});
  const send = () => webpush.sendNotification(sub, payload, {TTL:60,urgency:'high',timeout:12000,
    vapidDetails:{subject:origin, ...keys}});
  nextSend = Date.now() + (delayed ? 10000 : 3000);
  if (delayed) {
    setTimeout(() => send().then(() => console.log('Tes diterima layanan push.'))
      .catch(err => console.error('Tes gagal',err.statusCode || 'network')),8000);
  } else {
    try { await send(); }
    catch (err) { return reply(502,'Layanan push menolak tes. Coba lagi.'); }
  }
  reply(200);
}

async function page() {
  const controls = await readFile(new URL('https-controls.html',import.meta.url),'utf8');
  return (await read('index.html')).toString()
    .replace('<title>', '<title>JP Preview · ')
    .replace('name="apple-mobile-web-app-title" content="JadwalPersib"', 'name="apple-mobile-web-app-title" content="JP Preview"')
    .replace('href="/manifest.json"', 'href="./manifest.json"')
    .replaceAll("'/api/", "'./api/").replace("register('/sw.js')", "register('./sw.js')")
    .replace('</header>', () => '</header>' + controls)
    .replace(/Dapatkan notifikasi langsung ke layar HP.*$/m,'Hanya tes di perangkat ini. Tidak ada pengingat pertandingan otomatis.')
    .replaceAll('Pengingat 1 Jam Sebelum Kick-off','Tes notifikasi JP Preview')
    .replaceAll('Pengingat 1 Jam Kick-off Aktif','Notifikasi tes aktif')
    .replaceAll('Ingatkan 1 Jam Sebelum Kick-off','Tes notifikasi JP Preview')
    .replaceAll('Notifikasi Otomatis','Notifikasi Tes')
    .replace('Kami akan ingatkan 1 jam sebelum kick-off.', 'Hanya untuk tes di perangkat ini.')
    .replace('if (!saveRes.ok || !saveJson.ok) {','if (!saveRes.ok || !saveJson.ok) { await sub.unsubscribe();')
    .replace('if (adminBox) {', "document.getElementById('repeat-test').hidden = !pushState.subscription; if (adminBox) {");
}

const server = createServer(async (req,res) => {
  res.setHeader('Cache-Control','no-store');
  res.setHeader('X-Robots-Tag','noindex');
  res.setHeader('Referrer-Policy','no-referrer');
  res.setHeader('X-Content-Type-Options','nosniff');
  const path = req.url.split('?')[0];
  if (!origin || !path.startsWith(base)) return res.writeHead(404).end();
  const file = path.slice(base.length) || 'index.html';
  try {
    if (req.method === 'POST' && ['api/push/subscribe','api/push/repeat'].includes(file))
      return await sendTest(req,res,file.endsWith('repeat'));
    if (file === 'api/push/unsubscribe' && req.method === 'POST')
      return res.writeHead(200,{'Content-Type':'application/json'}).end('{"ok":true}');
    if (!['GET','HEAD'].includes(req.method)) return res.writeHead(405).end();
    let data;
    if (file === 'api/push/status' || file === 'api/squad-overrides') {
      data = JSON.stringify(file === 'api/push/status' ? {configured:true,publicKey:keys.publicKey} : {ok:true,overrides:[]});
      res.setHeader('Content-Type','application/json');
    } else if (file === 'index.html') data = await page();
    else if (file === 'manifest.json') {
      const manifest = JSON.parse(await read(file));
      Object.assign(manifest,{name:'JP Preview',short_name:'JP Preview',description:'Tes instalasi dan notifikasi',id:base,scope:base,start_url:base});
      for (const icon of manifest.icons) icon.src = base + icon.src.slice(1);
      data = JSON.stringify(manifest);
    } else if (file === 'sw.js') {
      data = (await read(file)).toString().replaceAll("'/assets/", "'" + base + "assets/").replaceAll("'/'", "'" + base + "'");
    } else if (/^(data\/persib_data\.(js|json)|assets\/[\w/-]+\.(png|avif))$/.test(file)) data = await read(file);
    else return res.writeHead(404).end();
    if (!res.hasHeader('Content-Type')) res.setHeader('Content-Type',types[extname(file)]);
    res.end(data);
  } catch { res.writeHead(400).end(); }
});

server.listen(0,'127.0.0.1',() => {
  const tunnel = spawn('./.preview-tools/cloudflared',['tunnel','--no-autoupdate','--protocol','http2','--url',
    'http://127.0.0.1:'+server.address().port],{stdio:['ignore','ignore','pipe']});
  createInterface({input:tunnel.stderr}).on('line',line => {
    const found = line.match(/https:\/\/[a-z0-9-]+\.trycloudflare\.com\b/);
    if (!origin && found) {
      origin = found[0];
      console.log(origin+base,'\nControl+C untuk menghentikan preview.');
      showQR(origin+base).then(async file => {
        const png = await readFile(file);
        const qr = createServer((req,res) => {
          res.writeHead(200,{'Content-Type':'image/png','Cache-Control':'no-store'});
          res.end(png);
        });
        qr.listen(0,'127.0.0.1',()=>console.log('QR http://127.0.0.1:'+qr.address().port+'/phone.png'));
        server.on('close',()=>qr.close());
      }).catch(()=>console.log('Buka tautan di atas.'));
    }
    if (/ERR|Registered tunnel/.test(line)) console.log(line.slice(0,200));
  });
  tunnel.on('exit',()=>server.close());
  for (const signal of ['SIGINT','SIGTERM']) process.once(signal,()=>{tunnel.kill(); server.close();});
});
