// Dedicated, authenticated loopback provider sidecar for the Qt client.
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const runtimeRoot = __dirname;
const runtimeModule = (...parts) => path.join(runtimeRoot, 'node_modules', ...parts);
const { server, song_url } = require(runtimeModule('@neteasecloudmusicapienhanced', 'api'));
const ncmRequest = require(runtimeModule('@neteasecloudmusicapienhanced', 'api', 'util', 'request'));
const ncmCreateOption = require(runtimeModule('@neteasecloudmusicapienhanced', 'api', 'util', 'option'));
const NETEASE_PORT = Number(process.env.BETA_NETEASE_PORT || 3010);
const QQ_PORT = Number(process.env.BETA_QQ_PORT || 3210);
const PARENT_PID = Number(process.env.BETA_PARENT_PID || 0);
const SIDECAR_TOKEN = String(process.env.BETA_SIDECAR_TOKEN || '');

if (SIDECAR_TOKEN.length < 32) {
  throw new Error('BETA_SIDECAR_TOKEN is missing or invalid');
}

let apiApp = null;
let qqServer = null;

// Guard against transient network/socket rejections (e.g. after Windows sleep/wake
// or upstream TLS resets) so a single failed upstream request never terminates the
// entire sidecar process and breaks playback permanently.
process.on('unhandledRejection', (reason) => {
  const msg = reason && reason.message ? reason.message : String(reason || 'unknown');
  console.error('[Sidecar] Unhandled rejection:', msg);
});
process.on('uncaughtException', (error) => {
  const msg = error && error.message ? error.message : String(error || 'unknown');
  console.error('[Sidecar] Uncaught exception:', msg);
});

function tokenMatches(candidate) {
  const actual = Buffer.from(String(candidate || ''));
  const expected = Buffer.from(SIDECAR_TOKEN);
  return actual.length === expected.length && crypto.timingSafeEqual(actual, expected);
}

function extractCookieValue(cookie, name) {
  if (!cookie) return '';
  const match = String(cookie).match(new RegExp(`(?:^|;\\s*)${name}=([^;]+)`));
  return match ? decodeURIComponent(match[1].trim()) : '';
}

function extractQqUin(cookie) {
  const raw = extractCookieValue(cookie, 'uin')
    || extractCookieValue(cookie, 'p_uin')
    || extractCookieValue(cookie, 'wxuin');
  return raw.replace(/^[oO]+/, '');
}

function computeQqGtk(key) {
  let hash = 5381;
  for (let i = 0; i < key.length; i += 1) {
    hash += (hash << 5) + key.charCodeAt(i);
  }
  return hash & 0x7fffffff;
}

async function resolveQqNumericSongId(songmid, cookie) {
  if (!songmid) return 0;
  try {
    const resp = await fetch('https://u.y.qq.com/cgi-bin/musicu.fcg', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Referer': 'https://y.qq.com/',
        'Origin': 'https://y.qq.com',
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        ...(cookie ? { Cookie: cookie } : {})
      },
      body: JSON.stringify({
        comm: { ct: 24, cv: 0 },
        songinfo: {
          method: 'get_song_detail_yqq',
          module: 'music.pf_song_detail_svr',
          param: { song_mid: songmid }
        }
      })
    });
    const json = await resp.json();
    const id = Number(json?.songinfo?.data?.track_info?.id || 0);
    return Number.isFinite(id) && id > 0 ? id : 0;
  } catch (_) {
    return 0;
  }
}

