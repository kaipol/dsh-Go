// Diagnostic only: lawful elapsed time can invalidate a fixed-time cache expectation.
import { afterEach, describe, expect, it, vi } from 'vitest';
import worker from '../src/index';
import { makeCtx, makeEnv } from './fakes';

const initialCaches = Object.getOwnPropertyDescriptor(globalThis, 'caches');

afterEach(() => {
  vi.restoreAllMocks();
  if (initialCaches) Object.defineProperty(globalThis, 'caches', initialCaches);
  else delete (globalThis as { caches?: unknown }).caches;
});

async function run(env: ReturnType<typeof makeEnv>['env']) {
  const { ctx } = makeCtx();
  return worker.fetch(new Request('https://go.dshtui.com/market/index.json'), env, ctx);
}

function catalog() {
  return {
    index: { format: 1, title: { en: 'DSH Go' }, plugins: [
      { name: '@scope/plugin', versions: [{ version: '1.2.3', source: { type: 'npm' } }] },
    ] },
    sidecar: { schema: 1, generatedAt: '2026-10-30T00:00:00Z', plugins: {
      '@scope/plugin': {
        version: '1.2.3', tier: 'community', title: { zh: '搜索', en: 'Search' },
        summary: { zh: '搜索网页', en: 'Search the web' },
        risk: { level: 'medium', flags: ['network', 'shell'] },
        integrity: 'sha512-' + 'A'.repeat(86) + '==', checkedAt: '2026-10-30T00:00:00Z',
        blockedVersions: [], dshGo: { adapted: false, features: [] }, screenshots: [],
      },
    } },
  };
}

describe('market test reference-time boundary', () => {
  for (const [elapsed, maxAge] of [[540000, 60], [541000, 59]] as const) {
    it(`after ${elapsed}ms the real response has max-age=${maxAge}`, async () => {
      const t0 = Date.parse('2026-10-30T04:00:00Z');
      const clock = vi.spyOn(Date, 'now').mockReturnValue(t0);
      const pair = catalog();
      const upstream = vi.spyOn(globalThis, 'fetch').mockImplementation(async (input) =>
        Response.json(String(input).endsWith('index.json') ? pair.index : pair.sidecar));
      const { env } = makeEnv({ MARKET_SOURCE_URL: `https://example.com/clock-diagnostic-${elapsed}/` });
      const first = await run(env);
      expect(first.status).toBe(200);
      expect(first.headers.get('cache-control')).toBe('public, max-age=600');
      expect(upstream).toHaveBeenCalledTimes(2);
      clock.mockReturnValue(t0 + elapsed);
      const second = await run(env);
      expect(second.status).toBe(200);
      expect(upstream).toHaveBeenCalledTimes(2);
      expect(second.headers.get('cache-control')).toBe(`public, max-age=${maxAge}`);
    });
  }
});
