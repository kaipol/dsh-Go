#!/usr/bin/env node
// Build the static home page served by Cloudflare assets. The Worker owns only
// APIs, plugin market, beta and downloads; public conversation links are retired.
import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { basename, dirname, join, relative, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const worker = resolve(here, '..');
const repo = resolve(worker, '../..');
const home = join(repo, 'site/home/dist');
const out = join(worker, 'public');

function fail(message) {
  console.error(`build-site: ${message}`);
  process.exit(1);
}
if (!existsSync(join(home, 'index.html'))) fail(`${home}/index.html is missing`);

function metaCsp(file) {
  const html = readFileSync(file, 'utf8');
  const tag = /<meta\s+http-equiv=["']Content-Security-Policy["']\s+content=(["'])(.*?)\1\s*\/?>/is.exec(html);
  if (!tag) fail(`${file} has no CSP <meta>`);
  const policy = tag[2].replace(/\s+/g, ' ').trim();
  if (!/default-src 'none'/.test(policy)) fail(`${file}: CSP must start from default-src 'none'`);
  if (/script-src[^;]*'unsafe-(inline|eval)'/.test(policy)) fail(`${file}: CSP allows unsafe scripts`);
  return policy.replace(/;?\s*$/, '') + "; frame-ancestors 'none'";
}

const COMMON = {
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'no-referrer',
  'X-Robots-Tag': 'noindex',
  'Strict-Transport-Security': 'max-age=31536000',
};
const FILE = { ...COMMON, 'Cache-Control': 'public, max-age=3600' };
const page = (csp) => ({
  ...COMMON,
  'X-Frame-Options': 'DENY',
  'Cross-Origin-Opener-Policy': 'same-origin',
  'Permissions-Policy': 'camera=(), microphone=(), geolocation=(), payment=(), usb=()',
  'Cache-Control': 'no-cache',
  'Content-Security-Policy': csp,
});
const indexable = ({ 'X-Robots-Tag': _, ...headers }) => headers;
const homeFiles = readdirSync(home, { recursive: true, withFileTypes: true })
  .filter(entry => entry.isFile() && !entry.name.startsWith('.') && entry.name !== 'index.html')
  .map(entry => '/' + relative(home, join(entry.parentPath, entry.name)).split(sep).join('/'))
  .sort();
const served = {
  '/': indexable(page(metaCsp(join(home, 'index.html')))),
  ...Object.fromEntries(homeFiles.map(path => [path, indexable(path.endsWith('.html') ? page(metaCsp(join(home, path))) : FILE)])),
  '/robots.txt': FILE,
};
if (Object.keys(served).length > 100) fail(`${Object.keys(served).length} files: public/_headers takes 100 rules`);
rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });
writeFileSync(join(out, 'robots.txt'),
  ['User-agent: *', 'Allow: /$', ...homeFiles.map(path => `Allow: ${path}$`), 'Disallow: /', ''].join('\n'));
for (const path of homeFiles) if (existsSync(join(out, path))) fail(`site/home/dist${path} would hide public${path}`);
cpSync(home, out, { recursive: true, filter: from => !basename(from).startsWith('.') });
writeFileSync(join(out, '_headers'), Object.entries(served)
  .map(([path, headers]) => [path, ...Object.entries(headers).map(([key, value]) => `  ${key}: ${value}`)].join('\n'))
  .join('\n') + '\n');
writeFileSync(join(out, '_redirects'), '/ /index.html 200\n');
console.log(`build-site: ${Object.keys(served).length} home paths from ${home} → public/`);
