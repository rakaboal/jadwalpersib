// src/worker.js
// Cloudflare Worker untuk JadwalPersib:
// 1. Melayani file statis dari ./dist (env.ASSETS)
// 2. API Web Push Subscribe / Unsubscribe / Status (Cloudflare D1)
// 3. Cron Otomatis (tiap 5 menit) mengirim Web Push 1 jam sebelum kick-off Persib (RFC 8291 + RFC 8292)

const enc = new TextEncoder();

function base64UrlToUint8Array(base64Url) {
  const padding = '='.repeat((4 - (base64Url.length % 4)) % 4);
  const base64 = (base64Url + padding).replace(/-/g, '+').replace(/_/g, '/');
  const raw = atob(base64);
  const output = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) {
    output[i] = raw.charCodeAt(i);
  }
  return output;
}

function uint8ArrayToBase64Url(bytes) {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function concatBytes(...arrays) {
  const total = arrays.reduce((acc, a) => acc + a.length, 0);
  const result = new Uint8Array(total);
  let offset = 0;
  for (const a of arrays) {
    result.set(a, offset);
    offset += a.length;
  }
  return result;
}

async function hmacSha256(keyBytes, dataBytes) {
  const key = await crypto.subtle.importKey(
    'raw',
    keyBytes,
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign']
  );
  const sig = await crypto.subtle.sign('HMAC', key, dataBytes);
  return new Uint8Array(sig);
}

function parseVapidPrivateJwk(rawInput) {
  if (rawInput && typeof rawInput === 'object') {
    return rawInput;
  }
  let raw = String(rawInput || '').trim();
  // Jika terbungkus kutip ganda/tunggal atau ada teks di luar { ... }, ekstrak blok objek JSON-nya
  const firstBrace = raw.indexOf('{');
  const lastBrace = raw.lastIndexOf('}');
  if (firstBrace !== -1 && lastBrace > firstBrace) {
    raw = raw.slice(firstBrace, lastBrace + 1);
  }
  // Jika tanda kutip di dalam ter-escape ({\"kty\":\"EC\"...})
  if (raw.includes('\\"')) {
    raw = raw.replace(/\\"/g, '"');
  }
  try {
    let parsed = JSON.parse(raw);
    if (typeof parsed === 'string') {
      parsed = JSON.parse(parsed);
    }
    return parsed;
  } catch (e) {
    const codes = String(rawInput || '').slice(0, 6).split('').map((c) => c.charCodeAt(0)).join(',');
    throw new Error(`Format VAPID_PRIVATE_JWK tidak valid (${e.message}) [len=${String(rawInput || '').length}, c=${codes}]`);
  }
}

// Buat VAPID JWT (RFC 8292) menggunakan Web Crypto ECDSA P-256
async function createVapidAuthHeader(endpoint, env) {
  const origin = new URL(endpoint).origin;
  const header = uint8ArrayToBase64Url(enc.encode(JSON.stringify({ typ: 'JWT', alg: 'ES256' })));
  const claims = uint8ArrayToBase64Url(
    enc.encode(
      JSON.stringify({
        aud: origin,
        exp: Math.floor(Date.now() / 1000) + 12 * 3600,
        sub: env.VAPID_SUBJECT || 'https://jadwalpersib.fans'
      })
    )
  );
  const signingInput = `${header}.${claims}`;

  const privateJwk = parseVapidPrivateJwk(env.VAPID_PRIVATE_JWK);
  const privateKey = await crypto.subtle.importKey(
    'jwk',
    privateJwk,
    { name: 'ECDSA', namedCurve: 'P-256' },
    false,
    ['sign']
  );

  const signature = new Uint8Array(
    await crypto.subtle.sign(
      { name: 'ECDSA', hash: 'SHA-256' },
      privateKey,
      enc.encode(signingInput)
    )
  );

  const jwt = `${signingInput}.${uint8ArrayToBase64Url(signature)}`;
  return `vapid t=${jwt}, k=${env.VAPID_PUBLIC_KEY}`;
}

// Enkripsi Payload Web Push sesuai standar aes128gcm (RFC 8291 + RFC 8188)
async function encryptWebPushPayload(subscription, payloadObj) {
  const uaPublicBytes = base64UrlToUint8Array(subscription.p256dh);
  const authSecretBytes = base64UrlToUint8Array(subscription.auth);

  const uaPublicKey = await crypto.subtle.importKey(
    'raw',
    uaPublicBytes,
    { name: 'ECDH', namedCurve: 'P-256' },
    true,
    []
  );

  const asKeyPair = await crypto.subtle.generateKey(
    { name: 'ECDH', namedCurve: 'P-256' },
    true,
    ['deriveBits']
  );

  const asPublicBytes = new Uint8Array(await crypto.subtle.exportKey('raw', asKeyPair.publicKey));
  const ecdhSecret = new Uint8Array(
    await crypto.subtle.deriveBits(
      { name: 'ECDH', public: uaPublicKey },
      asKeyPair.privateKey,
      256
    )
  );

  // HKDF-Extract & Expand untuk IKM (RFC 8291 Section 3.3)
  const prkKey = await hmacSha256(authSecretBytes, ecdhSecret);
  const keyInfo = concatBytes(enc.encode('WebPush: info\0'), uaPublicBytes, asPublicBytes);
  const ikm = await hmacSha256(prkKey, concatBytes(keyInfo, new Uint8Array([1])));

  // Salt acak 16 byte & HKDF untuk CEK + Nonce
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const prk = await hmacSha256(salt, ikm);
  const cek = (
    await hmacSha256(prk, concatBytes(enc.encode('Content-Encoding: aes128gcm\0'), new Uint8Array([1])))
  ).slice(0, 16);
  const nonce = (
    await hmacSha256(prk, concatBytes(enc.encode('Content-Encoding: nonce\0'), new Uint8Array([1])))
  ).slice(0, 12);

  // Plaintext + padding delimiter 0x02 (last record)
  const plaintext = enc.encode(JSON.stringify(payloadObj));
  const padded = concatBytes(plaintext, new Uint8Array([2]));

  const aesKey = await crypto.subtle.importKey('raw', cek, { name: 'AES-GCM' }, false, ['encrypt']);
  const ciphertext = new Uint8Array(
    await crypto.subtle.encrypt({ name: 'AES-GCM', iv: nonce }, aesKey, padded)
  );

  // Header RFC 8188: salt (16) || rs (4, 4096 BE) || idlen (1, 65) || asPublic (65) || ciphertext
  const rsBytes = new Uint8Array([0x00, 0x00, 0x10, 0x00]);
  const idLenByte = new Uint8Array([asPublicBytes.length]);
  return concatBytes(salt, rsBytes, idLenByte, asPublicBytes, ciphertext);
}

// Kirim 1 notifikasi Web Push ke endpoint subscriber
async function sendPushNotification(subscription, payloadObj, env) {
  const body = await encryptWebPushPayload(subscription, payloadObj);
  const authHeader = await createVapidAuthHeader(subscription.endpoint, env);

  const response = await fetch(subscription.endpoint, {
    method: 'POST',
    headers: {
      'Authorization': authHeader,
      'Content-Encoding': 'aes128gcm',
      'Content-Type': 'application/octet-stream',
      'TTL': '3600',
      'Urgency': 'high'
    },
    body
  });

  let detail = '';
  if (!response.ok) {
    try {
      detail = (await response.text()).slice(0, 300);
    } catch (_) {}
  }

  return {
    ok: response.ok,
    status: response.status,
    gone: response.status === 404 || response.status === 410,
    detail
  };
}

// Auto-inisialisasi tabel D1 (tidak perlu jalankan SQL manual)
async function ensureSchema(db) {
  await db
    .prepare(
      `CREATE TABLE IF NOT EXISTS push_subscriptions (
        endpoint TEXT PRIMARY KEY,
        p256dh TEXT NOT NULL,
        auth TEXT NOT NULL,
        user_agent TEXT,
        last_notified_match TEXT,
        created_at TEXT NOT NULL
      )`
    )
    .run();
}

async function ensureSquadOverrideSchema(db) {
  await db
    .prepare(
      `CREATE TABLE IF NOT EXISTS squad_overrides (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        player_name TEXT NOT NULL,
        competition TEXT NOT NULL DEFAULT 'Semua Kompetisi',
        status TEXT NOT NULL,
        label TEXT NOT NULL DEFAULT '',
        detail TEXT NOT NULL DEFAULT '',
        updated_at TEXT NOT NULL,
        UNIQUE(player_name, competition)
      )`
    )
    .run();
}

async function listSquadOverrides(db) {
  await ensureSquadOverrideSchema(db);
  const { results } = await db
    .prepare(
      `SELECT id, player_name, competition, status, label, detail, updated_at
       FROM squad_overrides
       ORDER BY updated_at DESC, id DESC`
    )
    .all();
  return results || [];
}

async function ensureLiveScoreCacheSchema(db) {
  await db
    .prepare(
      `CREATE TABLE IF NOT EXISTS live_score_cache (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        payload_json TEXT NOT NULL,
        fixture_id TEXT,
        kickoff_utc TEXT,
        is_live INTEGER NOT NULL DEFAULT 0,
        is_finished INTEGER NOT NULL DEFAULT 0,
        quota_remaining TEXT,
        fetched_at TEXT NOT NULL,
        lock_until INTEGER NOT NULL DEFAULT 0
      )`
    )
    .run();
}

function jsonResponse(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store'
    }
  });
}

