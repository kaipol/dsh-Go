import { readFileSync } from 'node:fs';
import { URL } from 'node:url';
import { describe, expect, it } from 'vitest';
import worker from '../src/index';
import { makeEnv, makeCtx, serve, workerFirst } from './fakes';
import { clientKey } from '../src/limits';

const ORIGIN = 'https://go.dshtui.com';
const get = (path: string, headers: Record<string, string> = {}) =>
  new Request(ORIGIN + path, { headers });

describe('clientKey', () => {
  const key = (ip: string) => clientKey(new Request(ORIGIN, { headers: { 'CF-Connecting-IP': ip } }));

  it('keys IPv4 by address and IPv6 by /64', () => {
    expect(key('203.0.113.9')).toBe('203.0.113.9');
    expect(key('2001:db8:1:2:aaaa::1')).toBe('2001:db8:1:2::/64');
    expect(key('2001:0db8:0001:0002:ffff:ffff:ffff:ffff')).toBe('2001:db8:1:2::/64');
    expect(key('2001:db8::1')).toBe('2001:db8:0:0::/64');
    expect(clientKey(new Request(ORIGIN))).toBe('unknown');
  });

  it('counts an embedded IPv4 suffix as two IPv6 groups', () => {
    expect(key('::1:2:3:4:192.0.2.1')).toBe('0:0:1:2::/64');
    expect(key('2001:db8::1:2:3:192.0.2.1')).toBe(key('2001:db8:0:1:2:3:c000:201'));
    expect(key('2001:db8::2:2:3:192.0.2.1')).toBe('2001:db8:0:2::/64');
    expect(key('::ffff:192.0.2.1')).toBe('0:0:0:0::/64');
    expect(key('2001:db8:1:2:3:4:192.0.2.1')).toBe('2001:db8:1:2::/64');
  });
});

it('runs the Worker first only for its route families', () => {
  for (const path of ['/api/market/v1/install', '/api/github/stars', '/market/index.json', '/market',
    '/p/@scope/plugin', '/beta', '/beta/update.json', '/download', '/download/get', '/index.html']) {
    expect(workerFirst(path), path).toBe(true);
  }
  for (const path of ['/', '/app.js', '/assets/dsh-go.svg', '/share/', '/share/index.html', '/robots.txt']) {
    expect(workerFirst(path), path).toBe(false);
  }
});

describe('retired backend routes', () => {
  it('returns 404 for former share, usage, social, workshop, and pet-market paths', async () => {
    const { env } = makeEnv();
    const fish = '0123456789abcdef0123';
    const retired: [string, string][] = [
      ['POST', '/api/v1/c'], ['GET', '/api/v1/c/Ab3dE5gH9k'], ['DELETE', '/api/v1/c/Ab3dE5gH9k'],
      ['POST', '/api/usage/v1'], ['POST', '/api/usage/v4'],
      ['POST', '/api/island/claim'], ['GET', '/api/island/v1/attest-key'], ['GET', '/api/island/stats'],
      ['GET', `/api/fish/v1/${fish}/card`], ['PUT', `/api/fish/v1/${fish}/card`], ['DELETE', `/api/fish/v1/${fish}/card`],
      ['GET', `/api/fish/v1/${fish}/mail`], ['POST', `/api/fish/v1/${fish}/mail`],
      ['POST', `/api/fish/v1/${fish}/mail/ack`], ['GET', '/api/ocean/v1/pulse'], ['POST', '/api/ocean/v1/pulse'],
      ['GET', '/api/workshop/v1/capabilities'], ['POST', '/api/workshop/v1/submissions'],
      ['GET', '/workshop/admin'], ['GET', '/market/workshop.json'], ['GET', '/market/companions.json'],
      ['GET', `/market/workshop/pet/sample/1.0.0/${'a'.repeat(64)}.zip`],
      ['GET', '/market/pets.json'], ['GET', '/market/adapters.json'],
      ['GET', `/market/pets/sample/1.0.0/${'a'.repeat(64)}.zip`],
      ['GET', `/market/adapters/${'a'.repeat(64)}.json`],
      ['GET', `/market/adapters/${'a'.repeat(64)}/${'b'.repeat(64)}.json`],
      ['GET', '/f'], ['GET', '/c/Ab3dE5gH9k'], ['GET', '/share/'], ['GET', '/share/index.html'],
    ];
    for (const [method, path] of retired) {
      const response = await worker.fetch(new Request(ORIGIN + path, { method }), env, makeCtx().ctx);
      expect(response.status, `${method} ${path}`).toBe(404);
    }
  });
});

