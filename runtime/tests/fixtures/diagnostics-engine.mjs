// Keep the actual agent, prompt and tool registry. Only the model endpoint is synthetic.
import { mkdtemp, writeFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

function sseResponse(events, { status = 200, headers = {} } = {}) {
  const text = events.map((event) => `event: ${event.type}\ndata: ${JSON.stringify(event)}\n\n`).join('');
  return new Response(text, { status, headers: { 'content-type': 'text/event-stream', ...headers } });
}

function textResponse(text = 'Synthetic fixture reply', { model = 'c750-fixture-model' } = {}) {
  return sseResponse([
    { type: 'message_start', message: { id: 'synthetic-message', type: 'message', role: 'assistant', model,
      content: [], stop_reason: null, stop_sequence: null, usage: { input_tokens: 5, output_tokens: 0 } } },
    { type: 'content_block_start', index: 0, content_block: { type: 'text', text: '' } },
    { type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text } },
    { type: 'content_block_stop', index: 0 },
    { type: 'message_delta', delta: { stop_reason: 'end_turn', stop_sequence: null }, usage: { output_tokens: 3 } },
    { type: 'message_stop' },
  ]);
}

export async function createFixture(rootExecutor) {
  const prefix = resolve(process.env.DSH_PREFIX);
  const base = join(prefix, 'node_modules', '@deepseek-ai');
  const load = name => import(pathToFileURL(join(base, name, 'lib/index.js')).href);
  const [boot, deepseek, llm] = await Promise.all(['dsh-app-boot', 'dsh-llm-deepseek', 'dsh-llm'].map(load));
  const home = await mkdtemp(join(tmpdir(), 'dsh-go-diagnostics-'));
  const previousHome = process.env.DSH_HOME;
  const originalFetch = globalThis.fetch;
  process.env.DSH_HOME = home;
  const endpoint = new URL('https://diagnostics.invalid/anthropic');
  const requests = [];
  let ctx;
  globalThis.fetch = async (input, init = {}) => {
    const url = new URL(typeof input === 'string' || input instanceof URL ? input : input.url);
    if (url.origin !== endpoint.origin) throw new Error('Network disabled outside the synthetic diagnostics fixture endpoint');
    init.signal?.throwIfAborted();
    const request = { url, init, rawBody: init.body,
      body: typeof init.body === 'string' ? JSON.parse(init.body) : init.body,
      sessionId: new Headers(init.headers).get('x-deepseek-harness-session-id') };
    requests.push(request);
    if (url.pathname.endsWith('/messages')) return textResponse();
    throw new Error('Synthetic transport has no handler for this endpoint');
  };
  async function dispose() {
    try { await ctx?.fiber.dispose(); }
    finally {
      globalThis.fetch = originalFetch;
      if (previousHome === undefined) delete process.env.DSH_HOME;
      else process.env.DSH_HOME = previousHome;
      await rm(home, { recursive: true, force: true });
    }
  }
  try {
    const entry = (id, name, config = {}) => ({ id,
      name: pathToFileURL(join(base, name, 'lib/index.js')).href, config });
    const main = join(home, 'fixture-main.json');
    await writeFile(main, JSON.stringify([
      entry('data', 'dsh-session-data-persisted'), entry('sessions', 'dsh-session-store'),
      entry('projections', 'dsh-session-projection'), entry('agents', 'dsh-agent'),
      entry('presets', 'dsh-agent-preset-registry', { default: 'ordinary' }),
      entry('prompt', 'dsh-system-prompt', { includeHarnessIdentity: true, includeRuntimeContext: true }),
      entry('llm', 'dsh-llm'), entry('tools', 'dsh-tools'),
      entry('native', `dsh-tool-registry-${rootExecutor}`), entry('loop', 'dsh-agent-loop'),
    ]));
    ctx = await boot.boot('dsh', main, [], (host) => {
      host.provide('profileContext', { dir: home, installAnchor: join(base, 'dsh-session/package.json') });
      host.provide('permissionPresets', { current: () => 'workspace-write' });
      if (rootExecutor === 'ptc') host.provide('ptcRuntime', {
        language: 'typescript',
        async evaluate() { throw new Error('This fixture must never execute a program'); },
      });
    });
    const route = { provider: 'c750-direct-deepseek', model: 'c750-fixture-model', reasoningEffort: 'off', maxTokens: 128 };
    const providerOptions = deepseek.resolveAdapterOptions({
      baseURL: endpoint.href, thinking: 'disabled', maxTokens: 128, defaultContextWindow: 8192,
      models: [{ id: route.model, inputModalities: ['text'], maxTokens: 128, contextWindow: 8192 }],
      streamIdleTimeoutMs: 5000, retryPolicy: { mode: 'normal', maxRetries: 0,
        backoff: { initialDelayMs: 1, maxDelayMs: 1, jitterRatio: 0 } },
    });
    const provider = new deepseek.DeepSeekAdapter({
      options: () => providerOptions,
      resolveAuth: async () => ({ headers: { authorization: 'Bearer synthetic-not-a-credential' } }),
      prepareExtensions: async () => ({ fields: {}, accept: async () => {} }),
      onExtensionsOmitted() {}, onExtensionsUnaccepted() {},
      resolveUserId: () => 'synthetic-user',
    });
    ctx.llm.registerAdapter([route.provider], provider);
    await ctx.agentPresets.register({ id: 'ordinary', plugins: [] });
    ctx.systemPrompt.context({ name: 'fixture:real-runtime-context', order: 115, required: true,
      interpolate: false, text: 'SYNTHETIC_RUNTIME_CONTEXT' });

    return {
      home, ctx, engine: { prefix, base, load }, requests, dispose,
      createAgent: (sessionId, { preset }) => ctx.agents.create({ sessionId, agentOptions: route,
        meta: { cwd: home, agentPreset: preset },
        setup: async agentCtx => { await ctx.agentPresets.mount(agentCtx, preset); },
      }),
      async send(agent, text) {
        agent.followup(llm.createUserMessage({ source: { kind: 'user' }, content: [{ type: 'text', text }] }));
        await agent.whenIdle();
      },
    };
  } catch (error) {
    await dispose();
    throw error;
  }
}

export function requestSystemText(request) {
  const system = request.body?.system ?? [];
  return typeof system === 'string' ? system : system.filter((block) => block.type === 'text').map((block) => block.text).join('\n\n');
}
