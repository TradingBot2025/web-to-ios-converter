// WebToiOS build API (plain JS, no build step needed)
// POST {name,url,bundle,color,orientation,logo_url,logo_data_url} -> dispatches the GitHub Actions "Build Unsigned IPA"
// workflow with those inputs, which builds a real unsigned .ipa and publishes a
// GitHub Release. GET ?status=1&tag=<tag>&since=<iso> -> polls until the release
// asset (.ipa) exists, then returns its direct download URL for the front page.
// Logo: logo_data_url = uploaded logo (data:image/...;base64,... from the web form)
// or logo_url = https://.../logo.png link. The builder (generate-icon.py) turns
// either into the real iPhone AppIcon (1024) + launch-screen logo. If neither is
// given it auto-detects the website's apple-touch-icon / favicon, then falls back
// to the app initial + theme colour -- so an icon is ALWAYS generated.
// Requires server-side env var GITHUB_TOKEN (fine-grained PAT, Actions read/write
// on this repo only). The token is never sent to the browser.
module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST,GET,OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  if (req.method === 'OPTIONS') return res.status(200).end();

  const REPO = process.env.GITHUB_REPO || 'TradingBot2025/web-to-ios-converter';
  const TOKEN = process.env.GITHUB_TOKEN || process.env.GH_TOKEN || '';

  async function gh(path, options) {
    const r = await fetch('https://api.github.com' + path, Object.assign({}, options || {}, {
      headers: Object.assign({
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'WebToiOS-Vercel-API'
      }, TOKEN ? { 'Authorization': 'Bearer ' + TOKEN } : {}, (options && options.headers) || {})
    }));
    let data = null;
    try { data = await r.json(); } catch (e) { data = null; }
    return { status: r.status, ok: r.ok, data: data };
  }

  function slugify(s) {
    const s2 = String(s || '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '');
    return s2 || 'my-app';
  }

  // ---- GET: service info, or poll a build by release tag ----
  if (req.method === 'GET') {
    const q = req.query || {};
    const tag = String(q.tag || '');
    if (!q.status && !tag) {
      return res.status(200).json({
        ok: true, service: 'WebToiOS API',
        configured: !!TOKEN,
        usage: 'POST {name,url,bundle,color,orientation,logo_url,logo_data_url} starts a build; GET ?status=1&tag=<tag> polls it'
      });
    }
    if (!/^[A-Za-z0-9._-]+$/.test(tag)) return res.status(400).json({ success: false, status: 'error', error: 'Missing or invalid tag' });

    // Done when the release for this tag exists with an .ipa asset.
    const rel = await gh('/repos/' + REPO + '/releases/tags/' + encodeURIComponent(tag));
    if (rel.ok && rel.data && Array.isArray(rel.data.assets) && rel.data.assets.length) {
      const a = rel.data.assets[0];
      return res.status(200).json({
        success: true, status: 'done', tag: tag,
        download_url: a.browser_download_url,
        ipa_name: a.name, size: a.size, digest: a.digest || null,
        release_url: rel.data.html_url
      });
    }

    // Otherwise look at recent workflow runs to report building / failed.
    const since = q.since ? Date.parse(String(q.since)) : 0;
    const runs = await gh('/repos/' + REPO + '/actions/workflows/build-ipa.yml/runs?per_page=10');
    if (runs.ok && runs.data && Array.isArray(runs.data.workflow_runs)) {
      const run = runs.data.workflow_runs.find(function (r) {
        return !since || Date.parse(r.created_at) >= since - 120000;
      });
      if (run && run.status === 'completed') {
        if (run.conclusion === 'success') {
          return res.status(200).json({ success: true, status: 'publishing', tag: tag, run_url: run.html_url, message: 'Build succeeded - publishing the download...' });
        }
        return res.status(200).json({ success: false, status: 'failed', tag: tag, run_url: run.html_url, error: 'Build failed (run: ' + run.html_url + ')' });
      }
      if (run) {
        return res.status(200).json({ success: true, status: 'building', tag: tag, run_url: run.html_url, run_status: run.status });
      }
    }
    return res.status(200).json({ success: true, status: 'building', tag: tag });
  }

  if (req.method !== 'POST') return res.status(405).json({ message: 'Method not allowed' });

  let body = req.body || {};
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }

  const name = String(body.name || body.app_name || 'My App').replace(/["\r\n\t<>\\]/g, '').slice(0, 60).trim() || 'My App';
  let url = String(body.url || body.app_url || '');
  if (url && !/^https?:\/\//.test(url)) url = 'https://' + url;
  url = url.replace(/\s/g, '');
  let bundle = String(body.bundle || body.bundleId || body.bundle_id || '').replace(/[^a-zA-Z0-9.-]/g, '');
  if (!/^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$/.test(bundle) || bundle.length > 100) {
    bundle = 'com.' + slugify(name).replace(/-/g, '.').slice(0, 60) + '.app';
  }
  const colorRaw = String(body.color || body.theme_color || '#0b7a6e');
  const color = /^#[0-9a-fA-F]{6}$/.test(colorRaw) ? colorRaw : '#0b7a6e';

  const orientationRaw = String(body.orientation || 'Automatic');
  const orientation = (orientationRaw === 'Portrait' || orientationRaw === 'Landscape' || orientationRaw === 'Automatic') ? orientationRaw : 'Automatic';

  // ---- Logo: uploaded file (data URL) wins over a logo link ----
  let logoDataUrl = String(body.logo_data_url || body.logoDataUrl || body.logo || '').trim();
  let logoUrl = String(body.logo_url || body.logoUrl || '').trim();
  if (logoUrl.indexOf('data:') === 0 && !logoDataUrl) { logoDataUrl = logoUrl; logoUrl = ''; }
  if (logoDataUrl) {
    if (logoDataUrl.length > 2800000) {
      return res.status(413).json({ success: false, error: 'Logo too large - please use a PNG/JPG under 2 MB (the form shrinks it automatically).' });
    }
    if (!/^data:image\/(png|jpe?g|webp|gif);base64,[A-Za-z0-9+/=\s]+$/.test(logoDataUrl)) {
      return res.status(400).json({ success: false, error: 'Uploaded logo is not a valid image - please choose a PNG, JPG, WebP or GIF file.' });
    }
  }
  if (logoUrl) {
    if (!/^https:\/\/[^\s]+$/.test(logoUrl) || logoUrl.length > 2000) {
      return res.status(400).json({ success: false, error: 'Logo link must be a valid https:// image link like https://yoursite.com/logo.png' });
    }
  }
  const hasLogo = !!(logoDataUrl || logoUrl);
  const logoSource = logoDataUrl ? 'uploaded logo' : (logoUrl ? 'logo link' : 'auto-detected from your website');

  if (!/^https?:\/\/[^\s]+\.[^\s]+/.test(url)) {
    return res.status(400).json({ success: false, error: 'Enter a valid url like https://yoursite.com' });
  }

  const plan = {
    app: { name: name, url: url, bundleId: bundle, themeColor: color, orientation: orientation, logo: logoSource },
    manifest: { name: name, short_name: name.slice(0, 12), start_url: url, display: 'standalone', icons: logoDataUrl ? [{ src: logoDataUrl, sizes: '512x512', type: 'image/png' }] : [{ src: 'icon-512.png', sizes: '512x512', type: 'image/png' }] },
    capacitor: { appId: bundle, appName: name, webDir: 'www', server: { url: url, cleartext: false } }
  };

  if (!TOKEN) {
    return res.status(503).json({
      success: false, status: 'not-configured', plan: plan,
      error: 'Automatic .ipa building is not configured on the server yet (missing GITHUB_TOKEN). Your instant PWA/Capacitor files were still generated in the browser.',
      install: 'iPhone Safari > Share > Add to Home Screen (instant, no signing).'
    });
  }

  const slug = slugify(name);
  const pretty = slug.split('-').map(function (w) { return w.charAt(0).toUpperCase() + w.slice(1); }).join('-');
  const ipa_name = pretty + '-Unsigned.ipa';
  const tag = 'auto-' + slug + '-' + Date.now().toString(36);

  const disp = await gh('/repos/' + REPO + '/actions/workflows/build-ipa.yml/dispatches', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      ref: 'main',
      inputs: {
        app_name: name,
        app_url: url,
        bundle_id: bundle,
        theme_color: color,
        orientation: orientation,
        logo_url: logoUrl,
        logo_data_url: logoDataUrl,
        ipa_name: ipa_name,
        release_tag: tag,
        create_release: 'true'
      }
    })
  });

  if (!disp.ok) {
    return res.status(502).json({
      success: false, status: 'dispatch-failed', plan: plan, tag: tag,
      error: 'Could not start the build (GitHub ' + disp.status + (disp.data && disp.data.message ? ': ' + disp.data.message : '') + '). Your instant files were still generated in the browser.'
    });
  }

  return res.status(200).json({
    success: true, status: 'building', tag: tag, release_tag: tag,
    ipa_name: ipa_name, app: plan.app, plan: plan,
    message: 'Build started for ' + name + ' - building your full-screen .ipa now (usually 1-2 minutes)' + (hasLogo ? ' with your logo as the app icon' : ' (app icon auto-detected from your website - add a logo in the form for a custom one)') + '. This page will show the download automatically.',
    install: 'When the download appears: sign the .ipa with YOUR Apple ID (AltStore/SideStore/Sideloadly/Xcode, free = 7-day) and install it.'
  });
};