async function handleQqCloudLike(query, cookie) {
  const songmid = String(query.songmid || '').trim();
  const like = String(query.like || 'true') !== 'false';
  let songId = Number(query.songid || 0);
  if (!cookie) {
    return { ok: false, code: -1, message: '未登录 QQ 音乐' };
  }
  const uin = extractQqUin(cookie);
  const gtkKey = extractCookieValue(cookie, 'qqmusic_key')
    || extractCookieValue(cookie, 'qm_keyst')
    || extractCookieValue(cookie, 'p_skey')
    || extractCookieValue(cookie, 'skey')
    || '';
  if (!uin || !gtkKey) {
    return { ok: false, code: -2, message: 'QQ 音乐登录凭据缺少 UIN 或会话密钥' };
  }
  const gtk = computeQqGtk(gtkKey);
  if (!Number.isFinite(songId) || songId <= 0) {
    songId = await resolveQqNumericSongId(songmid, cookie);
  }

  // 方式 1：现代 QQ 音乐 musicu.fcg 歌单写接口（dirId=201 为「我喜欢」）
  if (songId > 0) {
    try {
      const musicuPayload = {
        comm: { ct: 24, cv: 0, uin, g_tk: gtk, format: 'json' },
        req_0: {
          module: 'music.musicasset.PlaylistBaseWrite',
          method: like ? 'AddSonglist' : 'DelSonglist',
          param: {
            dirId: 201,
            v_songInfo: [{ songType: 0, songId }]
          }
        }
      };
      const resp = await fetch(`https://u.y.qq.com/cgi-bin/musicu.fcg?g_tk=${gtk}`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Referer': 'https://y.qq.com/',
          'Origin': 'https://y.qq.com',
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          'Cookie': cookie
        },
        body: JSON.stringify(musicuPayload)
      });
      const json = await resp.json();
      const topCode = Number(json?.code ?? -1);
      const reqCode = Number(json?.req_0?.code ?? -1);
      // 0 = 成功；AddSonglist 时部分重复添加返回 110023/110002 也视为已在喜欢列表中
      if (topCode === 0 && (reqCode === 0 || (like && (reqCode === 110023 || reqCode === 110002)))) {
        return { ok: true, code: reqCode, songId, via: 'musicu' };
      }
    } catch (_) {}
  }

  // 方式 2：兼容回退至 c6.y.qq.com 传统歌单增删接口
  try {
    const endpoint = like
      ? `https://c6.y.qq.com/splcloud/fcgi-bin/fcg_music_add2songdir.fcg?g_tk=${gtk}`
      : `https://c6.y.qq.com/splcloud/fcgi-bin/fcg_music_delbatchsong.fcg?g_tk=${gtk}`;
    const bodyParams = like
      ? new URLSearchParams({
          loginUin: uin, hostUin: '0', format: 'json', inCharset: 'utf8', outCharset: 'utf-8',
          notice: '0', platform: 'yqq.post', needNewCode: '0', uin,
          midlist: songmid, typelist: '13', dirid: '201', addtype: '',
          formsender: '4', source: '153', r2: '0', r3: '1', utf8: '1', g_tk: String(gtk)
        })
      : new URLSearchParams({
          loginUin: uin, hostUin: '0', format: 'json', inCharset: 'utf8', outCharset: 'utf-8',
          notice: '0', platform: 'yqq.post', needNewCode: '0', uin,
          dirid: '201', ids: String(songId || ''), source: '103', types: '3',
          formsender: '4', flag: '2', utf8: '1', from: '3', g_tk: String(gtk)
        });
    const resp = await fetch(endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'Referer': 'https://y.qq.com/portal/profile.html',
        'Origin': 'https://y.qq.com',
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        'Cookie': cookie
      },
      body: bodyParams.toString()
    });
    const text = await resp.text();
    let json = {};
    try { json = JSON.parse(text); } catch (_) {}
    const code = Number(json?.code ?? -1);
    if (code === 0) {
      return { ok: true, code: 0, songId, via: 'fcg' };
    }
    return { ok: false, code, message: json?.msg || 'QQ 音乐云端接口拒绝了该请求（请尝试重新登录）' };
  } catch (err) {
    return { ok: false, code: -3, message: err?.message || '网络请求失败' };
  }
}

function mapNeteaseLevelToBr(level) {
  const key = String(level || '').toLowerCase();
  if (key === 'hires' || key === 'jymaster' || key === 'sky' || key === 'lossless') return 999000;
  if (key === 'exhigh') return 320000;
  if (key === 'higher') return 192000;
  return 128000;
}

async function handleNeteaseSongUrlV1(query, cookie) {
  const id = String(query.id || '').trim();
  const level = String(query.level || 'exhigh').trim() || 'exhigh';
  if (!id) {
    return { code: 400, data: [], message: 'missing id' };
  }
  // @neteasecloudmusicapienhanced/api 4.38 switched /song/url/v1 to xeapi which
  // currently returns HTTP 404 upstream. Call the same endpoint via weapi first
  // (which supports lossless/exhigh/standard with full metadata), and fall back
  // to /song/url (eapi) if needed.
  try {
    const res = await ncmRequest(
      '/api/song/enhance/player/url/v1',
      { ids: `[${id}]`, level, encodeType: 'flac' },
      ncmCreateOption({ ...query, cookie }, 'weapi'),
    );
    const body = res && res.body;
    const first = Array.isArray(body?.data) ? body.data[0] : null;
    if (body && body.code === 200 && first && first.url) {
      return body;
    }
  } catch (err) {
    const msg = err && err.message ? err.message : String(err || 'unknown');
    console.error('[Sidecar] NetEase weapi url/v1 fallback:', msg);
  }
  try {
    const fallback = await song_url({
      id,
      br: mapNeteaseLevelToBr(level),
      cookie,
    });
    if (fallback && fallback.body && Array.isArray(fallback.body.data)) {
      return fallback.body;
    }
  } catch (err) {
    const msg = err && err.message ? err.message : String(err || 'unknown');
    console.error('[Sidecar] NetEase song_url fallback failed:', msg);
  }
  return { code: 200, data: [] };
}

