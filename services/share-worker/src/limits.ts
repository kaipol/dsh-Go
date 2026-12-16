// Per-client burst rate limits for Worker reads.

export interface RateLimiter {
  limit(options: { key: string }): Promise<{ success: boolean }>;
}

/** The client a limit applies to: the IPv4 address, or the /64 of an IPv6
 *  one (a single subscriber usually holds a whole /64). */
export function clientKey(request: Request): string {
  const ip = request.headers.get('CF-Connecting-IP')?.trim() || 'unknown';
  if (!ip.includes(':')) return ip;
  return expandV6(ip).slice(0, 4).join(':') + '::/64';
}

function expandV6(ip: string): string[] {
  const clean = ip.split('%')[0]!.toLowerCase();
  const [head, tail] = clean.includes('::') ? clean.split('::', 2) : [clean, null];
  const left = head ? head.split(':') : [];
  const right = tail ? tail.split(':') : [];
  // An IPv4 suffix occupies two groups but remains one split entry.
  const entryCount = clean.includes('.') ? 7 : 8;
  const fill = tail === null ? [] : new Array(Math.max(0, entryCount - left.length - right.length)).fill('0');
  return [...left, ...fill, ...right].map((g) => g.replace(/^0+(?=.)/, '') || '0');
}

export async function burstAllowed(limiter: RateLimiter | undefined, key: string): Promise<boolean> {
  if (!limiter) return true;
  try {
    return (await limiter.limit({ key })).success;
  } catch (e) {
    console.error('rate limit binding failed', e instanceof Error ? e.message : String(e));
    return true;
  }
}
