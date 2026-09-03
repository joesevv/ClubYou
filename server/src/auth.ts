/**
 * Sessions: opaque bearer tokens (32 random bytes, base64url). Only the sha256 hex of the
 * token is stored, so a database leak cannot be replayed as a login.
 */
import { createHash, randomBytes } from 'node:crypto';
import type { NextFunction, Request, Response } from 'express';
import type { Config } from './config.ts';
import { type Db, nowIso, one, run } from './db.ts';
import { ApiError } from './errors.ts';

export interface UserRow {
  id: string;
  google_sub: string | null;
  email: string;
  name: string;
  picture_url: string | null;
  role: 'teacher' | 'student';
  created_at: string;
  last_login_at: string;
}

const PURGE_INTERVAL_MS = 60_000;

export interface AuthContext {
  user: UserRow;
  tokenHash: string;
}

export interface Auth {
  /** Returns the raw token to hand to the client; only its hash is persisted. */
  issueSession(userId: string): string;
  lookupSession(token: string): AuthContext | null;
  revokeSession(tokenHash: string): void;
  requireAuth(req: Request, res: Response, next: NextFunction): void;
}

export function hashToken(token: string): string {
  return createHash('sha256').update(token).digest('hex');
}

/** Pulls the token out of `Authorization: Bearer <token>`; null when absent/malformed. */
export function bearerToken(header: string | undefined): string | null {
  if (!header) return null;
  const match = /^Bearer\s+(\S+)$/i.exec(header.trim());
  return match?.[1] ?? null;
}

export function createAuth(db: Db, config: Config): Auth {
  let lastPurgeAt = 0;

  /** Expired sessions are dropped lazily, at most once a minute. */
  function purgeExpired(now: number): void {
    if (now - lastPurgeAt < PURGE_INTERVAL_MS) return;
    lastPurgeAt = now;
    run(db, 'DELETE FROM sessions WHERE expires_at < ?', new Date(now).toISOString());
  }

  function issueSession(userId: string): string {
    const token = randomBytes(32).toString('base64url');
    const createdAt = nowIso();
    const expiresAt = new Date(
      Date.now() + config.sessionTtlDays * 24 * 60 * 60 * 1000,
    ).toISOString();
    run(
      db,
      `INSERT INTO sessions (token_hash, user_id, created_at, expires_at, last_seen_at)
       VALUES (?, ?, ?, ?, ?)`,
      hashToken(token),
      userId,
      createdAt,
      expiresAt,
      createdAt,
    );
    return token;
  }

  function lookupSession(token: string): AuthContext | null {
    const now = Date.now();
    purgeExpired(now);

    const tokenHash = hashToken(token);
    const row = one<{ expires_at: string } & UserRow>(
      db,
      `SELECT s.expires_at AS expires_at, u.*
         FROM sessions s JOIN users u ON u.id = s.user_id
        WHERE s.token_hash = ?`,
      tokenHash,
    );
    if (!row) return null;

    const nowStr = new Date(now).toISOString();
    if (row.expires_at < nowStr) {
      run(db, 'DELETE FROM sessions WHERE token_hash = ?', tokenHash);
      return null;
    }
    run(db, 'UPDATE sessions SET last_seen_at = ? WHERE token_hash = ?', nowStr, tokenHash);

    const { expires_at: _expiresAt, ...user } = row;
    return { user: user as UserRow, tokenHash };
  }

  function revokeSession(tokenHash: string): void {
    run(db, 'DELETE FROM sessions WHERE token_hash = ?', tokenHash);
  }

  function requireAuth(req: Request, _res: Response, next: NextFunction): void {
    const token = bearerToken(req.header('authorization'));
    if (!token) {
      next(ApiError.unauthorized('Missing bearer token'));
      return;
    }
    const ctx = lookupSession(token);
    if (!ctx) {
      next(ApiError.unauthorized('Invalid or expired session'));
      return;
    }
    req.auth = ctx;
    next();
  }

  return { issueSession, lookupSession, revokeSession, requireAuth };
}

/** Narrows req.auth for handlers mounted behind requireAuth. */
export function authed(req: Request): AuthContext {
  if (!req.auth) throw ApiError.unauthorized();
  return req.auth;
}