function protectApp(app, service) {
  if (Array.isArray(app.middleware)) {
    const guard = async (ctx, next) => {
      if (!tokenMatches(ctx.get('X-Beta-Sidecar-Token'))) {
        ctx.status = 403;
        ctx.body = { code: 403, message: 'Forbidden' };
        return;
      }
      if (ctx.path === '/__beta_health') {
        ctx.set('X-Beta-Sidecar', service);
        ctx.status = 200;
        ctx.body = { ok: true, service };
        return;
      }
      if (service === 'qq' && ctx.path === '/__beta_qq_like') {
        ctx.status = 200;
        ctx.body = await handleQqCloudLike(ctx.query || {}, ctx.get('Cookie') || '');
        return;
      }
      await next();
    };
    app.use(guard);
    const middleware = app.middleware.pop();
    app.middleware.unshift(middleware);
    return;
  }

  const guard = (req, res, next) => {
    if (!tokenMatches(req.get('X-Beta-Sidecar-Token'))) {
      res.status(403).json({ code: 403, message: 'Forbidden' });
      return;
    }
    if (req.path === '/__beta_health') {
      res.setHeader('X-Beta-Sidecar', service);
      res.status(200).json({ ok: true, service });
      return;
    }
    if (service === 'netease' && req.path === '/song/url/v1' && req.query?.unblock !== 'true') {
      handleNeteaseSongUrlV1(req.query || {}, req.get('Cookie') || '')
        .then((body) => res.status(200).json(body))
        .catch((err) => {
          console.error('[Sidecar] NetEase url/v1 handler error:', err?.message || err);
          res.status(200).json({ code: 500, data: [] });
        });
      return;
    }
    next();
  };
  app.use(guard);
  const stack = app._router?.stack || app.router?.stack;
  if (!Array.isArray(stack) || stack.length === 0) {
    throw new Error(`Unable to install ${service} sidecar guard`);
  }
  const layer = stack.pop();
  stack.unshift(layer);
}

async function start() {
  apiApp = await server.serveNcmApi({ port: NETEASE_PORT, host: '127.0.0.1', checkVersion: false });
  protectApp(apiApp, 'netease');
  if (apiApp && apiApp.server) {
    apiApp.server.keepAliveTimeout = 15000;
    apiApp.server.headersTimeout = 20000;
  }
  console.log(`[NetEase API] Ready on http://127.0.0.1:${NETEASE_PORT}`);

  const qqApp = require(runtimeModule('@sansenjian', 'qq-music-api'));
  protectApp(qqApp, 'qq');
  await new Promise((resolve, reject) => {
    qqServer = qqApp.listen(QQ_PORT, '127.0.0.1', resolve);
    qqServer.once('error', reject);
  });
  if (qqServer) {
    qqServer.keepAliveTimeout = 15000;
    qqServer.headersTimeout = 20000;
  }
  console.log(`[QQ Music API] Ready on http://127.0.0.1:${QQ_PORT}`);
}

start().catch((error) => {
  console.error('[Sidecar] Startup failed:', error);
  shutdown(1);
});

function shutdown(exitCode = 0) {
  const servers = [apiApp?.server, qqServer].filter(Boolean);
  if (servers.length === 0) {
    process.exit(exitCode);
    return;
  }
  let pending = servers.length;
  const done = () => {
    pending -= 1;
    if (pending === 0) process.exit(exitCode);
  };
  for (const activeServer of servers) {
    try { activeServer.close(done); }
    catch (_) { done(); }
  }
  setTimeout(() => process.exit(exitCode), 1500).unref();
}

process.on('SIGINT', () => shutdown(0));
process.on('SIGTERM', () => shutdown(0));

// A QProcess child normally receives SIGTERM from MusicBridge. During an IDE
// stop, crash, or Task Manager termination the Qt destructor cannot run and a
// Node sidecar used to remain alive indefinitely. Polling the parent PID keeps
// this recovery path platform-independent and bounds orphan lifetime to two
// seconds without affecting standalone sidecar development.
if (Number.isInteger(PARENT_PID) && PARENT_PID > 0) {
  const parentWatchdog = setInterval(() => {
    try {
      process.kill(PARENT_PID, 0);
    } catch (_) {
      clearInterval(parentWatchdog);
      shutdown();
    }
  }, 2000);
  parentWatchdog.unref();
}
