// Cloudflare Pages Worker: proxy gacha API and official news with CORS headers
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type',
};

async function proxy(request, target) {
  const newRequest = new Request(target, {
    headers: {
      ...Object.fromEntries(request.headers.entries()),
      'Host': new URL(target).host,
    },
  });
  const response = await fetch(newRequest);
  const headers = new Headers(response.headers);
  for (const [k, v] of Object.entries(CORS)) headers.set(k, v);
  return new Response(response.body, {
    status: response.status,
    statusText: response.statusText,
    headers,
  });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    // Handle OPTIONS preflight
    if (request.method === 'OPTIONS') {
      return new Response(null, { headers: CORS });
    }

    // Proxy /api/* to the gacha API
    if (url.pathname.startsWith('/api/')) {
      const apiPath = url.pathname.replace('/api', '');
      return proxy(request, 'https://pd-release-cn-gacha.happyelement.com.cn' + apiPath + url.search);
    }

    // Proxy /news/* to the official news API (leyuansu is the primary source:
    // it carries the full archive; the elementagames mirror lags behind).
    if (url.pathname.startsWith('/news/')) {
      const newsPath = url.pathname.slice('/news/'.length);
      return proxy(request, 'https://silverpalace.leyuansu.com/server/index.php/home/' + newsPath + url.search);
    }

    // Serve static assets via the Pages ASSETS binding.
    // Global fetch(request) would re-enter this Worker in a loop (Error 1019).
    return env.ASSETS.fetch(request);
  },
};