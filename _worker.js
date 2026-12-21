// Cloudflare Pages Worker: proxy gacha API with CORS headers
export default {
  async fetch(request) {
    // Proxy /api/* to the gacha API
    const url = new URL(request.url);
    if (url.pathname.startsWith('/api/')) {
      const apiPath = url.pathname.replace('/api', '');
      const search = url.search;
      const target = 'https://pd-release-cn-gacha.happyelement.com.cn' + apiPath + search;

      const newRequest = new Request(target, {
        headers: {
          ...Object.fromEntries(request.headers.entries()),
          'Host': 'pd-release-cn-gacha.happyelement.com.cn',
        },
      });

      const response = await fetch(newRequest);
      const headers = new Headers(response.headers);
      headers.set('Access-Control-Allow-Origin', '*');
      headers.set('Access-Control-Allow-Methods', 'GET, OPTIONS');
      headers.set('Access-Control-Allow-Headers', 'Authorization, Content-Type');

      return new Response(response.body, {
        status: response.status,
        statusText: response.statusText,
        headers,
      });
    }

    // Handle OPTIONS preflight
    if (request.method === 'OPTIONS') {
      return new Response(null, {
        headers: {
          'Access-Control-Allow-Origin': '*',
          'Access-Control-Allow-Methods': 'GET, OPTIONS',
          'Access-Control-Allow-Headers': 'Authorization, Content-Type',
        },
      });
    }

    // Pass through static assets
    return fetch(request);
  },
};