// Baca jendela matchday Persib dari data/persib_data.json lokal di env.ASSETS (0 external request)
async function getPersibMatchdayWindow(env) {
  try {
    const dataRes = await env.ASSETS.fetch(new Request('https://assets.local/data/persib_data.json'));
    if (!dataRes.ok) {
      return { inWindow: false, kickoffUtc: null, nextMatch: null };
    }
    const data = await dataRes.json();
    const nm = data && data.next_match;
    if (!nm || !nm.kickoff_utc) {
      return { inWindow: false, kickoffUtc: null, nextMatch: null };
    }
    const kickoffMs = Date.parse(nm.kickoff_utc);
    if (Number.isNaN(kickoffMs)) {
      return { inWindow: false, kickoffUtc: null, nextMatch: nm };
    }
    const diffMin = (Date.now() - kickoffMs) / 60000;
    // Aktif hanya -10 menit sebelum kick-off s/d +165 menit sesudah kick-off (hemat kuota 100 req/hari)
    const inWindow = Boolean(nm.is_live) || (diffMin >= -10 && diffMin <= 165);
    return {
      inWindow,
      kickoffUtc: nm.kickoff_utc,
      diffMin: Math.round(diffMin),
      nextMatch: {
        home: nm.home_team?.name || 'Home',
        away: nm.away_team?.name || 'Away',
        competition: nm.competition || '',
        kickoffWib: nm.kickoff_wib || ''
      }
    };
  } catch (_) {
    return { inWindow: false, kickoffUtc: null, nextMatch: null };
  }
}

// Cek apakah nama tim adalah tim utama Persib Bandung (bukan tim junior/putri)
function isPersibSeniorTeam(name) {
  const n = String(name || '').trim();
  if (!/persib/i.test(n)) return false;
  if (/\b(u17|u18|u19|u20|u21|u23|youth|women|putri|akademi|academy)\b/i.test(n)) return false;
  return true;
}