describe('home page', () => {
  const site = (name: string) => readFileSync(new URL(`../../../site/home/dist/${name}`, import.meta.url), 'utf8');

  it('is served at / with its own policy, indexable', async () => {
    const { env } = makeEnv();
    for (const method of ['GET', 'HEAD']) {
      const res = await serve(new Request(`${ORIGIN}/`, { method }), env);
      expect(res.status).toBe(200);
      expect(res.headers.get('Content-Type')).toContain('text/html');
      expect(res.headers.get('Content-Security-Policy')).toBe(
        "default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; style-src-elem 'self'; " +
          "style-src-attr 'unsafe-inline'; img-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
      );
      expect(res.headers.get('X-Frame-Options')).toBe('DENY');
      expect(res.headers.get('X-Content-Type-Options')).toBe('nosniff');
      expect(res.headers.get('Referrer-Policy')).toBe('no-referrer');
      expect(res.headers.get('Strict-Transport-Security')).toBe('max-age=31536000');
      expect(res.headers.get('Cache-Control')).toBe('no-cache');
      expect(res.headers.has('X-Robots-Tag')).toBe(false);
    }
    const body = await (await serve(get('/?from=qr'), env)).text();
    expect(body).toContain('<title>DSH Go · 万物皆插件，随身而行</title>');
    expect(body).toContain('<link rel="canonical" href="https://go.chimneys.ai/">');
    expect(body).toContain('<script src="app.js" defer></script>');
  });

  it('serves named home assets with cache and MIME headers', async () => {
    const { env } = makeEnv();
    for (const [path, type] of [
      ['/assets/features/01-local-engine.webp', 'image/webp'],
      ['/assets/author/download-qr-chimneys.png', 'image/png'],
      ['/assets/dsh-go.svg', 'image/svg+xml'],
      ['/app.js', 'text/javascript'],
      ['/site-config.js', 'text/javascript'],
      ['/styles.css', 'text/css'],
    ] as const) {
      const res = await serve(get(path), env);
      expect(res.status, path).toBe(200);
      expect(res.headers.get('Content-Type'), path).toContain(type);
      expect(res.headers.get('Cache-Control'), path).toBe('public, max-age=3600');
      expect(res.headers.get('X-Content-Type-Options'), path).toBe('nosniff');
      expect(res.headers.has('X-Robots-Tag'), path).toBe(false);
    }
  });

  it('keeps the page self-contained and every named file available', async () => {
    const page = site('index.html');
    expect(page).not.toMatch(/<script(?![^>]*\ssrc=)[^>]*>/i);
    expect(page).not.toMatch(/\son[a-z]+\s*=/i);
    expect(page).not.toMatch(/<style[\s>]/i);
    const refs = [
      ...[...page.matchAll(/<(?:script|img)\b[^>]*\ssrc="([^"#][^"]*)"/gi)].map(m => m[1]!),
      ...[...page.matchAll(/<link\b[^>]*\srel="(?:stylesheet|icon|apple-touch-icon)"[^>]*\shref="([^"#][^"]*)"/gi)].map(m => m[1]!),
    ];
    expect(refs.filter(u => /^[a-z]+:|^\/\//i.test(u))).toEqual([]);
    expect(page).toContain('href="https://tui.chimneys.ai/"');
    expect(page).toContain('href="https://github.com/ccch1mneyyy/dsh-TUI"');
    const images = [...site('site-config.js').matchAll(/(?:avatar|qrImage):\s*"([^"]+)"/g)].map(m => m[1]!);
    expect(images).toEqual(['assets/dsh-go.svg', 'assets/author/download-qr-chimneys.png']);
    const { env } = makeEnv();
    for (const ref of new Set([...refs, ...images])) expect((await serve(get('/' + ref), env)).status, ref).toBe(200);
  });

  it('only permits the public home page in robots.txt', async () => {
    const { env } = makeEnv();
    const lines = (await (await serve(get('/robots.txt'), env)).text()).trim().split('\n');
    expect(lines.slice(0, 2)).toEqual(['User-agent: *', 'Allow: /$']);
    expect(lines).toContain('Allow: /app.js$');
    expect(lines).toContain('Allow: /assets/features/01-local-engine.webp$');
    expect(lines.at(-1)).toBe('Disallow: /');
    expect(lines.filter(line => /^Allow: \/(?:share|c|beta|download|api|home)\b/.test(line))).toEqual([]);
  });

  it('does not rewrite retired share URLs to the home page', async () => {
    const { env } = makeEnv();
    for (const path of ['/share', '/share/', '/c.html', '/c/Ab3dE5gH9k', '/favicon.svg']) {
      expect((await serve(get(path), env)).status, path).toBe(404);
    }
    expect((await serve(get('/update.json'), env)).status).toBe(404);
    expect((await worker.fetch(new Request(`${ORIGIN}/`, { method: 'POST' }), env, makeCtx().ctx)).status).toBe(405);
  });
});
