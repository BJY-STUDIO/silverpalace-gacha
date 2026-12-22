// Cloudflare Pages Worker: proxy gacha API / official news with CORS,
// and mint all-pool records from a single account credential set.
// NOTE: SDK_PUB / GACHA_SECRET are Cloudflare secrets (env), NEVER committed.
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type',
};

function json(obj, status = 200) {
  return new Response(JSON.stringify(obj), {
    status, headers: { ...CORS, 'Content-Type': 'application/json' },
  });
}

async function proxy(request, target) {
  const newRequest = new Request(target, {
    method: request.method,
    headers: { ...Object.fromEntries(request.headers.entries()), 'Host': new URL(target).host },
    body: (request.method === 'GET' || request.method === 'HEAD') ? undefined : request.body,
  });
  const response = await fetch(newRequest);
  const headers = new Headers(response.headers);
  for (const [k, v] of Object.entries(CORS)) headers.set(k, v);
  return new Response(response.body, { status: response.status, statusText: response.statusText, headers });
}

// ---- compact MD5 (public-domain algorithm, generic; not a game secret) ----
function md5(string) {
  function rl(n, c) { return (n << c) | (n >>> (32 - c)); }
  function au(x, y) { const l = (x & 0xFFFF) + (y & 0xFFFF); return (((x >> 16) + (y >> 16) + (l >> 16)) << 16) | (l & 0xFFFF); }
  function cmn(q, a, b, x, s, t) { return au(rl(au(au(a, q), au(x, t)), s), b); }
  function ff(a, b, c, d, x, s, t) { return cmn((b & c) | (~b & d), a, b, x, s, t); }
  function gg(a, b, c, d, x, s, t) { return cmn((b & d) | (c & ~d), a, b, x, s, t); }
  function hh(a, b, c, d, x, s, t) { return cmn(b ^ c ^ d, a, b, x, s, t); }
  function ii(a, b, c, d, x, s, t) { return cmn(c ^ (b | ~d), a, b, x, s, t); }
  function tb(str) {
    const n = str.length, blk = [];
    for (let i = 0; i < n * 8; i += 8) blk[i >> 5] |= (str.charCodeAt(i / 8) & 0xFF) << (i % 32);
    return blk;
  }
  function bh(bin) {
    const hex = '0123456789abcdef'; let s = '';
    for (let i = 0; i < bin.length * 4; i++) s += hex.charAt((bin[i >> 2] >> ((i % 4) * 8 + 4)) & 0xF) + hex.charAt((bin[i >> 2] >> ((i % 4) * 8)) & 0xF);
    return s;
  }
  // UTF-8 encode
  const utf8 = unescape(encodeURIComponent(string));
  const x = tb(utf8); const len = utf8.length * 8;
  x[len >> 5] |= 0x80 << (len % 32); x[(((len + 64) >>> 9) << 4) + 14] = len;
  let a = 1732584193, b = -271733879, c = -1732584194, d = 271733878;
  for (let i = 0; i < x.length; i += 16) {
    const oa = a, ob = b, oc = c, od = d;
    a = ff(a, b, c, d, x[i] || 0, 7, -680876936); d = ff(d, a, b, c, x[i + 1] || 0, 12, -389564586);
    c = ff(c, d, a, b, x[i + 2] || 0, 17, 606105819); b = ff(b, c, d, a, x[i + 3] || 0, 22, -1044525330);
    a = ff(a, b, c, d, x[i + 4] || 0, 7, -176418897); d = ff(d, a, b, c, x[i + 5] || 0, 12, 1200080426);
    c = ff(c, d, a, b, x[i + 6] || 0, 17, -1473231341); b = ff(b, c, d, a, x[i + 7] || 0, 22, -45705983);
    a = ff(a, b, c, d, x[i + 8] || 0, 7, 1770035416); d = ff(d, a, b, c, x[i + 9] || 0, 12, -1958414417);
    c = ff(c, d, a, b, x[i + 10] || 0, 17, -42063); b = ff(b, c, d, a, x[i + 11] || 0, 22, -1990404162);
    a = ff(a, b, c, d, x[i + 12] || 0, 7, 1804603682); d = ff(d, a, b, c, x[i + 13] || 0, 12, -40341101);
    c = ff(c, d, a, b, x[i + 14] || 0, 17, -1502002290); b = ff(b, c, d, a, x[i + 15] || 0, 22, 1236535329);
    a = gg(a, b, c, d, x[i + 1] || 0, 5, -165796510); d = gg(d, a, b, c, x[i + 6] || 0, 9, -1069501632);
    c = gg(c, d, a, b, x[i + 11] || 0, 14, 643717713); b = gg(b, c, d, a, x[i] || 0, 20, -373897302);
    a = gg(a, b, c, d, x[i + 5] || 0, 5, -701558691); d = gg(d, a, b, c, x[i + 10] || 0, 9, 38016083);
    c = gg(c, d, a, b, x[i + 15] || 0, 14, -660478335); b = gg(b, c, d, a, x[i + 4] || 0, 20, -405537848);
    a = gg(a, b, c, d, x[i + 9] || 0, 5, 568446438); d = gg(d, a, b, c, x[i + 14] || 0, 9, -1019803690);
    c = gg(c, d, a, b, x[i + 3] || 0, 14, -187363961); b = gg(b, c, d, a, x[i + 8] || 0, 20, 1163531501);
    a = gg(a, b, c, d, x[i + 13] || 0, 5, -1444681467); d = gg(d, a, b, c, x[i + 2] || 0, 9, -51403784);
    c = gg(c, d, a, b, x[i + 7] || 0, 14, 1735328473); b = gg(b, c, d, a, x[i + 12] || 0, 20, -1926607734);
    a = hh(a, b, c, d, x[i + 5] || 0, 4, -378558); d = hh(d, a, b, c, x[i + 8] || 0, 11, -2022574463);
    c = hh(c, d, a, b, x[i + 11] || 0, 16, 1839030562); b = hh(b, c, d, a, x[i + 14] || 0, 23, -35309556);
    a = hh(a, b, c, d, x[i + 1] || 0, 4, -1530992060); d = hh(d, a, b, c, x[i + 4] || 0, 11, 1272893353);
    c = hh(c, d, a, b, x[i + 7] || 0, 16, -155497632); b = hh(b, c, d, a, x[i + 10] || 0, 23, -1094730640);
    a = hh(a, b, c, d, x[i + 13] || 0, 4, 681279174); d = hh(d, a, b, c, x[i] || 0, 11, -358537222);
    c = hh(c, d, a, b, x[i + 3] || 0, 16, -722521979); b = hh(b, c, d, a, x[i + 6] || 0, 23, 76029189);
    a = hh(a, b, c, d, x[i + 9] || 0, 4, -640364487); d = hh(d, a, b, c, x[i + 12] || 0, 11, -421815835);
    c = hh(c, d, a, b, x[i + 15] || 0, 16, 530742520); b = hh(b, c, d, a, x[i + 2] || 0, 23, -995338651);
    a = ii(a, b, c, d, x[i] || 0, 6, -198630844); d = ii(d, a, b, c, x[i + 7] || 0, 10, 1126891415);
    c = ii(c, d, a, b, x[i + 14] || 0, 15, -1416354905); b = ii(b, c, d, a, x[i + 5] || 0, 21, -57434055);
    a = ii(a, b, c, d, x[i + 12] || 0, 6, 1700485571); d = ii(d, a, b, c, x[i + 3] || 0, 10, -1894986606);
    c = ii(c, d, a, b, x[i + 10] || 0, 15, -1051523); b = ii(b, c, d, a, x[i + 1] || 0, 21, -2054922799);
    a = ii(a, b, c, d, x[i + 8] || 0, 6, 1873313359); d = ii(d, a, b, c, x[i + 15] || 0, 10, -30611744);
    c = ii(c, d, a, b, x[i + 6] || 0, 15, -1560198380); b = ii(b, c, d, a, x[i + 13] || 0, 21, 1309151649);
    a = ii(a, b, c, d, x[i + 4] || 0, 6, -145523070); d = ii(d, a, b, c, x[i + 11] || 0, 10, -1120210379);
    c = ii(c, d, a, b, x[i + 2] || 0, 15, 718787259); b = ii(b, c, d, a, x[i + 9] || 0, 21, -343485551);
    a = au(a, oa); b = au(b, ob); c = au(c, oc); d = au(d, od);
  }
  return bh([a, b, c, d]);
}

