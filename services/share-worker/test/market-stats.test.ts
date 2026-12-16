// Plugin MarketStats SQLite DO, Ed25519 request verification, anti-abuse guards,
// trending snapshots, and /p/<pkg> stats display.
import { generateKeyPairSync, sign } from 'node:crypto';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import worker, { MarketStats } from '../src/index';
import {
  MARKET_REACTION_TAGS,
  MARKET_STATS_OBJECT_NAME,
  MAX_DAILY_INSTALLS_PER_IP_ITEM,
  MAX_DAILY_LIKES_PER_IP_ITEM,
  STATS_R2_KEY,
  publishMarketStats,
} from '../src/market-stats';
import { resetStatsMemo } from '../src/stats';
import { makeCtx, makeEnv } from './fakes';
import { SqliteDoStorage } from './sqlite-do-storage';

const ORIGIN = 'https://go.chimneys.ai';
const DAY_MS = 86_400_000;
const BASE_TIME = Date.parse('2026-12-10T04:00:00.000Z'); // 2026-12-10 12:00 UTC+8

function b64url(bytes: Uint8Array): string {
  return Buffer.from(bytes).toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function makeIdentity() {
  const { publicKey, privateKey } = generateKeyPairSync('ed25519');
  const spki = publicKey.export({ format: 'der', type: 'spki' });
  const rawPub = new Uint8Array(spki.subarray(spki.length - 32));
  return { pubKey: b64url(rawPub), privateKey };
}

async function signedRequest(
  id: ReturnType<typeof makeIdentity>,
  method: string,
  path: string,
  body?: unknown,
  opts: { timeSec?: number; ip?: string; extraHeaders?: Record<string, string> } = {},
): Promise<Request> {
  const timeSec = opts.timeSec ?? Math.floor(Date.now() / 1000);
  const rawBody = body === undefined ? '' : typeof body === 'string' ? body : JSON.stringify(body);
  const bodyBytes = new TextEncoder().encode(rawBody);
  const digest = await crypto.subtle.digest('SHA-256', bodyBytes);
  const bodyHash = Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, '0')).join('');
  const payload = Buffer.from(`dsh.market.req.v1\n${method}\n${path}\n${timeSec}\n${bodyHash}`, 'utf8');
  const sig = b64url(new Uint8Array(sign(null, payload, id.privateKey)));
  const headers: Record<string, string> = {
    'X-Market-Key': id.pubKey,
    'X-Market-Time': String(timeSec),
    'X-Market-Sig': sig,
    'CF-Connecting-IP': opts.ip ?? '198.51.100.10',
    ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
    ...opts.extraHeaders,
  };
  return new Request(`${ORIGIN}${path}`, { method, headers, ...(body !== undefined ? { body: rawBody } : {}) });
}

function makeStatsNamespace(nowFn: () => number) {
  const storage = Object.assign(new SqliteDoStorage(), { setAlarm: vi.fn(async (_at: number) => {}) });
  let instance = new MarketStats({ storage } as unknown as DurableObjectState);
  instance.now = nowFn;
  const ns = {
    idFromName: (name: string) => name,
    get: (_id: string) => ({
      fetch: (url: string, init?: RequestInit) => instance.fetch(new Request(url, init)),
    }),
  };
  return {
    ns: ns as unknown as DurableObjectNamespace,
    storage,
    get instance() { return instance; },
    restart() {
      instance = new MarketStats({ storage } as unknown as DurableObjectState);
      instance.now = nowFn;
    },
  };
}

function setup(overrides: Record<string, unknown> = {}) {
  const nowFn = () => Date.now();
  const statsDo = makeStatsNamespace(nowFn);
  const f = makeEnv({
    MARKET_STATS: statsDo.ns,
    USAGE_SECRET: 'test-market-secret-32-bytes-minimum-value',
    ...overrides,
  });
  return { ...f, statsDo };
}

beforeEach(() => {
  resetStatsMemo();
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(BASE_TIME);
});
afterEach(() => {
  vi.restoreAllMocks();
  vi.useRealTimers();
});

