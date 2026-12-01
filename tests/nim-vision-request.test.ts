import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { once } from 'node:events';
import { callNimWithFallback } from '../src/ai/nim';

test('vision request disables reasoning so label JSON fits the response budget', async () => {
  let requestBody: Record<string, unknown> | undefined;
  const server = createServer(async (request, response) => {
    const chunks: Buffer[] = [];
    for await (const chunk of request) chunks.push(Buffer.from(chunk));
    requestBody = JSON.parse(Buffer.concat(chunks).toString()) as Record<string, unknown>;
    response.writeHead(200, { 'content-type': 'application/json' });
    response.end(JSON.stringify({
      id: 'test', object: 'chat.completion', created: 1, model: 'test-vision',
      choices: [{ index: 0, finish_reason: 'stop', message: { role: 'assistant', content: '{"status":"success"}' } }],
    }));
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  assert.ok(address && typeof address !== 'string');
  const originalKey = process.env.NVIDIA_API_KEY;
  const originalBase = process.env.NVIDIA_BASE_URL;
  process.env.NVIDIA_API_KEY = 'test-key';
  process.env.NVIDIA_BASE_URL = `http://127.0.0.1:${address.port}/v1`;
  try {
    const result = await callNimWithFallback(
      ['test-vision'],
      [{ role: 'user', content: 'Read this synthetic label.' }],
      { deadline: Date.now() + 5000 },
    );
    assert.equal(result, '{"status":"success"}');
    assert.deepEqual(requestBody?.chat_template_kwargs, { enable_thinking: false });
  } finally {
    if (originalKey === undefined) delete process.env.NVIDIA_API_KEY;
    else process.env.NVIDIA_API_KEY = originalKey;
    if (originalBase === undefined) delete process.env.NVIDIA_BASE_URL;
    else process.env.NVIDIA_BASE_URL = originalBase;
    server.close();
  }
});