const b64 = {
  enc: (buf) => btoa(String.fromCharCode(...new Uint8Array(buf))),
  dec: (s) => Uint8Array.from(atob(s), c => c.charCodeAt(0)),
};

async function deriveKey(serverPubB64) {
  const serverPub = await crypto.subtle.importKey('spki', b64.dec(serverPubB64), { name: 'ECDH', namedCurve: 'P-256' }, false, []);
  const pair = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, true, ['deriveBits']);
  const clientSpki = await crypto.subtle.exportKey('spki', pair.publicKey);
  const shared = await crypto.subtle.deriveBits({ name: 'ECDH', public: serverPub }, pair.privateKey, 256);
  const hash = await crypto.subtle.digest('SHA-256', shared);
  const key = await crypto.subtle.importKey('raw', hash, { name: 'AES-GCM' }, false, ['encrypt', 'decrypt']);
  return { key, clientPubB64: b64.enc(clientSpki) };
}

async function authorizeTicket(cfg, cred) {
  const { key, clientPubB64 } = await deriveKey(cfg.sdkPub);
  const payload = JSON.stringify({ channelToken: cred.channelToken, heiToken: cred.heiToken, udid: cred.udid, channelName: cred.channelName });
  const nonce = crypto.getRandomValues(new Uint8Array(12));
  const ct = await crypto.subtle.encrypt({ name: 'AES-GCM', iv: nonce }, key, new TextEncoder().encode(payload));
  const body = b64.enc((() => { const a = new Uint8Array(12 + ct.byteLength); a.set(nonce, 0); a.set(new Uint8Array(ct), 12); return a; })());
  const headers = {
    'Content-Type': 'application/json', 'Lys-Service': 'app', 'Lys-Client-Pub': clientPubB64,
    'lys-request-base64encoded': 'true', 'sdk-udid': cred.udid, 'sdk-appid': 'silver',
    'sdk-channelname': cred.channelName, 'sdk-gameversion': cfg.gameVersion, 'sdk-platform': cfg.platform,
    'Lys-TraceId': crypto.randomUUID().replace(/-/g, ''), 'Lys-DcAppId': cfg.dcAppId,
    'Lys-SessionId': crypto.randomUUID().replace(/-/g, '').toUpperCase(), 'Lys-PageSource': 'login',
  };
  const r = await fetch(cfg.sdkBase + '/api/v3/passport/authorize', { method: 'POST', headers, body });
  const doc = await r.json();
  if (doc.code !== 0) throw new Error('authorize code=' + doc.code + ' ' + (doc.message || ''));
  const data = b64.dec(doc.data);
  const pt = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: data.slice(0, 12) }, key, data.slice(12));
  const auth = JSON.parse(new TextDecoder().decode(pt));
  if (!auth.ticket) throw new Error('no ticket');
  return auth.ticket;
}

