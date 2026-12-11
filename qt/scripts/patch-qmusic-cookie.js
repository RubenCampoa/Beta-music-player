// postinstall patch: forward the incoming Cookie header into QQ Music API
// controllers and services that otherwise drop per-request cookies or send a
// static g_tk.
//
// Covered endpoints:
// 1. Generic controller (`option: {}`) -> forward Cookie header.
// 2. `/getSongListDetail` -> forward Cookie header so liked/private playlists
//    return the user's real tracks instead of subcode 4000 privacy errors.
// 3. `/user/getUserLikedSongs` -> resolve and forward request cookie instead of
//    reading the empty global user-info file.
// 4. `getUserCollection` (`/user/getUserCollectedSongLists`) -> compute g_tk
//    from the request cookie and pass loginUin/hostUin/platform.
//
// Runs automatically after every `npm install`; idempotent.
const fs = require('fs');
const path = require('path');

const distDir = path.join(
  __dirname,
  '..',
  'node_modules',
  '@sansenjian',
  'qq-music-api',
  'dist'
);

let serverFile = path.join(distDir, 'server-CdzMPnXx.cjs');
if (!fs.existsSync(serverFile) && fs.existsSync(distDir)) {
  const match = fs.readdirSync(distDir).find((f) => f.startsWith('server-') && f.endsWith('.cjs'));
  if (match) serverFile = path.join(distDir, match);
}

const servicesFile = path.join(distDir, 'services.cjs');

