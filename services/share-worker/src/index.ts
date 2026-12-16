// Cloudflare Worker entry for beta downloads, plugin market and update feeds.

import { json } from './api';
import type { Env } from './env';
import { beta, isBetaPath } from './beta';
export { BetaGuard } from './beta-guard';
import { accessMode, download, isDownloadPath } from './download';
import { githubStars } from './github';
import { isMarketPath, market, publishMarket } from './market';
import { isMarketStatsPath, marketStats, publishMarketStats } from './market-stats';
export { MarketStats } from './market-stats';
import type { Ctx } from './files';
import { notFound } from './site';

async function route(request: Request, env: Env, ctx: Ctx): Promise<Response> {
  const path = new URL(request.url).pathname;
  const method = request.method;

  if (isMarketStatsPath(path)) return marketStats(request, env, ctx);
  if (path.startsWith('/api/')) {
    if (path === '/api/github/stars') return githubStars(request, env, ctx);
    return json(404, { error: 'not_found' });
  }

  if (isMarketPath(path)) return market(request, env, ctx);
  if (isBetaPath(path)) return beta(request, env, ctx);
  if (isDownloadPath(path)) return accessMode(env) === 'public' ? download(request, env, ctx) : notFound();
  if (path === '/update.json' || path.startsWith('/__edge/')) return notFound();
  if (method !== 'GET' && method !== 'HEAD') return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } });
  // The site's files never get here (wrangler.jsonc assets): no such file, or a hidden one.
  return notFound();
}

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    try {
      return await route(request, env, ctx);
    } catch (e) {
      console.error('unhandled', e instanceof Error ? e.message : String(e));
      return json(500, { error: 'internal' });
    }
  },
  async scheduled(_controller: ScheduledController, env: Env): Promise<void> {
    const tasks: Promise<void>[] = [publishMarket(env)];
    if (env.MARKET_STATS) tasks.push(publishMarketStats(env));
    // Independent publication failures must not settle the scheduled handler
    // while sibling publications are still in flight.
    const results = await Promise.allSettled(tasks);
    for (const result of results) if (result.status === 'rejected') throw result.reason;
  },
} satisfies ExportedHandler<Env>;