async function redirectToken(cfg, cred, poolId, ticket) {
  const tz = cfg.timeoffset != null ? cfg.timeoffset : 28800;
  const q = {
    inapp: '1', lang: cfg.lang, packtype: 'release', pool_id: String(poolId), region: cfg.region,
    role_id: cred.roleId, ticket, timeoffset: String(tz), timestamp: String(Math.floor(Date.now() / 1000)),
    udid: cred.udid, user_id: cred.userId, world_id: cred.worldId,
  };
  const formatted = Object.keys(q).sort().map(k => k + '=' + encodeURIComponent(q[k])).join('&');
  const sign = md5(formatted + cfg.secret);
  const r = await fetch(cfg.gachaOrigin + '/gacha/redirect?' + formatted + '&sign=' + sign, { redirect: 'manual' });
  const html = await r.text();
  const m = html.match(/GACHA_ACCESS_TOKEN\s*=\s*"([^"]+)"/);
  if (!m) throw new Error('redirect no token (status ' + r.status + ')');
  return m[1];
}

const sleep = (ms) => new Promise(r => setTimeout(r, ms));

async function fetchList(cfg, token) {
  const records = []; let cursor = '', page = 1; const seen = new Set();
  while (page <= 500) {
    const u = cfg.gachaOrigin + '/server/index.php/gacha/get_list?page=' + page + '&cursor=' + encodeURIComponent(cursor) + '&t=' + Date.now();
    let d = null;
    for (let attempt = 0; attempt < 5; attempt++) {
      const r = await fetch(u, { headers: { 'Authorization': 'Bearer ' + token } });
      d = await r.json();
      if (d.code === 0) break;
      const desc = String(d.desc || '');
      if (/busy|频繁|频繁|429|too many|rate/i.test(desc)) { await sleep(1200 * (attempt + 1)); continue; }
      throw new Error('get_list ' + desc);
    }
    if (!d || d.code !== 0) throw new Error('get_list ' + (d && d.desc || 'retry exhausted'));
    const rows = (d.data && d.data.log_data) || [];
    for (const row of rows) records.push({ pool_type_name: row.pool_type_name, item_name: row.item_name, item_type_name: row.item_type_name, date: row.date, level: row.level });
    const nxt = d.data && d.data.next_cursor;
    if (!nxt || !rows.length || seen.has(nxt)) break;
    seen.add(nxt); cursor = nxt; page++;
    await sleep(350);
  }
  return records;
}

