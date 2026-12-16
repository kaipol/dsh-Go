import type { RateLimiter } from './limits';

export interface Env {
  /** HTTPS plugin-market publication root; defaults to the official Pages site. */
  MARKET_SOURCE_URL?: string;
  /** Beta release files and update manifests. */
  BUCKET: R2Bucket;
  /** Public download bucket: release mirrors and plugin-market assets. */
  DL: R2Bucket;
  /** Beta access grants and cached plugin-market catalog. */
  QUOTA?: KVNamespace;
  /** Wrong beta access keys. */
  BETA_GUARD?: DurableObjectNamespace;
  /** Plugin-market install, like, and reaction state. */
  MARKET_STATS?: DurableObjectNamespace;
  /** Beta access-key and signed-download secret. */
  BETA_SECRET?: string;
  /** HMAC key used only to pseudonymize plugin-market interaction state. */
  USAGE_SECRET?: string;
  READ_LIMIT?: RateLimiter;
  MARKET_STATS_LIMIT?: RateLimiter;
  /** `public`: anyone can download; otherwise /beta requires an access key. */
  DOWNLOAD_ACCESS?: string;
  /** Base URL of the Hong Kong bucket used for the China download route. */
  CN_BASE_URL?: string;
  /** Base URL of the public download bucket. */
  DL_BASE_URL?: string;
  /** Optional no-scope token for the home page's GitHub star count. */
  GITHUB_TOKEN?: string;
}