try {
  let serverSource = fs.readFileSync(serverFile, 'utf-8');
  const origServer = serverSource;

  // 1. Generic controller option: {}
  const marker = 'option: {}';
  const context = 'params,\n\t\t\t\t' + marker + '\n\t\t\t});';
  const oldReplacement =
    'params,\n\t\t\t\toption: params.cookie ? { headers: { Cookie: params.cookie } } : {}\n\t\t\t});';
  const replacement =
    'params,\n\t\t\t\toption: (ctx.get("Cookie") || params.cookie) ? { headers: { Cookie: ctx.get("Cookie") || params.cookie } } : {}\n\t\t\t});';

  if (!serverSource.includes('ctx.get("Cookie") || params.cookie')) {
    if (serverSource.includes(oldReplacement)) {
      serverSource = serverSource.replace(oldReplacement, replacement);
    } else if (serverSource.includes(context)) {
      serverSource = serverSource.replace(context, replacement);
    } else {
      throw new Error('generic controller marker context not found — library layout changed');
    }
  }

  // 2. getSongListDetailController: forward Cookie header so user's liked/private playlists load
  const detailTarget =
    'setApiResponse(ctx, await require_services.songListDetail_default({\n\t\tmethod: "get",\n\t\tparams: { disstid },\n\t\toption: {}\n\t}));';
  const detailReplacement =
    'const { cookie: detailCookie } = require_cookieResolver.resolveRequestCookie(ctx);\n\tsetApiResponse(ctx, await require_services.songListDetail_default({\n\t\tmethod: "get",\n\t\tparams: { disstid },\n\t\toption: detailCookie ? { headers: { Cookie: detailCookie } } : {}\n\t}));';

  if (!serverSource.includes('cookie: detailCookie')) {
    if (serverSource.includes(detailTarget)) {
      serverSource = serverSource.replace(detailTarget, detailReplacement);
    } else {
      throw new Error('getSongListDetailController marker not found — library layout changed');
    }
  }

  // 3. getUserLikedSongs_default: resolve and pass request cookie
  const likedCtrlTarget =
    'setApiResponse(ctx, await require_services.getUserLikedSongs$1({\n\t\tuin,\n\t\toffset: Number(offset),\n\t\tlimit: Number(limit)\n\t}));';
  const likedCtrlReplacement =
    'const { cookie: likedCookie } = require_cookieResolver.resolveRequestCookie(ctx);\n\tsetApiResponse(ctx, await require_services.getUserLikedSongs$1({\n\t\tuin,\n\t\toffset: Number(offset),\n\t\tlimit: Number(limit),\n\t\tcookie: likedCookie\n\t}));';

  if (!serverSource.includes('cookie: likedCookie')) {
    if (serverSource.includes(likedCtrlTarget)) {
      serverSource = serverSource.replace(likedCtrlTarget, likedCtrlReplacement);
    } else {
      throw new Error('getUserLikedSongs_default marker not found — library layout changed');
    }
  }

  if (serverSource !== origServer) {
    fs.writeFileSync(serverFile, serverSource);
    console.log('[patch-qmusic-cookie] server patched');
  } else {
    console.log('[patch-qmusic-cookie] server already patched');
  }

  // 4. Patch services.cjs: getUserLikedSongs cookie + g_tk, and getUserCollection g_tk + loginUin
  let servicesSource = fs.readFileSync(servicesFile, 'utf-8');
  const origServices = servicesSource;

  const likedSvcTarget =
    'var getUserLikedSongs = async (params) => {\n\tconst { uin, offset = 0, limit = 30 } = params;';
  const likedSvcReplacement =
    'var getUserLikedSongs = async (params) => {\n\tconst { uin, offset = 0, limit = 30, cookie } = params;';

  if (!servicesSource.includes(likedSvcReplacement)) {
    if (servicesSource.includes(likedSvcTarget)) {
      servicesSource = servicesSource.replace(likedSvcTarget, likedSvcReplacement);
    } else {
      throw new Error('getUserLikedSongs signature marker not found — library layout changed');
    }
  }

  const likedCookieHeaderTarget = 'Cookie: userInfo.cookie || ""';
  const likedCookieHeaderReplacement = 'Cookie: cookie || userInfo.cookie || ""';
  if (!servicesSource.includes(likedCookieHeaderReplacement)) {
    if (servicesSource.includes(likedCookieHeaderTarget)) {
      servicesSource = servicesSource.replace(likedCookieHeaderTarget, likedCookieHeaderReplacement);
    } else {
      throw new Error('getUserLikedSongs Cookie header marker not found — library layout changed');
    }
  }

  const collectionTarget =
    'var getUserCollection = async ({ uin, type, page = 1, limit = 20, cookie }) => {\n' +
    '\treturn handleApi(request({\n' +
    '\t\turl: "/fav/fcgi-bin/fcg_get_profile_order_asset.fcg",\n' +
    '\t\tmethod: "GET",\n' +
    '\t\tcookie,\n' +
    '\t\toptions: {\n' +
    '\t\t\tparams: {\n' +
    '\t\t\t\tct: 20,\n' +
    '\t\t\t\tcid: 205360956,\n' +
    '\t\t\t\tuserid: uin,\n' +
    '\t\t\t\treqtype: type === "songlist" ? 3 : 2,\n' +
    '\t\t\t\tsin: (page - 1) * limit,\n' +
    '\t\t\t\tein: type === "songlist" ? page * limit : page * limit - 1,\n' +
    '\t\t\t\tformat: "json",\n' +
    '\t\t\t\tg_tk: 5381\n' +
    '\t\t\t},\n' +
    '\t\t\theaders: { Referer: `https://y.qq.com/portal/profile.html?uin=${uin}` }\n' +
    '\t\t}\n' +
    '\t}));\n' +
    '};';

  const collectionReplacement =
    'var getUserCollection = async ({ uin, type, page = 1, limit = 20, cookie }) => {\n' +
    '\tconst gtkKey = require_cookieResolver.extractCookieValue(cookie, "qqmusic_key") || require_cookieResolver.extractCookieValue(cookie, "qm_keyst") || require_cookieResolver.extractCookieValue(cookie, "p_skey") || require_cookieResolver.extractCookieValue(cookie, "skey") || "";\n' +
    '\tconst gtk = gtkKey ? getGtk(gtkKey) : 5381;\n' +
    '\treturn handleApi(request({\n' +
    '\t\turl: "https://c6.y.qq.com/fav/fcgi-bin/fcg_get_profile_order_asset.fcg",\n' +
    '\t\tmethod: "GET",\n' +
    '\t\tisUUrl: "u",\n' +
    '\t\tcookie,\n' +
    '\t\toptions: {\n' +
    '\t\t\tparams: {\n' +
    '\t\t\t\tct: 20,\n' +
    '\t\t\t\tcid: 205360956,\n' +
    '\t\t\t\tuserid: uin,\n' +
    '\t\t\t\tloginUin: uin,\n' +
    '\t\t\t\thostUin: 0,\n' +
    '\t\t\t\tplatform: "yqq.json",\n' +
    '\t\t\t\tneedNewCode: 0,\n' +
    '\t\t\t\treqtype: type === "songlist" ? 3 : 2,\n' +
    '\t\t\t\tsin: (page - 1) * limit,\n' +
    '\t\t\t\tein: type === "songlist" ? page * limit : page * limit - 1,\n' +
    '\t\t\t\tformat: "json",\n' +
    '\t\t\t\tg_tk: gtk,\n' +
    '\t\t\t\tg_tk_new_20200303: gtk\n' +
    '\t\t\t},\n' +
    '\t\t\theaders: { Referer: `https://y.qq.com/portal/profile.html?uin=${uin}` }\n' +
    '\t\t}\n' +
    '\t}));\n' +
    '};';

  const prevCollectionTarget = collectionReplacement.replace(
    'url: "https://c6.y.qq.com/fav/fcgi-bin/fcg_get_profile_order_asset.fcg",\n\t\tmethod: "GET",\n\t\tisUUrl: "u",',
    'url: "/fav/fcgi-bin/fcg_get_profile_order_asset.fcg",\n\t\tmethod: "GET",'
  );

  if (!servicesSource.includes('https://c6.y.qq.com/fav/fcgi-bin/fcg_get_profile_order_asset.fcg')) {
    if (servicesSource.includes(prevCollectionTarget)) {
      servicesSource = servicesSource.replace(prevCollectionTarget, collectionReplacement);
    } else if (servicesSource.includes(collectionTarget)) {
      servicesSource = servicesSource.replace(collectionTarget, collectionReplacement);
    } else {
      throw new Error('getUserCollection marker not found — library layout changed');
    }
  }

  if (servicesSource !== origServices) {
    fs.writeFileSync(servicesFile, servicesSource);
    console.log('[patch-qmusic-cookie] services patched');
  } else {
    console.log('[patch-qmusic-cookie] services already patched');
  }

  console.log('[patch-qmusic-cookie] applied');
} catch (error) {
  console.error('[patch-qmusic-cookie] failed:', error.message);
  process.exitCode = 1;
}
