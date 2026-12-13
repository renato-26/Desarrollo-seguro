import test from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../../backend/src/app.js';

test('EVA4: API expone el SHA Git de la imagen sin permitir caché', async () => {
  const previous = process.env.APP_COMMIT_SHA;
  const version = 'a'.repeat(40);
  process.env.APP_COMMIT_SHA = version;
  const server = createApp({checkDatabase:async()=>true}).listen(0,'127.0.0.1');
  await new Promise(resolve=>server.once('listening',resolve));
  try {
    const response = await fetch(`http://127.0.0.1:${server.address().port}/api/version`);
    assert.equal(response.status,200);
    assert.equal(response.headers.get('cache-control'),'no-store');
    assert.deepEqual(await response.json(), {commit:version});
  } finally {
    await new Promise(resolve=>server.close(resolve));
    if(previous === undefined) delete process.env.APP_COMMIT_SHA;
    else process.env.APP_COMMIT_SHA = previous;
  }
});