// Konversi objek fixture API-Football v3 ke format Live Score JadwalPersib
function parseApiFootballFixture(item, quotaRemaining = null) {
  const fixture = item.fixture || {};
  const status = fixture.status || {};
  const teams = item.teams || {};
  const goalsObj = item.goals || {};
  const events = Array.isArray(item.events) ? item.events : [];

  const short = String(status.short || '').toUpperCase();
  const elapsed = status.elapsed != null ? Number(status.elapsed) : null;
  const extra = status.extra != null ? Number(status.extra) : null;

  const LIVE_CODES = new Set(['1H', 'HT', '2H', 'ET', 'BT', 'P', 'SUSP', 'INT', 'LIVE']);
  const FINISHED_CODES = new Set(['FT', 'AET', 'PEN']);

  const isLive = LIVE_CODES.has(short);
  const finished = FINISHED_CODES.has(short);
  const started = isLive || finished;
  const isHalftime = short === 'HT';

  let liveLabel = '';
  if (finished) {
    liveLabel = short;
  } else if (isHalftime) {
    liveLabel = 'HT';
  } else if (short === 'P') {
    liveLabel = 'PEN';
  } else if (elapsed != null && !Number.isNaN(elapsed)) {
    liveLabel = extra && extra > 0 ? `${elapsed}+${extra}'` : `${elapsed}'`;
  } else if (isLive) {
    liveLabel = short || 'LIVE';
  }

  const homeTeam = teams.home || {};
  const awayTeam = teams.away || {};
  const homeScore = Number(goalsObj.home ?? 0);
  const awayScore = Number(goalsObj.away ?? 0);

  const goals = events
    .filter((e) => {
      if (!e || String(e.type || '').toLowerCase() !== 'goal') return false;
      // API-Football menandai penalti gagal dengan type="Goal", detail="Missed Penalty" -> jangan ditampilkan sebagai gol
      if (/missed\s*penalty/i.test(String(e.detail || ''))) return false;
      return true;
    })
    .map((e) => {
      const tElapsed = e.time?.elapsed != null ? Number(e.time.elapsed) : null;
      const tExtra = e.time?.extra != null ? Number(e.time.extra) : null;
      const timeStr =
        tElapsed != null && !Number.isNaN(tElapsed)
          ? tExtra && tExtra > 0
            ? `${tElapsed}+${tExtra}`
            : String(tElapsed)
          : '';
      const detail = String(e.detail || '');
      const isHome =
        e.team?.id != null && homeTeam.id != null
          ? Number(e.team.id) === Number(homeTeam.id)
          : String(e.team?.name || '').toLowerCase() === String(homeTeam.name || '').toLowerCase();

      return {
        time: timeStr,
        player: e.player?.name || 'Gol',
        isHome,
        isOwnGoal: /own\s*goal/i.test(detail),
        isPenalty: /penalty/i.test(detail)
      };
    });

  return {
    ok: true,
    configured: true,
    hasMatch: true,
    source: 'api-football',
    fixtureId: String(fixture.id || ''),
    homeName: homeTeam.name || 'Home',
    awayName: awayTeam.name || 'Away',
    persibIsHome: isPersibSeniorTeam(homeTeam.name),
    homeScore,
    awayScore,
    scoreStr: `${homeScore} - ${awayScore}`,
    started,
    finished,
    isLive,
    isHalftime,
    liveLabel,
    statusShort: short,
    kickoffUtc: fixture.date || null,
    goals,
    quotaRemaining,
    fetchedAt: new Date().toISOString()
  };
}

// Tarik live score Persib resmi dari API-Football v3 (1 request untuk semua laga live dunia)
async function fetchApiFootballPersibLive(apiKey, prevFixtureId = null) {
  const headers = {
    'x-apisports-key': apiKey,
    Accept: 'application/json'
  };

  const liveRes = await fetch('https://v3.football.api-sports.io/fixtures?live=all', { headers });
  const quotaRemaining =
    liveRes.headers.get('x-ratelimit-requests-remaining') ||
    liveRes.headers.get('X-RateLimit-Requests-Remaining') ||
    null;

  if (!liveRes.ok) {
    throw new Error(`API-Football HTTP ${liveRes.status}`);
  }

  const liveJson = await liveRes.json();
  if (liveJson && liveJson.errors && Object.keys(liveJson.errors).length > 0) {
    const errMsg = Object.values(liveJson.errors).join('; ');
    throw new Error(`API-Football error: ${errMsg}`);
  }

  const list = Array.isArray(liveJson?.response) ? liveJson.response : [];
  const persibMatch = list.find(
    (item) => isPersibSeniorTeam(item?.teams?.home?.name) || isPersibSeniorTeam(item?.teams?.away?.name)
  );

  if (persibMatch) {
    return parseApiFootballFixture(persibMatch, quotaRemaining);
  }

  // Jika sebelumnya Persib sedang LIVE (punya prevFixtureId) lalu hilang dari live=all -> cek 1x status FT-nya!
  if (prevFixtureId) {
    try {
      const ftRes = await fetch(
        `https://v3.football.api-sports.io/fixtures?id=${encodeURIComponent(prevFixtureId)}`,
        { headers }
      );
      const ftQuota =
        ftRes.headers.get('x-ratelimit-requests-remaining') ||
        ftRes.headers.get('X-RateLimit-Requests-Remaining') ||
        quotaRemaining;
      if (ftRes.ok) {
        const ftJson = await ftRes.json();
        const ftItem = Array.isArray(ftJson?.response) ? ftJson.response[0] : null;
        if (ftItem) {
          return parseApiFootballFixture(ftItem, ftQuota);
        }
      }
    } catch (_) {
      // Abaikan jika gagal cek FT sementara
    }
  }

  return {
    ok: true,
    configured: true,
    hasMatch: false,
    inWindow: true,
    source: 'api-football',
    quotaRemaining,
    fetchedAt: new Date().toISOString()
  };
}

