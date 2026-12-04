import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer } from 'node:http';
import { randomUUID } from 'node:crypto';
import { exportJWK, generateKeyPair, SignJWT } from 'jose';
import test from 'node:test';

test('mobile Cognito API reads, updates and removes only its own MariaDB profile', {
  skip: process.env.RUN_DATABASE_TESTS !== '1', timeout: 30000,
}, async (t) => {
  assert.match(process.env.DATABASE_NAME ?? '', /^codex_platform_test/);
  const { publicKey, privateKey } = await generateKeyPair('RS256');
  const jwk = { ...await exportJWK(publicKey), kid: 'mobile-test', alg: 'RS256', use: 'sig' };
  let identityDeletes = 0;
  const cognito = createServer((req, res) => {
    res.setHeader('Content-Type', 'application/json');
    if (req.method === 'POST' && req.headers['x-amz-target']?.endsWith('.DeleteUser')) {
      identityDeletes++;
      res.end('{}');
    } else res.end(JSON.stringify({ keys: [jwk] }));
  }).listen(0, '127.0.0.1');
  await once(cognito, 'listening');
  t.after(() => new Promise((resolve) => cognito.close(resolve)));
  const issuer = `http://127.0.0.1:${cognito.address().port}/pool`;
  process.env.COGNITO_ISSUER = issuer;
  process.env.COGNITO_AUDIENCE = 'mobile-test-client';
  process.env.APP_BASE_PATH = '/player-api';
  const { pool, closePool } = await import('../src/db/pool.js');
  const { runMigrations, verifyMigrations } = await import('../src/db/migrate.js');
  t.after(closePool);
  await runMigrations();
  await verifyMigrations();
  const { app } = await import('../src/app.js');
  const server = app.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise((resolve) => server.close(resolve)));
  const origin = `http://127.0.0.1:${server.address().port}`;
  assert.equal((await fetch(origin + '/player-api/health')).status, 200);
  const base = origin + '/player-api/api';
  const sub = randomUUID();
  async function token(subject, tokenUse = 'access') {
    return new SignJWT({ token_use: tokenUse, client_id: 'mobile-test-client', origin_jti: subject })
      .setProtectedHeader({ alg: 'RS256', kid: 'mobile-test' })
      .setIssuer(issuer).setSubject(subject).setExpirationTime('1h').sign(privateKey);
  }
  async function call(path, bearer, method = 'GET', body) {
    return fetch(base + path, {
      method,
      headers: { Authorization: `Bearer ${bearer}`, 'Content-Type': 'application/json' },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
  }
  assert.equal((await call('/users/me', 'invalid')).status, 401);
  assert.equal((await call('/auth/sync', await token(sub, 'id'), 'POST', {})).status, 401);
  const access = await token(sub);
  assert.equal((await call('/auth/sync', access, 'POST', { username: 'Mobile test' })).status, 200);
  const own = (await (await call('/users/me', access)).json()).user;
  assert.equal(own.cognito_sub, sub);
  const patch = await call('/users/me', access, 'PATCH', { display_name: 'Profil mobile', bio: 'Test local' });
  assert.equal(patch.status, 200);
  assert.equal((await patch.json()).user.display_name, 'Profil mobile');
  const otherAccess = await token(randomUUID());
  assert.equal((await call('/auth/sync', otherAccess, 'POST', {})).status, 200);
  const other = (await (await call('/users/me', otherAccess)).json()).user;
  assert.notEqual(other.id, own.id);
  assert.notEqual(other.display_name, 'Profil mobile');
  assert.equal((await call('/users/me', access, 'DELETE')).status, 204);
  assert.equal(identityDeletes, 1);
  assert.equal((await call('/users/me', access)).status, 401);
  assert.equal((await call('/users/me', otherAccess)).status, 200);
  const [[deleted]] = await pool.query('SELECT cognito_sub, status FROM users WHERE id = ?', [own.id]);
  assert.equal(deleted.cognito_sub, null);
  assert.equal(deleted.status, 'deleted');
  const [[profiles]] = await pool.query('SELECT COUNT(*) AS count FROM player_profiles WHERE user_id = ?', [own.id]);
  assert.equal(Number(profiles.count), 0);
});