describe('MarketStats Ed25519 auth and validation', () => {
  it('rejects missing/bad signatures, stale timestamps, invalid targets, and missing secret', async () => {
    const f = setup();
    const alice = makeIdentity();

    const noSig = await worker.fetch(
      new Request(`${ORIGIN}/api/market/v1/install`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ target: 'plugin:@dsh-go/demo' }),
      }),
      f.env,
      makeCtx().ctx,
    );
    expect(noSig.status).toBe(401);
    expect(await noSig.json()).toEqual({ error: 'bad_signature' });

    const stale = await worker.fetch(
      await signedRequest(alice, 'POST', '/api/market/v1/install', { target: 'plugin:@dsh-go/demo' }, {
        timeSec: Math.floor(BASE_TIME / 1000) - 301,
      }),
      f.env,
      makeCtx().ctx,
    );
    expect(stale.status).toBe(401);
    expect(await stale.json()).toEqual({ error: 'stale_request' });

    // Tampered body invalidates signature.
    const validReq = await signedRequest(alice, 'PUT', '/api/market/v1/like', { target: 'plugin:@dsh-go/demo', liked: true });
    const tampered = new Request(validReq.url, {
      method: 'PUT',
      headers: validReq.headers,
      body: JSON.stringify({ target: 'plugin:@dsh-go/other', liked: true }),
    });
    expect((await worker.fetch(tampered, f.env, makeCtx().ctx)).status).toBe(401);

    // Invalid target key format rejected.
    for (const badTarget of ['plugin:../etc', 'workshop:pet/whale', 'unknown:foo']) {
      const res = await worker.fetch(
        await signedRequest(alice, 'POST', '/api/market/v1/install', { target: badTarget }),
        f.env,
        makeCtx().ctx,
      );
      expect(res.status).toBe(400);
    }

    // Missing the plugin-market HMAC secret fails closed with 503.
    const noSecret = setup({ USAGE_SECRET: undefined });
    const res503 = await worker.fetch(
      await signedRequest(alice, 'POST', '/api/market/v1/install', { target: 'plugin:@dsh-go/demo' }),
      noSecret.env,
      makeCtx().ctx,
    );
    expect(res503.status).toBe(503);
    expect(await res503.json()).toEqual({ error: 'stats_unavailable' });
  });
});

