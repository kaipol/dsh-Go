import { describe, expect, it } from 'vitest';
import { parseUpdaterAgent } from '../src/stats';

describe('updater User-Agent fields', () => {
  it('keeps reported version and ABI parsing for updater requests', () => {
    expect(parseUpdaterAgent('dsh-app-updater/0.9.9+10301000 (arm64-v8a)')).toEqual({
      app: '0.9.9+10301000', abi: 'arm64-v8a',
    });
    expect(parseUpdaterAgent('dsh-app-updater/0.9.9 (mips)')).toEqual({ app: '0.9.9', abi: '' });
    expect(parseUpdaterAgent('curl/8')).toEqual({ app: '', abi: '' });
  });
});
