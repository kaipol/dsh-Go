import { execFile } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { afterAll, describe, expect, it } from 'vitest';

const worker = resolve(__dirname, '..');
const dir = mkdtempSync(join(tmpdir(), 'dshgo-github-downloads-'));
const script = join(worker, 'scripts/github-downloads.sh');
const pages = join(dir, 'releases.json');
const log = join(dir, 'commands.log');

function run(args: string[]): Promise<{ code: number; out: string }> {
  return new Promise(done => {
    execFile(script, args, {
      cwd: worker,
      env: { PATH: `${join(worker, 'test/publish-fakes')}:${process.env.PATH}`, FAKE_GH_API: pages, FAKE_LOG: log },
      timeout: 30_000,
    }, (error, stdout, stderr) => done({ code: error ? (typeof error.code === 'number' ? error.code : 1) : 0, out: stdout + stderr }));
  });
}

afterAll(() => rmSync(dir, { recursive: true, force: true }));

describe('GitHub release download report', () => {
  it('reports GitHub asset counts without Worker analytics', async () => {
    const asset = (name: string, download_count: number) => ({ name, download_count, size: 1 });
    writeFileSync(pages, JSON.stringify([
      { tag_name: 'v0.9.8', published_at: '2026-10-30T02:00:00Z', draft: false, prerelease: false,
        assets: [asset('dsh-go-0.9.8-arm64.apk', 1234), asset('update.json', 5678)] },
      { tag_name: 'v0.9.9', published_at: null, draft: true, prerelease: false,
        assets: [asset('dsh-go-0.9.9-arm64.apk', 0)] },
    ]));
    writeFileSync(log, '');
    const { code, out } = await run([]);
    expect(code).toBe(0);
    expect(out).toContain('v0.9.8');
    expect(out).toContain('dsh-go-0.9.8-arm64.apk');
    expect(out).toContain('1234');
    expect(out).not.toContain('v0.9.9');
    expect(readFileSync(log, 'utf8')).toBe('gh api --paginate repos/ccch1mneyyy/dsh-go/releases?per_page=100\n');
  });
});
