// WebToiOS on-device install profile (.mobileconfig)
// GET /api/profile?name=My%20App&url=https://example.com&bundle=com.example.app
// Installs a FullScreen Home-Screen web clip: tap Allow, profile in
// Settings > General > VPN & Device Management > Install.
// Home-Screen icon opens standalone (no Safari chrome).

function esc(s){
  return String(s||'').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;').replace(/'/g,'&apos;');
}
function one(v, d){
  const x = Array.isArray(v) ? v[0] : v;
  const s = String(x || '').trim();
  return s || d;
}
function uuid(){
  const h = () => Math.floor(Math.random()*65535).toString(16).padStart(4,'0');
  return (h()+h()+'-'+h()+'-4'+h().slice(1)+'-a'+h().slice(1)+'-'+h()+h()+h()).toUpperCase();
}
function fname(s){
  return String(s||'app').replace(/[^a-zA-Z0-9 _-]/g,'').trim().slice(0,40) || 'app';
}

export default function handler(req, res){
  const q = req.query || {};
  const name = one(q.name, 'Web App').slice(0,60);
  let url = one(q.url, 'https://example.com');
  if (!/^https?:\/\//i.test(url)) url = 'https://' + url;
  const bundle = one(q.bundle, 'com.webtoios.app').replace(/[^a-zA-Z0-9.\-]/g,'').slice(0,80) || 'com.webtoios.app';
  const u1 = uuid(), u2 = uuid();

  const xml = `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadContent</key>
  <array>
    <dict>
      <key>FullScreen</key>
      <true/>
      <key>Label</key>
      <string>${esc(name)}</string>
      <key>URL</key>
      <string>${esc(url)}</string>
      <key>isRemovable</key>
      <true/>
      <key>PayloadDescription</key>
      <string>WebToiOS full-screen Home Screen app: ${esc(name)}</string>
      <key>PayloadDisplayName</key>
      <string>${esc(name)}</string>
      <key>PayloadIdentifier</key>
      <string>${esc(bundle)}.webclip</string>
      <key>PayloadType</key>
      <string>com.apple.webClip.managed</string>
      <key>PayloadUUID</key>
      <string>${u1}</string>
      <key>PayloadVersion</key>
      <integer>1</integer>
    </dict>
  </array>
  <key>PayloadDescription</key>
  <string>Installs ${esc(name)} as a full-screen app on your Home Screen.</string>
  <key>PayloadDisplayName</key>
  <string>${esc(name)} (WebToiOS)</string>
  <key>PayloadIdentifier</key>
  <string>${esc(bundle)}.profile</string>
  <key>PayloadOrganization</key>
  <string>WebToiOS</string>
  <key>PayloadRemovalDisallowed</key>
  <false/>
  <key>PayloadType</key>
  <string>Configuration</string>
  <key>PayloadUUID</key>
  <string>${u2}</string>
  <key>PayloadVersion</key>
  <integer>1</integer>
</dict>
</plist>
`;
  res.setHeader('Content-Type', 'application/x-apple-aspen-config');
  res.setHeader('Content-Disposition', 'attachment; filename="' + fname(name) + '.mobileconfig"');
  res.setHeader('Cache-Control', 'no-store');
  res.status(200).send(xml);
}
