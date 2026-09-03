import assert from 'node:assert/strict';
import { after, before, describe, it } from 'node:test';
import { hashToken } from '../src/auth.ts';
import { googlePayload, type Harness, startHarness } from './helpers.ts';

describe('health', () => {
  it('reports devLogin true when ALLOW_DEV_LOGIN=true and NODE_ENV is not production', async () => {
    const h = await startHarness();
    const res = await h.req('GET', '/health');
    assert.equal(res.status, 200);
    assert.deepEqual(res.body, { ok: true, devLogin: true, version: '1.0.0' });
    await h.close();
  });

  it('reports devLogin false when ALLOW_DEV_LOGIN=false', async () => {
    const h = await startHarness({ ALLOW_DEV_LOGIN: 'false' });
    const res = await h.req('GET', '/health');
    assert.equal(res.body.devLogin, false);
    await h.close();
  });

  it('reports devLogin false in production even when ALLOW_DEV_LOGIN=true', async () => {
    const h = await startHarness({ NODE_ENV: 'production' });
    const res = await h.req('GET', '/health');
    assert.equal(res.body.devLogin, false);
    await h.close();
  });

  it('outlives the Dart HttpClient idle timeout and keeps headersTimeout above it', async () => {
    const h = await startHarness();
    // Dart's HttpClient pools idle connections for 15 s and reuses them without
    // retrying, so the server must be the slower one to hang up.
    assert.ok(
      h.app.httpServer.keepAliveTimeout >= 15_000,
      `keepAliveTimeout was ${h.app.httpServer.keepAliveTimeout}`,
    );
    assert.ok(
      h.app.httpServer.headersTimeout > h.app.httpServer.keepAliveTimeout,
      `headersTimeout ${h.app.httpServer.headersTimeout} must exceed keepAliveTimeout ${h.app.httpServer.keepAliveTimeout}`,
    );
    await h.close();
  });
});

describe('POST /auth/dev', () => {
  let h: Harness;
  before(async () => {
    h = await startHarness();
  });
  after(async () => {
    await h.close();
  });

  it('issues a token and a user', async () => {
    const res = await h.req('POST', '/auth/dev', {
      body: { email: 'Sam@Example.com', name: 'Sam Student', role: 'student' },
    });
    assert.equal(res.status, 200);
    assert.equal(typeof res.body.token, 'string');
    assert.ok(res.body.token.length >= 40);
    assert.equal(res.body.user.email, 'sam@example.com');
    assert.equal(res.body.user.name, 'Sam Student');
    assert.equal(res.body.user.role, 'student');
    assert.equal(res.body.user.pictureUrl, null);
    assert.match(
      res.body.user.id,
      /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/,
    );
  });

  it('upserts by email and takes role/name from the body', async () => {
    const first = await h.devLogin('upsert@example.com', 'First Name', 'student');
    const second = await h.devLogin('upsert@example.com', 'Second Name', 'teacher');
    assert.equal(first.user.id, second.user.id);
    assert.equal(second.user.name, 'Second Name');
    assert.equal(second.user.role, 'teacher');
  });

  it('rejects a bad role with 400 VALIDATION', async () => {
    const res = await h.req('POST', '/auth/dev', {
      body: { email: 'x@example.com', name: 'X', role: 'admin' },
    });
    assert.equal(res.status, 400);
    assert.equal(res.body.error.code, 'VALIDATION');
  });

  it('rejects a bad email with 400 VALIDATION', async () => {
    const res = await h.req('POST', '/auth/dev', {
      body: { email: 'not-an-email', name: 'X', role: 'student' },
    });
    assert.equal(res.status, 400);
    assert.equal(res.body.error.code, 'VALIDATION');
  });
});

describe('POST /auth/dev when disabled', () => {
  it('returns 404 NOT_FOUND when ALLOW_DEV_LOGIN=false', async () => {
    const h = await startHarness({ ALLOW_DEV_LOGIN: 'false' });
    const res = await h.req('POST', '/auth/dev', {
      body: { email: 'a@example.com', name: 'A', role: 'student' },
    });
    assert.equal(res.status, 404);
    assert.deepEqual(res.body, { error: { code: 'NOT_FOUND', message: 'Route not found' } });
    await h.close();
  });

  it('returns 404 NOT_FOUND in production', async () => {
    const h = await startHarness({ NODE_ENV: 'production' });
    const res = await h.req('POST', '/auth/dev', {
      body: { email: 'a@example.com', name: 'A', role: 'student' },
    });
    assert.equal(res.status, 404);
    assert.equal(res.body.error.code, 'NOT_FOUND');
    await h.close();
  });
});

