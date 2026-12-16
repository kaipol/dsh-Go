import { execFileSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath, URL } from 'node:url';
import { expect, it } from 'vitest';

it('builds the home assets without copying retired public share pages', () => {
  const repo = fileURLToPath(new URL('../../../', import.meta.url));
  const copy = mkdtempSync(join(tmpdir(), 'share-build-site-'));
  try {
    const worker = join(copy, 'services/share-worker');
    mkdirSync(join(worker, 'scripts'), { recursive: true });
    mkdirSync(join(copy, 'site/home'), { recursive: true });
    cpSync(join(repo, 'services/share-worker/scripts/build-site.mjs'), join(worker, 'scripts/build-site.mjs'));
    cpSync(join(repo, 'site/home/dist'), join(copy, 'site/home/dist'), { recursive: true });
    const source = join(copy, 'site/home/dist/index.html');
    const modified = statSync(source).mtimeMs;
    const build = () => execFileSync(process.execPath, ['scripts/build-site.mjs'], { cwd: worker });
    const output = join(worker, 'public');
    // Incremental builds may start with a previously published viewer and landing page.
    mkdirSync(join(output, 'share'), { recursive: true });
    writeFileSync(join(output, 'share/index.html'), 'old landing page');
    writeFileSync(join(output, 'c.html'), 'old viewer');
    build();
    for (const path of ['share', 'c.html', 'favicon.svg']) expect(existsSync(join(output, path)), path).toBe(false);
    const robots = readFileSync(join(output, 'robots.txt'), 'utf8');
    expect(robots).toContain('Allow: /$');
    expect(robots).not.toMatch(/^Allow: \/(?:share|c\.html|workshop|market)\b/m);
    expect(readFileSync(join(output, '_headers'), 'utf8')).not.toContain('/favicon.svg');
    expect(readFileSync(join(output, '_redirects'), 'utf8')).toBe('/ /index.html 200\n');
    expect(statSync(source).mtimeMs).toBe(modified);
    build();
    expect(readFileSync(join(output, 'index.html'), 'utf8')).toContain('<title>DSH Go');
    expect(statSync(source).mtimeMs).toBe(modified);
  } finally {
    rmSync(copy, { recursive: true, force: true });
  }
});