async function mintToken(request, env) {
  if (!env.SDK_PUB || !env.GACHA_SECRET) return json({ error: 'server keys not configured (set SDK_PUB / GACHA_SECRET secrets)' }, 503);
  let body; try { body = await request.json(); } catch { return json({ error: 'invalid json' }, 400); }
  const cred = {
    channelToken: body.channelToken, heiToken: body.heiToken, udid: body.udid,
    roleId: body.roleId, userId: body.userId, worldId: body.worldId,
    channelName: body.channelName || 'mobile',
  };
  if (!cred.channelToken || !cred.heiToken || !cred.udid || !cred.roleId || !cred.userId || !cred.worldId)
    return json({ error: 'missing credentials (channelToken/heiToken/udid/roleId/userId/worldId)' }, 400);
  if (!body.pool_id) return json({ error: 'missing pool_id' }, 400);
  const cfg = {
    sdkPub: env.SDK_PUB, secret: env.GACHA_SECRET,
    sdkBase: body.sdkBase || 'https://loginapi.leyuansu.com/v3',
    gachaOrigin: body.gachaOrigin || 'https://pd-release-cn-gacha.happyelement.com.cn',
    region: body.region || 'cn', lang: body.lang || 'c_zh',
    platform: body.platform || 'apple_release', dcAppId: body.dcAppId || 'silver_ioscn_prod',
    gameVersion: body.gameVersion || '1001.0.1', timeoffset: body.timeoffset,
  };
  try {
    const ticket = await authorizeTicket(cfg, cred);
    await sleep(300);
    const token = await redirectToken(cfg, cred, body.pool_id, ticket);
    return json({ pool_id: String(body.pool_id), token });
  } catch (e) { return json({ error: String(e.message || e) }, 502); }
}

async function mintAll(request, env) {
  if (!env.SDK_PUB || !env.GACHA_SECRET) return json({ error: 'server keys not configured (set SDK_PUB / GACHA_SECRET secrets)' }, 503);
  let body; try { body = await request.json(); } catch { return json({ error: 'invalid json' }, 400); }
  const cred = {
    channelToken: body.channelToken, heiToken: body.heiToken, udid: body.udid,
    roleId: body.roleId, userId: body.userId, worldId: body.worldId,
    channelName: body.channelName || 'mobile',
  };
  if (!cred.channelToken || !cred.heiToken || !cred.udid || !cred.roleId || !cred.userId || !cred.worldId)
    return json({ error: 'missing credentials (channelToken/heiToken/udid/roleId/userId/worldId)' }, 400);
  const cfg = {
    sdkPub: env.SDK_PUB, secret: env.GACHA_SECRET,
    sdkBase: body.sdkBase || 'https://loginapi.leyuansu.com/v3',
    gachaOrigin: body.gachaOrigin || 'https://pd-release-cn-gacha.happyelement.com.cn',
    region: body.region || 'cn', lang: body.lang || 'c_zh',
    platform: body.platform || 'apple_release', dcAppId: body.dcAppId || 'silver_ioscn_prod',
    gameVersion: body.gameVersion || '1001.0.1', timeoffset: body.timeoffset,
  };
  const pools = body.pools || ['1001', '1002', '2001', '3001', '4001'];
  const out = {};
  for (const pid of pools) {
    try {
      const ticket = await authorizeTicket(cfg, cred);
      await sleep(400);
      const token = await redirectToken(cfg, cred, pid, ticket);
      out[pid] = { records: await fetchList(cfg, token) };
    } catch (e) { out[pid] = { error: String(e.message || e) }; }
    await sleep(600);
  }
  return json({ pools: out });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method === 'OPTIONS') return new Response(null, { headers: CORS });

    if (url.pathname === '/api/mint-token' && request.method === 'POST') return mintToken(request, env);
    if (url.pathname === '/api/mint-all' && request.method === 'POST') return mintAll(request, env);

    if (url.pathname.startsWith('/api/')) {
      const apiPath = url.pathname.replace('/api', '');
      return proxy(request, 'https://pd-release-cn-gacha.happyelement.com.cn' + apiPath + url.search);
    }
    if (url.pathname.startsWith('/news/')) {
      const newsPath = url.pathname.slice('/news/'.length);
      return proxy(request, 'https://silverpalace.leyuansu.com/server/index.php/home/' + newsPath + url.search);
    }
    return env.ASSETS.fetch(request);
  },
};