describe('MarketStats installs, likes, reactions, me, and IP anti-abuse', () => {
  it('deduplicates installs per device and enforces per-IP daily per-item cap', async () => {
    const f = setup();
    const alice = makeIdentity();

    const first = await worker.fetch(
      await signedRequest(alice, 'POST', '/api/market/v1/install', { target: 'plugin:@dsh-go/demo' }),
      f.env,
      makeCtx().ctx,
    );
    expect(first.status).toBe(200);
    expect(await first.json()).toEqual({ target: 'plugin:@dsh-go/demo', downloads: 1, likes: 0, counted: true });

    // Repeat install from same device is idempotent and does not consume IP quota.
    for (let i = 0; i < 6; i++) {
      const dup = await worker.fetch(
        await signedRequest(alice, 'POST', '/api/market/v1/install', { target: 'plugin:@dsh-go/demo' }),
        f.env,
        makeCtx().ctx,
      );
      expect(dup.status).toBe(200);
      expect(await dup.json()).toEqual({ target: 'plugin:@dsh-go/demo', downloads: 1, likes: 0, counted: false });
    }

    // Up to MAX_DAILY_INSTALLS_PER_IP_ITEM distinct devices from same IP succeed; next one gets 429.
    for (let i = 2; i <= MAX_DAILY_INSTALLS_PER_IP_ITEM; i++) {
      const res = await worker.fetch(
        await signedRequest(makeIdentity(), 'POST', '/api/market/v1/install', { target: 'plugin:@dsh-go/demo' }),
        f.env,
        makeCtx().ctx,
      );
      expect(res.status).toBe(200);
      expect(await res.json()).toMatchObject({ downloads: i, counted: true });
    }
    const blocked = await worker.fetch(
      await signedRequest(makeIdentity(), 'POST', '/api/market/v1/install', { target: 'plugin:@dsh-go/demo' }),
      f.env,
      makeCtx().ctx,
    );
    expect(blocked.status).toBe(429);
    expect(await blocked.json()).toEqual({ error: 'rate_limited' });

    // Different IP still succeeds.
    const otherIp = await worker.fetch(
      await signedRequest(makeIdentity(), 'POST', '/api/market/v1/install', { target: 'plugin:@dsh-go/demo' }, { ip: '203.0.113.5' }),
      f.env,
      makeCtx().ctx,
    );
    expect(otherIp.status).toBe(200);
    expect(await otherIp.json()).toMatchObject({ downloads: MAX_DAILY_INSTALLS_PER_IP_ITEM + 1, counted: true });
  });

  it('supports idempotent likes/unlikes and never blocks unlikes under IP guard', async () => {
    const f = setup();
    const voters = Array.from({ length: MAX_DAILY_LIKES_PER_IP_ITEM + 1 }, () => makeIdentity());

    for (let i = 0; i < MAX_DAILY_LIKES_PER_IP_ITEM; i++) {
      const res = await worker.fetch(
        await signedRequest(voters[i]!, 'PUT', '/api/market/v1/like', { target: 'plugin:@dsh-go/whale', liked: true }),
        f.env,
        makeCtx().ctx,
      );
      expect(res.status).toBe(200);
      expect(await res.json()).toEqual({ target: 'plugin:@dsh-go/whale', liked: true, downloads: 0, likes: i + 1 });
    }

    // Idempotent repeat like by voter[0] succeeds without error or double count.
    const repeat = await worker.fetch(
      await signedRequest(voters[0]!, 'PUT', '/api/market/v1/like', { target: 'plugin:@dsh-go/whale', liked: true }),
      f.env,
      makeCtx().ctx,
    );
    expect(repeat.status).toBe(200);
    expect(await repeat.json()).toMatchObject({ liked: true, likes: MAX_DAILY_LIKES_PER_IP_ITEM });

    // 4th distinct voter from the same IP is rate limited.
    const blocked = await worker.fetch(
      await signedRequest(voters[MAX_DAILY_LIKES_PER_IP_ITEM]!, 'PUT', '/api/market/v1/like', { target: 'plugin:@dsh-go/whale', liked: true }),
      f.env,
      makeCtx().ctx,
    );
    expect(blocked.status).toBe(429);

    // Unliking still works even while IP is at its daily add-like cap.
    const unlike = await worker.fetch(
      await signedRequest(voters[0]!, 'PUT', '/api/market/v1/like', { target: 'plugin:@dsh-go/whale', liked: false }),
      f.env,
      makeCtx().ctx,
    );
    expect(unlike.status).toBe(200);
    expect(await unlike.json()).toEqual({ target: 'plugin:@dsh-go/whale', liked: false, downloads: 0, likes: MAX_DAILY_LIKES_PER_IP_ITEM - 1 });
  });

  it('validates structured reaction tags (0..2 whitelist), replaces idempotently, and returns device state via /me', async () => {
    const f = setup();
    const alice = makeIdentity();
    const bob = makeIdentity();

    expect(MARKET_REACTION_TAGS).toEqual(['stable', 'adapted', 'useful', 'cute', 'polished', 'fun']);

    for (const badTags of [['invalid'], ['stable', 'adapted', 'useful'], ['stable', 'stable'], 'stable']) {
      const res = await worker.fetch(
        await signedRequest(alice, 'PUT', '/api/market/v1/reactions', { target: 'plugin:@dsh-go/media', tags: badTags }),
        f.env,
        makeCtx().ctx,
      );
      expect(res.status).toBe(400);
    }

    const r1 = await worker.fetch(
      await signedRequest(alice, 'PUT', '/api/market/v1/reactions', { target: 'plugin:@dsh-go/media', tags: ['useful', 'adapted'] }),
      f.env,
      makeCtx().ctx,
    );
    expect(r1.status).toBe(200);
    expect(await r1.json()).toEqual({
      target: 'plugin:@dsh-go/media',
      tags: ['adapted', 'useful'],
      reactions: { adapted: 1, useful: 1 },
    });

    // Replace alice's tags: drops useful, keeps adapted, adds stable.
    const r2 = await worker.fetch(
      await signedRequest(alice, 'PUT', '/api/market/v1/reactions', { target: 'plugin:@dsh-go/media', tags: ['adapted', 'stable'] }),
      f.env,
      makeCtx().ctx,
    );
    expect(r2.status).toBe(200);
    expect(await r2.json()).toEqual({
      target: 'plugin:@dsh-go/media',
      tags: ['adapted', 'stable'],
      reactions: { adapted: 1, stable: 1 },
    });

    await worker.fetch(
      await signedRequest(alice, 'PUT', '/api/market/v1/like', { target: 'plugin:@dsh-go/media', liked: true }),
      f.env,
      makeCtx().ctx,
    );
    await worker.fetch(
      await signedRequest(bob, 'PUT', '/api/market/v1/like', { target: 'plugin:@dsh-go/theme', liked: true }, { ip: '203.0.113.9' }),
      f.env,
      makeCtx().ctx,
    );

    const meAlice = await worker.fetch(await signedRequest(alice, 'GET', '/api/market/v1/me'), f.env, makeCtx().ctx);
    expect(meAlice.status).toBe(200);
    expect(await meAlice.json()).toEqual({
      likes: ['plugin:@dsh-go/media'],
      reactions: { 'plugin:@dsh-go/media': ['adapted', 'stable'] },
    });

    // Clearing reactions does not fail and removes zeroed reaction counts.
    const cleared = await worker.fetch(
      await signedRequest(alice, 'PUT', '/api/market/v1/reactions', { target: 'plugin:@dsh-go/media', tags: [] }),
      f.env,
      makeCtx().ctx,
    );
    expect(cleared.status).toBe(200);
    expect(await cleared.json()).toEqual({ target: 'plugin:@dsh-go/media', tags: [], reactions: {} });
  });

  it('computes 14-day exponentially decayed recentScore and cleans expired ip_guard/item_daily on alarm', async () => {
    const f = setup();
    const target = 'plugin:@dsh-go/trend';

    // Day 0: 2 installs, 1 like → raw = 2 + 3 = 5.
    await worker.fetch(await signedRequest(makeIdentity(), 'POST', '/api/market/v1/install', { target }), f.env, makeCtx().ctx);
    await worker.fetch(await signedRequest(makeIdentity(), 'POST', '/api/market/v1/install', { target }), f.env, makeCtx().ctx);
    await worker.fetch(await signedRequest(makeIdentity(), 'PUT', '/api/market/v1/like', { target, liked: true }), f.env, makeCtx().ctx);

    // Advance 5 days: 1 install, 1 like → raw = 1 + 3 = 4.
    vi.setSystemTime(BASE_TIME + 5 * DAY_MS);
    await worker.fetch(await signedRequest(makeIdentity(), 'POST', '/api/market/v1/install', { target }), f.env, makeCtx().ctx);
    await worker.fetch(await signedRequest(makeIdentity(), 'PUT', '/api/market/v1/like', { target, liked: true }), f.env, makeCtx().ctx);

    await publishMarketStats(f.env);
    const snap5 = JSON.parse(new TextDecoder().decode(f.dl.objects.get(STATS_R2_KEY)!.bytes));
    const expected5 = Math.round(5 * Math.exp(-0.15 * 5) + 4 * Math.exp(0));
    expect(snap5.plugins['@dsh-go/trend']).toEqual({ d: 3, l: 2, t: expected5 });

    // Advance to Day 15 (Day 0 is now 15 days old → outside 14-day window; Day 5 is 10 days old).
    vi.setSystemTime(BASE_TIME + 15 * DAY_MS);
    await publishMarketStats(f.env);
    const snap15 = JSON.parse(new TextDecoder().decode(f.dl.objects.get(STATS_R2_KEY)!.bytes));
    expect(snap15.plugins['@dsh-go/trend']).toEqual({ d: 3, l: 2, t: Math.round(4 * Math.exp(-0.15 * 10)) });

    // Advance to Day 35 and run midnight alarm: old ip_guard and >30d item_daily (Day 0) cleared; exact 30d row (Day 5) kept.
    vi.setSystemTime(BASE_TIME + 35 * DAY_MS);
    await f.statsDo.instance.alarm();
    expect(f.statsDo.storage.sql.exec<{ c: number }>('SELECT COUNT(*) AS c FROM ip_guard').one().c).toBe(0);
    expect(f.statsDo.storage.sql.exec<{ c: number }>('SELECT COUNT(*) AS c FROM item_daily').one().c).toBe(1);
    expect(f.statsDo.storage.sql.exec<{ c: number }>('SELECT COUNT(*) AS c FROM item_counters').one().c).toBe(1);

    // Advance to Day 36 (Day 5 is now 31 days old) and run alarm: all expired item_daily cleared, cumulative counters intact.
    vi.setSystemTime(BASE_TIME + 36 * DAY_MS);
    await f.statsDo.instance.alarm();
    expect(f.statsDo.storage.sql.exec<{ c: number }>('SELECT COUNT(*) AS c FROM item_daily').one().c).toBe(0);
    expect(f.statsDo.storage.sql.exec<{ c: number }>('SELECT COUNT(*) AS c FROM item_counters').one().c).toBe(1);
  });
});

