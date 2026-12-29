// Generate one self-contained operator page. Only a browser publishable key is
// accepted. Never embed a service key, access token or private signing material.
import assert from 'node:assert/strict';
import {mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {Script} from 'node:vm';
import {createHash} from 'node:crypto';

const read = name => readFileSync(name, 'utf8');
const config = JSON.parse(read('config/production.json'));
const staging = process.argv.find(arg => arg.startsWith('--staging='))?.slice(10);
const endpoint = new URL(staging ?? config.MBOS_SERVER_URL);
if (staging) {
  assert(process.argv.includes('--desktop') && !process.argv.includes('--reuse-public-config'));
  assert.notEqual(endpoint.origin, new URL(config.MBOS_SERVER_URL).origin, 'Staging must use a separate project');
}
assert.equal(endpoint.protocol, 'https:');
assert.match(endpoint.hostname, /^[a-z0-9]+\.supabase\.co$/);
assert.equal(endpoint.href, endpoint.origin + '/functions/v1/gateway');
const desktop = process.argv.includes('--desktop');
let publishableKey = process.env.MBOS_PUBLISHABLE_KEY;
if (desktop && !publishableKey && process.argv.includes('--reuse-public-config')) {
  // Import only the public value, never execute or repackage the old page.
  const match = read('build/MiniBusiness-Admin.html')
    .match(/window\.MBOS_DEPLOYMENT=(\{[^\n]+?\});<\/script>/);
  assert(match, 'Missing previous admin public configuration');
  const previous = JSON.parse(match[1]);
  assert.equal(previous.url, endpoint.origin, 'Unexpected deployment');
  publishableKey = previous.publishableKey;
}
assert.match(publishableKey, /^sb_publishable_[a-zA-Z0-9_-]{15,}$/);
const settings = JSON.stringify({url:endpoint.origin, publishableKey, ...(staging ? {staging:true} : {})});
const qr = read('supabase/admin/qrcode.js');
assert(!/<\/script/i.test(qr));
let page = read('supabase/admin/index.html').replace(
  '<script src="./qrcode.js"></script>',
  () => `<script>window.MBOS_DEPLOYMENT=${settings};</script><script>${qr}</script>`,
);
assert(page.includes('window.MBOS_DEPLOYMENT='));
if (desktop) {
  const css = read('supabase/admin/desktop.css');
  const js = read('supabase/admin/desktop.js');
  assert(!/<\/script/i.test(js) && !/<\/style/i.test(css));
  page = page.replace('</head>', () => '<style>' + css + '</style></head>')
    .replace('</body>', () => '<script>' + js + '</script></body>')
    .replace(/\r\n?/g, '\n');
  const hashes = Array.from(page.matchAll(/<script>([\s\S]*?)<\/script>/gi),
    ([, body]) => "'sha256-" + createHash('sha256').update(body).digest('base64') + "'");
  const policy = "default-src 'none'; base-uri 'none'; form-action 'none'; " +
    "img-src data:; style-src 'unsafe-inline'; script-src " + hashes.join(' ') +
    "; connect-src " + endpoint.origin + "/auth/v1/ " + endpoint.href + "/admin/";
  page = page.replace('<head>', '<head><meta http-equiv="Content-Security-Policy" content="' + policy + '">');
}
assert(!/sb_secret_|service_role_key|BEGIN PRIVATE KEY/i.test(page));
for (const match of page.matchAll(/<script>([\s\S]*?)<\/script>/gi)) {
  new Script(match[1]);
}
mkdirSync('build',{recursive:true});
writeFileSync(desktop ? 'build/admin-desktop.html' : 'build/MiniBusiness-Admin.html',page);