describe('POST /auth/google', () => {
  let h: Harness;
  before(async () => {
    h = await startHarness();
  });
  after(async () => {
    await h.close();
  });

  it('signs in and assigns teacher from TEACHER_EMAILS', async () => {
    h.google.payload = googlePayload();
    const res = await h.req('POST', '/auth/google', { body: { idToken: 'fake' } });
    assert.equal(res.status, 200);
    assert.equal(res.body.user.email, 'teacher@example.com');
    assert.equal(res.body.user.role, 'teacher');
    assert.equal(res.body.user.name, 'Terry Teacher');
    assert.equal(res.body.user.pictureUrl, 'https://example.com/t.png');
  });

  it('matches TEACHER_EMAILS case-insensitively and after trimming', async () => {
    h.google.payload = googlePayload({ sub: 'sub-head', email: 'HEAD.TEACHER@example.com' });
    const res = await h.req('POST', '/auth/google', { body: { idToken: 'fake' } });
    assert.equal(res.status, 200);
    assert.equal(res.body.user.role, 'teacher');
  });

  it('rejects an unverified email with 401 UNAUTHORIZED', async () => {
    h.google.payload = googlePayload({ sub: 'sub-unv', email: 'u@example.com', emailVerified: false });
    const res = await h.req('POST', '/auth/google', { body: { idToken: 'fake' } });
    assert.equal(res.status, 401);
    assert.equal(res.body.error.code, 'UNAUTHORIZED');
  });

  it('turns a verifier exception into 401 UNAUTHORIZED', async () => {
    h.google.payload = null;
    h.google.error = new Error('Invalid token signature');
    const res = await h.req('POST', '/auth/google', { body: { idToken: 'fake' } });
    assert.equal(res.status, 401);
    assert.equal(res.body.error.code, 'UNAUTHORIZED');
    h.google.error = null;
  });

  it('rejects a missing idToken with 400 VALIDATION', async () => {
    const res = await h.req('POST', '/auth/google', { body: {} });
    assert.equal(res.status, 400);
    assert.equal(res.body.error.code, 'VALIDATION');
  });
});

describe('POST /auth/google role re-evaluation', () => {
  // Each case needs its own env, so the harnesses are collected here and closed
  // in after(): closing inline would leak the server whenever an assertion throws.
  const harnesses: Harness[] = [];
  after(async () => {
    for (const h of harnesses) {
      await h.close();
    }
  });

  it('re-evaluates the role on EVERY login and refreshes email/name/picture', async () => {
    const h = await startHarness({ TEACHER_EMAILS: 'promoted@example.com' });
    harnesses.push(h);

    h.google.payload = googlePayload({ sub: 'sub-flip', email: 'plain@example.com' });
    const first = await h.req('POST', '/auth/google', { body: { idToken: 'fake' } });
    assert.equal(first.status, 200);
    assert.equal(first.body.user.role, 'student');

    // Same google sub, but the email is now on the teacher list.
    h.google.payload = googlePayload({
      sub: 'sub-flip',
      email: 'PROMOTED@example.com',
      name: 'Renamed',
      picture: null,
    });
    const second = await h.req('POST', '/auth/google', { body: { idToken: 'fake' } });
    assert.equal(second.status, 200);
    assert.equal(second.body.user.id, first.body.user.id, 'same user row');
    assert.equal(second.body.user.role, 'teacher');
    assert.equal(second.body.user.email, 'promoted@example.com');
    assert.equal(second.body.user.name, 'Renamed');
    assert.equal(second.body.user.pictureUrl, null);

    // ...and demoted again when the email leaves the teacher list.
    h.google.payload = googlePayload({ sub: 'sub-flip', email: 'plain@example.com' });
    const third = await h.req('POST', '/auth/google', { body: { idToken: 'fake' } });
    assert.equal(third.body.user.id, first.body.user.id);
    assert.equal(third.body.user.role, 'student');
  });

  it('links a Google login onto an existing dev-login account with the same email', async () => {
    const h = await startHarness({ TEACHER_EMAILS: '' });
    harnesses.push(h);
    const dev = await h.devLogin('shared@example.com', 'Dev Name', 'student');

    h.google.payload = googlePayload({ sub: 'sub-link', email: 'shared@example.com', name: 'G Name' });
    const res = await h.req('POST', '/auth/google', { body: { idToken: 'fake' } });
    assert.equal(res.status, 200);
    assert.equal(res.body.user.id, dev.user.id, 'reuses the existing row instead of 500ing');
    assert.equal(res.body.user.name, 'G Name');
  });
});