describe('legacy marketplace records', () => {
  it('serves only plugin data from a mixed snapshot before the next publication', async () => {
    const { env, dl } = makeEnv();
    const snapshot = {
      schema: 1, generatedAt: new Date(BASE_TIME).toISOString(),
      plugins: { '@dsh-go/demo': { d: 12, l: 3, t: 5, r: { useful: 1 } } },
    };
    await dl.put(STATS_R2_KEY, JSON.stringify({ ...snapshot, workshop: { 'pet/old': { d: 8, l: 1, t: 2 } } }));
    const url = `${ORIGIN}/market/stats.json`;
    const res = await worker.fetch(new Request(url), env, makeCtx().ctx);
    expect(res.status).toBe(200);
    const text = await res.text();
    expect(JSON.parse(text)).toEqual(snapshot);
    const head = await worker.fetch(new Request(url, { method: 'HEAD' }), env, makeCtx().ctx);
    expect(head.status).toBe(200);
    expect(head.headers.get('Content-Length')).toBe(String(new TextEncoder().encode(text).length));
    expect(head.headers.get('ETag')).toBe(res.headers.get('ETag'));
    expect(await head.text()).toBe('');
  });

  it('excludes retired workshop rows from device recovery and plugin capacity', async () => {
    const f = setup();
    const alice = makeIdentity();
    const target = 'plugin:@dsh-go/preserved';
    const install = await worker.fetch(
      await signedRequest(alice, 'POST', '/api/market/v1/install', { target }), f.env, makeCtx().ctx,
    );
    expect(install.status).toBe(200);
    await worker.fetch(
      await signedRequest(alice, 'PUT', '/api/market/v1/like', { target, liked: true }), f.env, makeCtx().ctx,
    );
    await worker.fetch(
      await signedRequest(alice, 'PUT', '/api/market/v1/reactions', { target, tags: ['stable'] }), f.env, makeCtx().ctx,
    );

    const sql = f.statsDo.storage.sql;
    const legacy = 'workshop:pet/legacy';
    sql.exec('INSERT INTO item_likes SELECT ?, voter_hash, day FROM item_likes WHERE item_key = ?', legacy + '1', target);
    sql.exec('INSERT INTO item_reactions SELECT ?, voter_hash, tag FROM item_reactions WHERE item_key = ?', legacy + '1', target);
    // A pre-upgrade database may be at the old capacity entirely because of retired rows.
    sql.exec(`WITH RECURSIVE ids(n) AS (VALUES(1) UNION ALL SELECT n + 1 FROM ids WHERE n < 9999)
      INSERT INTO item_counters (item_key, downloads, likes, updated_at)
      SELECT ? || n, 1, 0, ? FROM ids`, legacy, BASE_TIME);

    const me = await worker.fetch(await signedRequest(alice, 'GET', '/api/market/v1/me'), f.env, makeCtx().ctx);
    expect(await me.json()).toEqual({ likes: [target], reactions: { [target]: ['stable'] } });

    const next = 'plugin:@dsh-go/new';
    const nextInstall = await worker.fetch(
      await signedRequest(makeIdentity(), 'POST', '/api/market/v1/install', { target: next }), f.env, makeCtx().ctx,
    );
    expect(nextInstall.status).toBe(200);

    await publishMarketStats(f.env);
    const published = JSON.parse(new TextDecoder().decode(f.dl.objects.get(STATS_R2_KEY)!.bytes));
    expect(Object.keys(published.plugins).sort()).toEqual(['@dsh-go/new', '@dsh-go/preserved']);
  });
});

