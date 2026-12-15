// WebToiOS build-plan API (plain JS, no build step needed)
module.exports = function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST,GET,OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method === 'GET') return res.status(200).json({ ok: true, service: 'WebToiOS API', usage: 'POST {name,url,bundle}' });
  if (req.method !== 'POST') return res.status(405).json({ message: 'Method not allowed' });
  let body = req.body || {};
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
  const name = String(body.name || 'My App').slice(0, 60);
  let url = String(body.url || '');
  if (url && !/^https?:\/\//.test(url)) url = 'https://' + url;
  const bundle = String(body.bundle || 'com.myapp.app').replace(/[^a-zA-Z0-9.-]/g, '');
  if (!/^https?:\/\/[^\s]+\.[^\s]+/.test(url)) return res.status(400).json({ success: false, error: 'Enter a valid url like https://yoursite.com' });
  return res.status(200).json({
    success: true,
    status: 'build-plan-ready',
    message: 'Package generated for ' + name,
    app: { name: name, url: url, bundleId: bundle },
    manifest: { name: name, short_name: name.slice(0, 12), start_url: url, display: 'standalone' },
    capacitor: { appId: bundle, appName: name, webDir: 'www', server: { url: url, cleartext: false } },
    install: 'iPhone Safari > Share > Add to Home Screen (instant, no signing). For a signed .ipa: build with Capacitor + Xcode/AltStore using your own Apple ID.',
    signing: process.env.APPLE_TEAM_ID ? 'APPLE_TEAM_ID is configured on server' : 'No Apple certificate on server (by design) - sign locally with your Apple ID in Xcode/AltStore, or add APPLE_TEAM_ID + cert in Vercel env vars.'
  });
};