describe('POST /auth/google without GOOGLE_CLIENT_ID', () => {
  it('returns 503 GOOGLE_NOT_CONFIGURED', async () => {
    const h = await startHarness({ GOOGLE_CLIENT_ID: '' });
    h.google.payload = googlePayload();
    const res = await h.req('POST', '/auth/google', { body: { idToken: 'fake' } });
    assert.equal(res.status, 503);
    assert.equal(res.body.error.code, 'GOOGLE_NOT_CONFIGURED');
    await h.close();
  });
});

describe('requireAuth / sessions', () => {
  let h: Harness;
  before(async () => {
    h = await startHarness();
  });
  after(async () => {
    await h.close();
  });

  it('401s with no Authorization header', async () => {
    const res = await h.req('GET', '/me');
    assert.equal(res.status, 401);
    assert.equal(res.body.error.code, 'UNAUTHORIZED');
  });

  it('401s with a malformed Authorization header', async () => {
    const res = await h.req('GET', '/me', { token: '' });
    assert.equal(res.status, 401);
    const raw = await fetch(`${h.baseUrl}/me`, { headers: { authorization: 'Token abc' } });
    assert.equal(raw.status, 401);
  });

  it('401s with an unknown token', async () => {
    const res = await h.req('GET', '/me', { token: 'not-a-real-token' });
    assert.equal(res.status, 401);
    assert.equal(res.body.error.code, 'UNAUTHORIZED');
  });

  it('401s with an expired token and drops the row', async () => {
    const { token } = await h.devLogin('expire@example.com', 'Expire', 'student');
    const ok = await h.req('GET', '/me', { token });
    assert.equal(ok.status, 200);

    h.db
      .prepare('UPDATE sessions SET expires_at = ? WHERE token_hash = ?')
      .run('2000-01-01T00:00:00.000Z', hashToken(token));

    const res = await h.req('GET', '/me', { token });
    assert.equal(res.status, 401);
    const left = h.db
      .prepare('SELECT COUNT(*) AS c FROM sessions WHERE token_hash = ?')
      .get(hashToken(token)) as { c: number };
    assert.equal(Number(left.c), 0, 'expired session row is deleted');
  });

  it('GET /me returns the caller', async () => {
    const { token, user } = await h.devLogin('me@example.com', 'Me User', 'student');
    const res = await h.req('GET', '/me', { token });
    assert.equal(res.status, 200);
    assert.deepEqual(res.body, {
      id: user.id,
      email: 'me@example.com',
      name: 'Me User',
      pictureUrl: null,
      role: 'student',
    });
  });

  it('logout returns 204 and kills the session', async () => {
    const { token } = await h.devLogin('bye@example.com', 'Bye', 'student');
    const out = await h.req('POST', '/auth/logout', { token });
    assert.equal(out.status, 204);
    assert.equal(out.body, null);
    const after = await h.req('GET', '/me', { token });
    assert.equal(after.status, 401);
  });

  it('logout without a token is 401', async () => {
    const res = await h.req('POST', '/auth/logout');
    assert.equal(res.status, 401);
  });
});

describe('error envelope', () => {
  let h: Harness;
  before(async () => {
    h = await startHarness();
  });
  after(async () => {
    await h.close();
  });

  it('unknown routes 404 in the contract shape', async () => {
    const res = await h.req('GET', '/does/not/exist');
    assert.equal(res.status, 404);
    assert.deepEqual(res.body, { error: { code: 'NOT_FOUND', message: 'Route not found' } });
    assert.match(res.headers.get('content-type') ?? '', /application\/json/);
  });

  it('unknown method on a known path also 404s in the contract shape', async () => {
    const res = await h.req('DELETE', '/health');
    assert.equal(res.status, 404);
    assert.equal(res.body.error.code, 'NOT_FOUND');
  });

  it('malformed JSON is a 400 VALIDATION, not a 500', async () => {
    const res = await h.req('POST', '/auth/dev', { rawBody: '{"email": ' });
    assert.equal(res.status, 400);
    assert.equal(res.body.error.code, 'VALIDATION');
  });

  it('a body over 64kb is rejected with 400 VALIDATION', async () => {
    const { token } = await h.devLogin('big@example.com', 'Big', 'teacher');
    const huge = 'x'.repeat(70 * 1024);
    const res = await h.req('POST', '/classes', { token, body: { name: huge } });
    assert.equal(res.status, 400);
    assert.equal(res.body.error.code, 'VALIDATION');
  });
});
