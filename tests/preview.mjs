// No Worker, database, push notifications or publishing.
import {createServer} from 'node:http';
import {readFile} from 'node:fs/promises';
import {extname} from 'node:path';
import {networkInterfaces} from 'node:os';
import {randomBytes} from 'node:crypto';

const phone = process.argv.includes('--phone');
const host = phone ? networkInterfaces().en0?.find(i =>
  i.family === 'IPv4' && /^(192\.168\.|10\.|172\.(1[6-9]|2\d|3[01])\.)/.test(i.address)
)?.address : '127.0.0.1';
if (!host) {
  console.error('Hubungkan Mac ke Wi-Fi pribadi lalu coba lagi.');
  process.exit(1);
}
const port = phone ? 4174 : 4173;
const prefix = phone ? '/' + randomBytes(12).toString('hex') : '';
const origin = 'http://' + host + ':' + port;
const types = {'.html':'text/html', '.json':'application/json', '.js':'text/javascript',
  '.png':'image/png', '.avif':'image/avif'};

async function previewPage(demo) {
  let page = await readFile(new URL('../index.html', import.meta.url), 'utf8');
  let controls = demo ? await readFile(new URL('demo.html', import.meta.url), 'utf8') : '';
  if (phone) {
    const banner = `<div style="padding:9px 16px;background:#fde68a;color:#132249;display:flex;justify-content:space-between;font:600 13px system-ui">
      <span>${demo ? 'Preview · Simulated scores' : 'Preview · Local data'}</span>
      <a style="text-decoration:underline" href="${demo ? './' : './demo'}">${demo ? 'View schedule' : 'Test scores'}</a></div>`;
    page = page.replace('<title>', '<title>Preview · ')
      .replace('<link rel="manifest" href="/manifest.json">', '')
      .replace('</header>', () => '</header>' + banner);
    // Keep the tab bar usable on a phone and run the simulator after the app scripts.
    if (demo) {
      const [menu, script] = controls.split('<script>');
      page = page.replace(banner, () => banner + menu.replace(/<div style="[^"]+">/,
        '<div style="padding:10px 16px;background:#112747;color:white;font:14px system-ui">'));
      controls = '<script>' + script;
    }
  }
  return page.replace('</body>', () => controls + '</body>');
}

const server = createServer(async (req, res) => {
  try {
    const path = new URL(req.url, origin).pathname;
    if (!['GET','HEAD'].includes(req.method) || !path.startsWith(prefix + '/') ||
        (phone && req.headers.host !== host + ':' + port)) {
      res.writeHead(404).end();
      return;
    }
    const route = path.slice(prefix.length);
    const file = route === '/' || route === '/demo' ? '/index.html' : route;
    if (!/^\/(index\.html|manifest\.json|data\/persib_data\.(js|json)|assets\/[\w/-]+\.(png|avif))$/.test(file)) {
      res.writeHead(404).end();
      return;
    }
    const content = file === '/index.html' ? await previewPage(route === '/demo')
      : await readFile(new URL('..' + file, import.meta.url));
    res.writeHead(200, {'Content-Type': types[extname(file)] + (file.endsWith('.html') ? '; charset=utf-8' : ''),
      'Cache-Control':'no-store','Referrer-Policy':'no-referrer','X-Robots-Tag':'noindex'});
    res.end(content);
  } catch {
    res.writeHead(404).end();
  }
});
server.on('error', err => {
  console.error(err.code === 'EADDRINUSE' ? 'Preview sudah aktif. Tutup preview lama dahulu.' : err.message);
  process.exitCode = 1;
});
server.listen(port, host, async () => {
  const address = origin + prefix + '/';
  console.log(address, '\n' + address + 'demo');
  if (phone) {
    console.log('Gunakan Wi-Fi yang sama. Tekan Control+C untuk berhenti.');
    try {
      const {showQR} = await import('./phone-qr.mjs');
      await showQR(address);
    } catch (err) {
      console.warn('QR tidak tersedia. Buka alamat di atas.', err.message);
    }
  }
});