// Proses pengiriman batch notifikasi 1 jam sebelum kick-off (dipanggil oleh Cron)
async function processMatchReminders(env) {
  if (!env.PUSH_DB || !env.VAPID_PUBLIC_KEY || !env.VAPID_PRIVATE_JWK) {
    console.log('Push skipped: PUSH_DB or VAPID secrets not configured.');
    return;
  }

  await ensureSchema(env.PUSH_DB);

  // Ambil data jadwal terbaru langsung dari static assets
  const dataRes = await env.ASSETS.fetch(new Request('https://assets.local/data/persib_data.json'));
  if (!dataRes.ok) {
    console.error('Failed to read persib_data.json from ASSETS');
    return;
  }

  const data = await dataRes.json();
  const nm = data && data.next_match;
  if (!nm || !nm.kickoff_utc) return;

  const kickoffMs = new Date(nm.kickoff_utc).getTime();
  if (Number.isNaN(kickoffMs)) return;

  const minutesUntil = (kickoffMs - Date.now()) / 60000;
  // Kirim saat 1 jam (65 menit hingga 1 menit) sebelum kick-off
  if (minutesUntil <= 0 || minutesUntil > 65) {
    return;
  }

  const matchKey = `${nm.id || 'match'}_${nm.kickoff_utc}`;
  const homeName = (nm.home_team && nm.home_team.name) || 'Persib Bandung';
  const awayName = (nm.away_team && nm.away_team.name) || 'Lawan';
  const comp = nm.competition || 'Persib Matchday';
  const kickoffWib = nm.kickoff_wib || '';
  const stadium = nm.stadium || '';
  const channels = (nm.broadcasts || []).map((b) => b.channel).join(' / ');

  const approxMins = Math.max(1, Math.round(minutesUntil));
  const timePhrase = approxMins >= 50 ? '1 Jam Lagi Kick-off!' : `${approxMins} Menit Lagi Kick-off!`;

  const payload = {
    title: `🔥 ${timePhrase} (${comp})`,
    body: `${homeName} vs ${awayName} • ${kickoffWib}${stadium ? ` di ${stadium}` : ''}${channels ? ` | Live: ${channels}` : ''}`,
    url: '/',
    tag: `match-${matchKey}`
  };

  // Ambil maksimal 40 subscriber per siklus Cron (aman di batas 50 subrequest paket Free Cloudflare)
  const { results } = await env.PUSH_DB.prepare(
    `SELECT endpoint, p256dh, auth
     FROM push_subscriptions
     WHERE last_notified_match IS NULL OR last_notified_match != ?
     LIMIT 40`
  )
    .bind(matchKey)
    .all();

  if (!results || results.length === 0) return;

  await Promise.all(
    results.map(async (sub) => {
      try {
        const res = await sendPushNotification(sub, payload, env);
        if (res.gone) {
          await env.PUSH_DB.prepare('DELETE FROM push_subscriptions WHERE endpoint = ?')
            .bind(sub.endpoint)
            .run();
        } else if (res.ok) {
          await env.PUSH_DB.prepare(
            'UPDATE push_subscriptions SET last_notified_match = ? WHERE endpoint = ?'
          )
            .bind(matchKey, sub.endpoint)
            .run();
        }
      } catch (err) {
        console.error('Push send error:', err);
      }
    })
  );
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);

    // 1. Status & Public Key VAPID
    if (url.pathname === '/api/push/status' && request.method === 'GET') {
      const hasDb = Boolean(env.PUSH_DB);
      const hasVapid = Boolean(env.VAPID_PUBLIC_KEY && env.VAPID_PRIVATE_JWK);
      return jsonResponse({
        ver: 'v2',
        configured: hasDb && hasVapid,
        hasDb,
        hasVapid,
        publicKey: env.VAPID_PUBLIC_KEY || null
      });
    }

    // 2. Subscribe Push Notification + kirim Welcome Push sebagai verifikasi instan
    if (url.pathname === '/api/push/subscribe' && request.method === 'POST') {
      if (!env.PUSH_DB || !env.VAPID_PUBLIC_KEY || !env.VAPID_PRIVATE_JWK) {
        return jsonResponse(
          { ok: false, error: 'Server Push belum selesai dikonfigurasi (D1 / VAPID).' },
          503
        );
      }

      try {
        const body = await request.json();
        const endpoint = body && body.endpoint;
        const p256dh = body && body.keys && body.keys.p256dh;
        const auth = body && body.keys && body.keys.auth;

        if (!endpoint || !p256dh || !auth) {
          return jsonResponse({ ok: false, error: 'Data subscription tidak lengkap.' }, 400);
        }

        await ensureSchema(env.PUSH_DB);
        const ua = (request.headers.get('user-agent') || '').slice(0, 200);
        const nowIso = new Date().toISOString();

        await env.PUSH_DB.prepare(
          `INSERT INTO push_subscriptions (endpoint, p256dh, auth, user_agent, created_at)
           VALUES (?, ?, ?, ?, ?)
           ON CONFLICT(endpoint) DO UPDATE SET
             p256dh = excluded.p256dh,
             auth = excluded.auth,
             user_agent = excluded.user_agent`
        )
          .bind(endpoint, p256dh, auth, ua, nowIso)
          .run();

        // Kirim notifikasi sambutan agar pengguna langsung melihat notif berhasil jalan
        let welcomeSent = false;
        try {
          const pushRes = await sendPushNotification(
            { endpoint, p256dh, auth },
            {
              title: '🔔 Pengingat JadwalPersib Aktif!',
              body: 'Mantap Bobotoh! Kamu akan otomatis diingatkan 1 jam sebelum Persib bertanding. 🔵⚪',
              url: '/',
              tag: 'jadwalpersib-welcome'
            },
            env
          );
          welcomeSent = pushRes.ok;
        } catch (pushErr) {
          console.error('Welcome push error:', pushErr);
        }

        return jsonResponse({ ok: true, welcomeSent });
      } catch (err) {
        return jsonResponse({ ok: false, error: err.message || 'Gagal menyimpan subscription.' }, 500);
      }
    }

    // 3. Unsubscribe Push Notification
    if (url.pathname === '/api/push/unsubscribe' && request.method === 'POST') {
      if (!env.PUSH_DB) {
        return jsonResponse({ ok: true });
      }
      try {
        const body = await request.json();
        if (body && body.endpoint) {
          await ensureSchema(env.PUSH_DB);
          await env.PUSH_DB.prepare('DELETE FROM push_subscriptions WHERE endpoint = ?')
            .bind(body.endpoint)
            .run();
        }
        return jsonResponse({ ok: true });
      } catch (err) {
        return jsonResponse({ ok: false, error: err.message }, 500);
      }
    }

    // 3b. Tes Kirim Notifikasi Laga Khusus ke 1 Device Pemanggil (Anti-Spam, tidak broadcast ke D1)
    if (url.pathname === '/api/push/test-self' && request.method === 'POST') {
      if (!env.VAPID_PUBLIC_KEY || !env.VAPID_PRIVATE_JWK) {
        return jsonResponse({ ok: false, error: 'VAPID secrets belum terpasang.' }, 503);
      }
      try {
        const body = await request.json();
        const endpoint = body && body.endpoint;
        const p256dh = body && body.keys && body.keys.p256dh;
        const auth = body && body.keys && body.keys.auth;

        if (!endpoint || !p256dh || !auth) {
          return jsonResponse({ ok: false, error: 'Aktifkan notifikasi terlebih dahulu di perangkat ini.' }, 400);
        }

        // Ambil laga terdekat asli agar format tes sama persis dengan notif 1 jam sebelum kick-off
        let payload = {
          title: '🔥 1 Jam Lagi Kick-off! (Tes)',
          body: 'Persib Bandung segera bertanding! Ini adalah simulasi notifikasi 1 jam sebelum kick-off.',
          url: '/',
          tag: `jadwalpersib-test-${Date.now()}`
        };

        try {
          const dataRes = await env.ASSETS.fetch(new Request('https://assets.local/data/persib_data.json'));
          if (dataRes.ok) {
            const data = await dataRes.json();
            const nm = data && data.next_match;
            if (nm) {
              const homeName = (nm.home_team && nm.home_team.name) || 'Persib Bandung';
              const awayName = (nm.away_team && nm.away_team.name) || 'Lawan';
              const comp = nm.competition || 'Persib Matchday';
              const kickoffWib = nm.kickoff_wib || '';
              const stadium = nm.stadium || '';
              const channels = (nm.broadcasts || []).map((b) => b.channel).join(' / ');
              payload = {
                title: `🔥 1 Jam Lagi Kick-off! (${comp})`,
                body: `${homeName} vs ${awayName} • ${kickoffWib}${stadium ? ` di ${stadium}` : ''}${channels ? ` | Live: ${channels}` : ''}`,
                url: '/',
                tag: `jadwalpersib-test-${Date.now()}`
              };
            }
          }
        } catch (_) {}

        const res = await sendPushNotification({ endpoint, p256dh, auth }, payload, env);
        return jsonResponse({
          ok: res.ok,
          status: res.status,
          detail: res.detail || null,
          payload
        }, res.ok ? 200 : 502);
      } catch (err) {
        return jsonResponse({ ok: false, error: err.message || 'Gagal mengirim tes notifikasi.' }, 500);
      }
    }

    // 3c. Admin API: Status konfigurasi & run terakhir GitHub Actions (Dilindungi ADMIN_PIN)
    if (url.pathname === '/api/admin/update-status' && request.method === 'GET') {
      const hasPin = Boolean(env.ADMIN_PIN && env.ADMIN_PIN.trim());
      const hasGhToken = Boolean(env.GITHUB_DISPATCH_TOKEN && env.GITHUB_DISPATCH_TOKEN.trim());
      if (!hasPin || !hasGhToken) {
        return jsonResponse({
          ok: false,
          configured: false,
          hasPin,
          hasGhToken,
          error: 'Secret ADMIN_PIN atau GITHUB_DISPATCH_TOKEN belum dipasang di Cloudflare Workers.'
        }, 200);
      }

      const providedPin = (request.headers.get('X-Admin-Pin') || '').trim();
      if (!providedPin || providedPin !== env.ADMIN_PIN.trim()) {
        return jsonResponse({ ok: false, configured: true, unauthorized: true, error: 'PIN Admin tidak valid.' }, 401);
      }

      try {
        const repo = (env.GITHUB_REPO || 'rakaboal/jadwalpersib').trim();
        const wf = (env.GITHUB_WORKFLOW_FILE || 'auto-update.yml').trim();
        const ghRes = await fetch(
          `https://api.github.com/repos/${repo}/actions/workflows/${wf}/runs?per_page=1`,
          {
            headers: {
              Authorization: `Bearer ${env.GITHUB_DISPATCH_TOKEN.trim()}`,
              Accept: 'application/vnd.github+json',
              'User-Agent': 'JadwalPersib-Cloudflare-Worker',
              'X-GitHub-Api-Version': '2022-11-28'
            }
          }
        );

        if (!ghRes.ok) {
          const errText = await ghRes.text().catch(() => '');
          return jsonResponse({
            ok: false,
            configured: true,
            error: `GitHub API (${ghRes.status}): ${errText.slice(0, 140)}`
          }, 502);
        }

        const ghData = await ghRes.json();
        const latest = ghData && ghData.workflow_runs && ghData.workflow_runs[0];
        return jsonResponse({
          ok: true,
          configured: true,
          latestRun: latest
            ? {
                id: latest.id,
                status: latest.status,
                conclusion: latest.conclusion,
                event: latest.event,
                createdAt: latest.created_at,
                updatedAt: latest.updated_at,
                htmlUrl: latest.html_url
              }
            : null
        });
      } catch (err) {
        return jsonResponse({ ok: false, configured: true, error: err.message || 'Gagal mengecek status bot.' }, 500);
      }
    }

    // 3d. Admin API: Picu GitHub Actions auto-update.yml secara langsung (On-Demand Update)
    if (url.pathname === '/api/admin/trigger-update' && request.method === 'POST') {
      const hasPin = Boolean(env.ADMIN_PIN && env.ADMIN_PIN.trim());
      const hasGhToken = Boolean(env.GITHUB_DISPATCH_TOKEN && env.GITHUB_DISPATCH_TOKEN.trim());
      if (!hasPin || !hasGhToken) {
        return jsonResponse({
          ok: false,
          configured: false,
          error: 'Secret ADMIN_PIN atau GITHUB_DISPATCH_TOKEN belum dipasang di Cloudflare Workers.'
        }, 503);
      }

      try {
        let body = {};
        try {
          body = await request.json();
        } catch (_) {}
        const providedPin = ((request.headers.get('X-Admin-Pin') || (body && body.pin) || '') + '').trim();
        if (!providedPin || providedPin !== env.ADMIN_PIN.trim()) {
          return jsonResponse({ ok: false, unauthorized: true, error: 'PIN Admin salah. Periksa kembali PIN kamu.' }, 401);
        }

        const repo = (env.GITHUB_REPO || 'rakaboal/jadwalpersib').trim();
        const wf = (env.GITHUB_WORKFLOW_FILE || 'auto-update.yml').trim();
        const ghRes = await fetch(
          `https://api.github.com/repos/${repo}/actions/workflows/${wf}/dispatches`,
          {
            method: 'POST',
            headers: {
              Authorization: `Bearer ${env.GITHUB_DISPATCH_TOKEN.trim()}`,
              Accept: 'application/vnd.github+json',
              'Content-Type': 'application/json',
              'User-Agent': 'JadwalPersib-Cloudflare-Worker',
              'X-GitHub-Api-Version': '2022-11-28'
            },
            body: JSON.stringify({ ref: 'main' })
          }
        );

        if (ghRes.status === 204 || ghRes.ok) {
          return jsonResponse({
            ok: true,
            triggeredAt: new Date().toISOString(),
            message: 'Perintah update dikirim ke GitHub Actions! Data akan live dalam ±60–90 detik.'
          });
        }

        const errText = await ghRes.text().catch(() => '');
        return jsonResponse({
          ok: false,
          error: `Gagal memicu GitHub Actions (HTTP ${ghRes.status}): ${errText.slice(0, 160)}`
        }, 502);
      } catch (err) {
        return jsonResponse({ ok: false, error: err.message || 'Gagal menghubungi GitHub API.' }, 500);
      }
    }

    // 3e. Publik API: Ambil daftar aktif override Cedera & Sanksi pemain dari Cloudflare D1 (Instant Live)
    if (url.pathname === '/api/squad-overrides' && request.method === 'GET') {
      if (!env.PUSH_DB) {
        return jsonResponse({ ok: true, overrides: [] });
      }
      try {
        const overrides = await listSquadOverrides(env.PUSH_DB);
        return jsonResponse({ ok: true, overrides });
      } catch (err) {
        return jsonResponse({ ok: false, overrides: [], error: err.message || 'Gagal memuat status skuad.' }, 500);
      }
    }

    // 3f. Admin API: Tambah / Ubah / Hapus status Cedera & Sanksi pemain per kompetisi (Dilindungi ADMIN_PIN)
    if (url.pathname === '/api/admin/squad-override' && request.method === 'POST') {
      if (!env.PUSH_DB) {
        return jsonResponse({ ok: false, error: 'Database Cloudflare D1 (PUSH_DB) belum terhubung.' }, 503);
      }
      const hasPin = Boolean(env.ADMIN_PIN && env.ADMIN_PIN.trim());
      if (!hasPin) {
        return jsonResponse({ ok: false, error: 'Secret ADMIN_PIN belum dipasang di Cloudflare Workers.' }, 503);
      }

      try {
        let body = {};
        try {
          body = await request.json();
        } catch (_) {}

        const providedPin = ((request.headers.get('X-Admin-Pin') || (body && body.pin) || '') + '').trim();
        if (!providedPin || providedPin !== env.ADMIN_PIN.trim()) {
          return jsonResponse({ ok: false, unauthorized: true, error: 'PIN Admin salah. Periksa kembali PIN kamu.' }, 401);
        }

        await ensureSquadOverrideSchema(env.PUSH_DB);
        const action = String((body && body.action) || 'upsert').toLowerCase();

        if (action === 'delete') {
          if (body && body.id != null) {
            await env.PUSH_DB.prepare('DELETE FROM squad_overrides WHERE id = ?').bind(Number(body.id)).run();
          } else if (body && body.player_name) {
            const pName = String(body.player_name).trim();
            const comp = String(body.competition || '').trim();
            if (comp && comp !== 'Semua Kompetisi') {
              await env.PUSH_DB.prepare('DELETE FROM squad_overrides WHERE player_name = ? AND competition = ?')
                .bind(pName, comp)
                .run();
            } else {
              await env.PUSH_DB.prepare('DELETE FROM squad_overrides WHERE player_name = ?').bind(pName).run();
            }
          }
          const overrides = await listSquadOverrides(env.PUSH_DB);
          return jsonResponse({ ok: true, overrides });
        }

        const playerName = String((body && body.player_name) || '').trim();
        const statusRaw = String((body && body.status) || '').trim().toUpperCase();
        const competition = String((body && body.competition) || 'Semua Kompetisi').trim() || 'Semua Kompetisi';
        const label = String((body && body.label) || '').trim();
        const detail = String((body && body.detail) || '').trim();

        if (!playerName) {
          return jsonResponse({ ok: false, error: 'Pilih nama pemain terlebih dahulu.' }, 400);
        }

        if (statusRaw === 'FIT' || statusRaw === 'ACTIVE' || statusRaw === 'NORMAL') {
          if (competition === 'Semua Kompetisi') {
            await env.PUSH_DB.prepare('DELETE FROM squad_overrides WHERE player_name = ?').bind(playerName).run();
          } else {
            await env.PUSH_DB.prepare('DELETE FROM squad_overrides WHERE player_name = ? AND competition = ?')
              .bind(playerName, competition)
              .run();
          }
          const overrides = await listSquadOverrides(env.PUSH_DB);
          return jsonResponse({ ok: true, message: `${playerName} dikembalikan ke status Fit.`, overrides });
        }

        if (statusRaw !== 'INJURED' && statusRaw !== 'SUSPENDED') {
          return jsonResponse({ ok: false, error: 'Status harus FIT, INJURED, atau SUSPENDED.' }, 400);
        }

        const finalLabel = label || (statusRaw === 'INJURED' ? 'Cedera' : 'Sanksi / Akumulasi Kartu');
        const finalDetail = detail || (statusRaw === 'INJURED' ? 'Dalam pemantauan tim medis' : `Absen di ${competition}`);
        const nowIso = new Date().toISOString();

        await env.PUSH_DB.prepare(
          `INSERT INTO squad_overrides (player_name, competition, status, label, detail, updated_at)
           VALUES (?, ?, ?, ?, ?, ?)
           ON CONFLICT(player_name, competition) DO UPDATE SET
             status = excluded.status,
             label = excluded.label,
             detail = excluded.detail,
             updated_at = excluded.updated_at`
        )
          .bind(playerName, competition, statusRaw, finalLabel, finalDetail, nowIso)
          .run();

        const overrides = await listSquadOverrides(env.PUSH_DB);
        return jsonResponse({
          ok: true,
          message: `Status ${playerName} (${competition}) langsung live!`,
          overrides
        });
      } catch (err) {
        return jsonResponse({ ok: false, error: err.message || 'Gagal menyimpan status pemain.' }, 500);
      }
    }

    // 3g. Publik API: Live Score Real-Time via API-Football v3 + Global Cache Cloudflare D1 (90 detik)
    // Aman untuk puluhan ribu Bobotoh sekaligus: maksimal 1 request API-Football tiap 90 detik, 0 req di luar hari laga!
    if (url.pathname === '/api/live-score' && request.method === 'GET') {
      const apiKey = (env.APIFOOTBALL_KEY || '').trim();
      if (!apiKey) {
        return jsonResponse({
          ok: true,
          configured: false,
          hasMatch: false,
          message: 'API Live Score belum dikonfigurasi (APIFOOTBALL_KEY).'
        });
      }

      const windowInfo = await getPersibMatchdayWindow(env);
      if (!windowInfo.inWindow) {
        return jsonResponse({
          ok: true,
          configured: true,
          hasMatch: false,
          inWindow: false,
          kickoffUtc: windowInfo.kickoffUtc
        });
      }

      const LIVE_TTL_MS = 90 * 1000;
      const FINISHED_TTL_MS = 20 * 60 * 1000;
      const LOCK_MS = 20 * 1000;
      const nowMs = Date.now();
      const currentKickoff = windowInfo.kickoffUtc || '';

      let cachedRow = null;
      let prevLiveFixtureId = null;

      if (env.PUSH_DB) {
        try {
          await ensureLiveScoreCacheSchema(env.PUSH_DB);
          cachedRow = await env.PUSH_DB.prepare(
            `SELECT payload_json, fixture_id, kickoff_utc, is_live, is_finished, quota_remaining, fetched_at, lock_until
             FROM live_score_cache
             WHERE id = 1`
          ).first();

          if (cachedRow && cachedRow.kickoff_utc === currentKickoff) {
            const fetchedMs = Date.parse(cachedRow.fetched_at || '');
            const ageMs = Number.isNaN(fetchedMs) ? Infinity : nowMs - fetchedMs;
            const ttl = cachedRow.is_finished ? FINISHED_TTL_MS : LIVE_TTL_MS;

            // Kembalikan cache global D1 jika masih segar (< 90 detik, atau < 20 menit saat FT)
            if (ageMs < ttl) {
              return new Response(cachedRow.payload_json, {
                status: 200,
                headers: {
                  'Content-Type': 'application/json; charset=utf-8',
                  'Cache-Control': 'no-store',
                  'X-Live-Cache': 'HIT'
                }
              });
            }

            // Anti thundering-herd: jika Worker lain sedang fetch saat ini, kembalikan cache terakhir
            if (Number(cachedRow.lock_until || 0) > nowMs) {
              return new Response(cachedRow.payload_json, {
                status: 200,
                headers: {
                  'Content-Type': 'application/json; charset=utf-8',
                  'Cache-Control': 'no-store',
                  'X-Live-Cache': 'STALE-LOCKED'
                }
              });
            }

            if (cachedRow.is_live && cachedRow.fixture_id) {
              prevLiveFixtureId = cachedRow.fixture_id;
            }
          }

          // Klaim distributed lock singkat di D1 agar hanya 1 Worker yang menembak API-Football
          if (!cachedRow) {
            await env.PUSH_DB.prepare(
              `INSERT OR IGNORE INTO live_score_cache
               (id, payload_json, kickoff_utc, is_live, is_finished, fetched_at, lock_until)
               VALUES (1, ?, ?, 0, 0, '1970-01-01T00:00:00.000Z', 0)`
            )
              .bind(JSON.stringify({ ok: true, configured: true, hasMatch: false, inWindow: true }), currentKickoff)
              .run();
          }

          const lockRes = await env.PUSH_DB.prepare(
            `UPDATE live_score_cache
             SET lock_until = ?
             WHERE id = 1 AND lock_until <= ?`
          )
            .bind(nowMs + LOCK_MS, nowMs)
            .run();

          if (lockRes?.meta?.changes === 0 && cachedRow && cachedRow.kickoff_utc === currentKickoff) {
            return new Response(cachedRow.payload_json, {
              status: 200,
              headers: {
                'Content-Type': 'application/json; charset=utf-8',
                'Cache-Control': 'no-store',
                'X-Live-Cache': 'STALE-RACE'
              }
            });
          }
        } catch (dbErr) {
          console.error('D1 live_score_cache read/lock error:', dbErr);
        }
      }

      try {
        const freshData = await fetchApiFootballPersibLive(apiKey, prevLiveFixtureId);
        const freshJson = JSON.stringify(freshData);

        if (env.PUSH_DB) {
          try {
            await env.PUSH_DB.prepare(
              `INSERT INTO live_score_cache
               (id, payload_json, fixture_id, kickoff_utc, is_live, is_finished, quota_remaining, fetched_at, lock_until)
               VALUES (1, ?, ?, ?, ?, ?, ?, ?, 0)
               ON CONFLICT(id) DO UPDATE SET
                 payload_json = excluded.payload_json,
                 fixture_id = excluded.fixture_id,
                 kickoff_utc = excluded.kickoff_utc,
                 is_live = excluded.is_live,
                 is_finished = excluded.is_finished,
                 quota_remaining = excluded.quota_remaining,
                 fetched_at = excluded.fetched_at,
                 lock_until = 0`
            )
              .bind(
                freshJson,
                freshData.fixtureId || null,
                currentKickoff,
                freshData.isLive ? 1 : 0,
                freshData.finished ? 1 : 0,
                freshData.quotaRemaining != null ? String(freshData.quotaRemaining) : null,
                freshData.fetchedAt
              )
              .run();
          } catch (saveErr) {
            console.error('D1 live_score_cache save error:', saveErr);
          }
        }

        return new Response(freshJson, {
          status: 200,
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'Cache-Control': 'no-store',
            'X-Live-Cache': 'MISS'
          }
        });
      } catch (err) {
        // Lepas lock agar request berikutnya bisa mencoba lagi
        if (env.PUSH_DB) {
          try {
            await env.PUSH_DB.prepare('UPDATE live_score_cache SET lock_until = 0 WHERE id = 1').run();
          } catch (_) {}
        }
        // Jika ada cache valid untuk laga yang sama, kembalikan saja daripada error
        if (cachedRow && cachedRow.kickoff_utc === currentKickoff && cachedRow.payload_json) {
          return new Response(cachedRow.payload_json, {
            status: 200,
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              'Cache-Control': 'no-store',
              'X-Live-Cache': 'STALE-FALLBACK'
            }
          });
        }
        return jsonResponse({ ok: false, configured: true, hasMatch: false, error: err.message || 'Gagal mengambil live score.' }, 502);
      }
    }

    // 3h. Admin API: Cek Koneksi & Sisa Kuota API-Football v3 (endpoint /status gratis, 0 kuota!)
    if (url.pathname === '/api/admin/live-score-test' && request.method === 'GET') {
      const hasPin = Boolean(env.ADMIN_PIN && env.ADMIN_PIN.trim());
      if (!hasPin) {
        return jsonResponse({ ok: false, error: 'Secret ADMIN_PIN belum dipasang di Cloudflare Workers.' }, 503);
      }
      const providedPin = (request.headers.get('X-Admin-Pin') || '').trim();
      if (!providedPin || providedPin !== env.ADMIN_PIN.trim()) {
        return jsonResponse({ ok: false, unauthorized: true, error: 'PIN Admin tidak valid.' }, 401);
      }

      const apiKey = (env.APIFOOTBALL_KEY || '').trim();
      const windowInfo = await getPersibMatchdayWindow(env);

      if (!apiKey) {
        return jsonResponse({
          ok: true,
          configured: false,
          window: windowInfo,
          message: 'Secret APIFOOTBALL_KEY belum dipasang di Cloudflare Workers → Settings → Variables and Secrets.'
        });
      }

      try {
        const statusRes = await fetch('https://v3.football.api-sports.io/status', {
          headers: {
            'x-apisports-key': apiKey,
            Accept: 'application/json'
          }
        });
        const statusData = await statusRes.json().catch(() => ({}));
        if (!statusRes.ok || (statusData.errors && Object.keys(statusData.errors).length > 0)) {
          const errDetail = statusData.errors ? Object.values(statusData.errors).join('; ') : `HTTP ${statusRes.status}`;
          return jsonResponse({
            ok: false,
            configured: true,
            window: windowInfo,
            error: `API-Football menolak key: ${errDetail}`
          }, 502);
        }

        const resp = statusData.response || {};
        const sub = resp.subscription || {};
        const req = resp.requests || {};

        return jsonResponse({
          ok: true,
          configured: true,
          active: Boolean(sub.active),
          plan: sub.plan || 'Free',
          requestsCurrent: Number(req.current ?? 0),
          requestsLimit: Number(req.limit_day ?? 100),
          window: windowInfo
        });
      } catch (err) {
        return jsonResponse({
          ok: false,
          configured: true,
          window: windowInfo,
          error: err.message || 'Gagal menghubungi API-Football.'
        }, 502);
      }
    }

    // 4. Fallback: layani semua file statis (index.html, sw.js, manifest.json, assets/, data/)
    return env.ASSETS.fetch(request);
  },

  // Cron Trigger otomatis Cloudflare (setiap 5 menit)
  async scheduled(event, env, ctx) {
    ctx.waitUntil(processMatchReminders(env));
  }
};
