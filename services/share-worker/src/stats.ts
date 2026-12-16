// Shared day and HMAC helpers for plugin-market interaction stats.

const DAY_MS = 86_400_000;
const OFFSET_MS = 8 * 3_600_000;
const encoder = new TextEncoder();

export function statsDay(now = Date.now()): string {
  return new Date(now + OFFSET_MS).toISOString().slice(0, 10);
}

export function nextDayStart(now = Date.now()): number {
  return Math.floor((now + OFFSET_MS) / DAY_MS) * DAY_MS + DAY_MS - OFFSET_MS;
}

export function addDays(day: string, days: number): string {
  return new Date(Date.parse(`${day}T00:00:00Z`) + days * DAY_MS).toISOString().slice(0, 10);
}

function hex(bytes: ArrayBuffer, take: number): string {
  return [...new Uint8Array(bytes).slice(0, take)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

let hmacMemo: { secret: string; key: CryptoKey } | null = null;

export async function hmacHex(key: string | CryptoKey, message: string, bytes: number): Promise<string> {
  let cryptoKey: CryptoKey;
  if (typeof key !== 'string') {
    cryptoKey = key;
  } else if (hmacMemo?.secret === key) {
    cryptoKey = hmacMemo.key;
  } else {
    cryptoKey = await crypto.subtle.importKey('raw', encoder.encode(key), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
    hmacMemo = { secret: key, key: cryptoKey };
  }
  return hex(await crypto.subtle.sign('HMAC', cryptoKey, encoder.encode(message)), bytes);
}

export function resetStatsMemo(): void {
  hmacMemo = null;
}

const ABIS = new Set(['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86']);

/** `dsh-app-updater/<version> (<abi>)` → its parts. */
export function parseUpdaterAgent(ua: string | null): { app: string; abi: string } {
  const match = /^dsh-app-updater\/([0-9][0-9A-Za-z.+-]{0,39})(?:\s+\(([a-z0-9_-]{1,16})\))?/.exec(ua ?? '');
  return { app: match?.[1] ?? '', abi: match?.[2] && ABIS.has(match[2]) ? match[2] : '' };
}