describe('publishMarketStats and /p/<pkg>', () => {
  it('publishes only plugin interaction stats and skips unchanged R2 writes', async () => {
    const f = setup();
    const alice = makeIdentity();
    await worker.fetch(
      await signedRequest(alice, 'POST', '/api/market/v1/install', { target: 'plugin:@dsh-go/demo' }),
      f.env,
      makeCtx().ctx,
    );
    await worker.fetch(
      await signedRequest(alice, 'PUT', '/api/market/v1/like', { target: 'plugin:@dsh-go/demo', liked: true }),
      f.env,
      makeCtx().ctx,
    );
    const put = vi.spyOn(f.dl, 'put');
    await publishMarketStats(f.env);
    expect(put).toHaveBeenCalledTimes(1);
    const published = JSON.parse(new TextDecoder().decode(f.dl.objects.get(STATS_R2_KEY)!.bytes));
    expect(published.plugins['@dsh-go/demo']).toEqual({ d: 1, l: 1, t: 4 });
    expect(published).not.toHaveProperty('workshop');
    await publishMarketStats(f.env);
    expect(put).toHaveBeenCalledTimes(1);

    const httpGet = await worker.fetch(new Request(`${ORIGIN}/market/stats.json`), f.env, makeCtx().ctx);
    expect(httpGet.status).toBe(200);
    expect(httpGet.headers.get('Access-Control-Allow-Origin')).toBe('*');
    expect(httpGet.headers.get('Cache-Control')).toBe('public, max-age=300');
    const etag = httpGet.headers.get('ETag')!;
    expect(await httpGet.json()).toEqual(published);
    const notMod = await worker.fetch(new Request(`${ORIGIN}/market/stats.json`, { headers: { 'If-None-Match': etag } }), f.env, makeCtx().ctx);
    expect(notMod.status).toBe(304);
  });

  it('displays plugin install & like stats on /p/<pkg> when stats.json exists and omits gracefully when absent', async () => {
    const f = setup({ MARKET_SOURCE_URL: 'https://example.com/stats-landing/' });
    const entry = {
      version: '1.0.0',
      tier: 'official',
      title: { zh: '媒体插件', en: 'Media Plugin' },
      summary: { zh: '生图与生视频', en: 'Images and video' },
      risk: { level: 'low', flags: ['network'] },
      integrity: 'sha512-' + 'A'.repeat(86) + '==',
      checkedAt: '2026-12-10T00:00:00Z',
      blockedVersions: [],
      dshGo: { adapted: true, features: ['media'] },
      screenshots: [],
    };
    const index = {
      format: 1,
      title: { en: 'DSH Go' },
      plugins: [{ name: '@dsh-go/media', versions: [{ version: '1.0.0', source: { type: 'npm' } }] }],
    };
    const sidecar = { schema: 1, generatedAt: '2026-12-10T00:00:00Z', plugins: { '@dsh-go/media': entry } };
    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input) =>
      Response.json(String(input).endsWith('index.json') ? index : sidecar),
    );

    // Without stats.json: renders cleanly without stats row.
    const plainRes = await worker.fetch(
      new Request(`${ORIGIN}/p/@dsh-go/media`, { headers: { 'Accept-Language': 'zh-CN' } }),
      f.env,
      makeCtx().ctx,
    );
    expect(plainRes.status).toBe(200);
    const plainHtml = await plainRes.text();
    expect(plainHtml).not.toContain('class="stats"');

    // Populate stats.json in DL and test fresh env.
    const f2 = setup({ MARKET_SOURCE_URL: 'https://example.com/stats-landing-2/' });
    await f2.dl.put(
      STATS_R2_KEY,
      JSON.stringify({
        schema: 1,
        generatedAt: '2026-12-10T08:00:00.000Z',
        plugins: { '@dsh-go/media': { d: 42, l: 17, t: 55 } },
      }),
      { httpMetadata: { contentType: 'application/json; charset=utf-8' } },
    );

    const zhRes = await worker.fetch(
      new Request(`${ORIGIN}/p/@dsh-go/media`, { headers: { 'Accept-Language': 'zh-CN' } }),
      f2.env,
      makeCtx().ctx,
    );
    expect(zhRes.status).toBe(200);
    const zhHtml = await zhRes.text();
    expect(zhHtml).toContain('42 次安装');
    expect(zhHtml).toContain('17 赞');

    const enRes = await worker.fetch(
      new Request(`${ORIGIN}/p/@dsh-go/media`, { headers: { 'Accept-Language': 'en-US' } }),
      f2.env,
      makeCtx().ctx,
    );
    const enHtml = await enRes.text();
    expect(enHtml).toContain('42 installs');
    expect(enHtml).toContain('17 likes');
  });
});

it('exports MarketStats class and uses global object name', () => {
  expect(typeof MarketStats).toBe('function');
  expect(MARKET_STATS_OBJECT_NAME).toBe('global');
});
