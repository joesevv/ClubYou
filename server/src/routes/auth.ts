/** POST /auth/google, POST /auth/dev, POST /auth/logout, GET /me */
import { randomUUID } from 'node:crypto';
import { Router } from 'express';
import { z } from 'zod';
import { authed, type UserRow } from '../auth.ts';
import { roleForEmail } from '../config.ts';
import { type Db, nowIso, one, run } from '../db.ts';
import type { RouteDeps } from '../deps.ts';
import { toUserDto } from '../dto.ts';
import { ApiError } from '../errors.ts';
import { parseOrThrow } from '../validate.ts';

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

const googleSchema = z.object({
  idToken: z.string().min(1, 'idToken is required'),
});

const devSchema = z.object({
  email: z
    .string()
    .trim()
    .min(3)
    .max(200)
    .refine((v) => EMAIL_RE.test(v), 'must be a valid email address'),
  name: z.string().trim().min(1).max(80),
  role: z.union([z.literal('teacher'), z.literal('student')]),
});

function getUser(db: Db, id: string): UserRow {
  const row = one<UserRow>(db, 'SELECT * FROM users WHERE id = ?', id);
  if (!row) throw new Error(`user ${id} vanished`);
  return row;
}

export function createAuthRouter(deps: RouteDeps): Router {
  const { db, config, auth, verifyGoogleToken } = deps;
  const router = Router();

  router.post('/auth/google', async (req, res) => {
    const { idToken } = parseOrThrow(googleSchema, req.body);
    if (config.googleClientId === '') throw ApiError.googleNotConfigured();

    let payload;
    try {
      payload = await verifyGoogleToken(idToken);
    } catch {
      throw ApiError.unauthorized('Google ID token could not be verified');
    }
    if (!payload.emailVerified) {
      throw ApiError.unauthorized('Google account email is not verified');
    }
    if (!payload.email) {
      throw ApiError.unauthorized('Google ID token has no email');
    }

    const email = payload.email.trim().toLowerCase();
    const role = roleForEmail(config, email);
    const now = nowIso();
    const name = payload.name?.trim() || email;

    // Match on google_sub first; fall back to email so a pre-existing dev-login account
    // (google_sub NULL) gets linked instead of blowing up the UNIQUE(email) constraint.
    const existing =
      one<UserRow>(db, 'SELECT * FROM users WHERE google_sub = ?', payload.sub) ??
      one<UserRow>(db, 'SELECT * FROM users WHERE email = ?', email);

    let userId: string;
    if (existing) {
      userId = existing.id;
      run(
        db,
        `UPDATE users SET google_sub = ?, email = ?, name = ?, picture_url = ?, role = ?,
                          last_login_at = ?
          WHERE id = ?`,
        payload.sub,
        email,
        name,
        payload.picture ?? null,
        role,
        now,
        userId,
      );
    } else {
      userId = randomUUID();
      run(
        db,
        `INSERT INTO users (id, google_sub, email, name, picture_url, role, created_at, last_login_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
        userId,
        payload.sub,
        email,
        name,
        payload.picture ?? null,
        role,
        now,
        now,
      );
    }

    const token = auth.issueSession(userId);
    res.status(200).json({ token, user: toUserDto(getUser(db, userId)) });
  });

  router.post('/auth/dev', (req, res) => {
    // 404 (not 403) so a production deployment does not advertise that this route exists.
    if (!config.devLoginEnabled) throw ApiError.notFound('Route not found');

    const body = parseOrThrow(devSchema, req.body);
    const email = body.email.toLowerCase();
    const now = nowIso();

    const existing = one<UserRow>(db, 'SELECT * FROM users WHERE email = ?', email);
    let userId: string;
    if (existing) {
      userId = existing.id;
      run(
        db,
        'UPDATE users SET name = ?, role = ?, last_login_at = ? WHERE id = ?',
        body.name,
        body.role,
        now,
        userId,
      );
    } else {
      userId = randomUUID();
      run(
        db,
        `INSERT INTO users (id, google_sub, email, name, picture_url, role, created_at, last_login_at)
         VALUES (?, NULL, ?, ?, NULL, ?, ?, ?)`,
        userId,
        email,
        body.name,
        body.role,
        now,
        now,
      );
    }

    const token = auth.issueSession(userId);
    res.status(200).json({ token, user: toUserDto(getUser(db, userId)) });
  });

  router.post('/auth/logout', auth.requireAuth, (req, res) => {
    auth.revokeSession(authed(req).tokenHash);
    res.status(204).end();
  });

  router.get('/me', auth.requireAuth, (req, res) => {
    res.status(200).json(toUserDto(authed(req).user));
  });

  return router;
}
