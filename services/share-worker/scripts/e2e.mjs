#!/usr/bin/env node
// End-to-end check against a running dshgo-share Worker.
//
//   node scripts/e2e.mjs https://go.chimneys.ai

import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';
import { resolve } from 'node:path';

export async function run(base, { log = console.log } = {}) {
  base = base.replace(/\/+$/, '');
  const home = await fetch(`${base}/`);
  assert.equal(home.status, 200, 'home page');
  assert.match(home.headers.get('content-security-policy') ?? '', /default-src 'none'/);
  assert.match(await home.text(), /<title>DSH Go/);
  log('ok - public home page');

  const feed = await fetch(`${base}/beta/update.json`);
  assert.ok([401, 404].includes(feed.status), `update feed without a channel token: ${feed.status}`);
  const download = await fetch(`${base}/download`, { redirect: 'manual' });
  const beta = await fetch(`${base}/beta`, { redirect: 'manual' });
  assert.ok(download.status === 200 || download.status === 404, `/download: ${download.status}`);
  assert.ok(beta.status === 200 || beta.status === 302, `/beta: ${beta.status}`);
  assert.ok(download.status === 200 || beta.status === 200, 'one download page is available');
  log('ok - update feed authorization and download page');

  // Provisioning runs this against the live host. Write methods are tested on the local Worker only.
  for (const path of [
    '/api/v1/c', '/api/v1/c/Ab3dE5gH9k', '/c/Ab3dE5gH9k', '/share/',
    '/api/usage/v1', '/api/usage/v4', '/api/island/claim', '/api/island/stats',
    '/api/fish/v1/0123456789abcdef0123/card', '/api/ocean/v1/pulse', '/f',
    '/api/workshop/v1/capabilities', '/workshop/admin', '/market/workshop.json',
    '/market/companions.json', '/market/pets.json', '/market/adapters.json',
  ]) {
    const response = await fetch(base + path, { redirect: 'manual' });
    assert.equal(response.status, 404, `${path}: ${response.status}`);
  }
  log('ok - retired share, social, pet-market, workshop and telemetry routes return 404');
  return { base };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const base = process.argv[2];
  if (!base) {
    console.error('usage: node scripts/e2e.mjs <base-url>');
    process.exit(2);
  }
  run(base).then(
    () => console.log('e2e: all passed'),
    error => {
      console.error('e2e: FAILED', error?.message ?? error);
      process.exit(1);
    },
  );
}
