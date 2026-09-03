/** SQLite (built-in node:sqlite) open + schema bootstrap, plus small typed query helpers. */
import { DatabaseSync, type StatementSync } from 'node:sqlite';
import { mkdirSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';

export type Db = DatabaseSync;

/**
 * Opens (and creates, with its parent directory) the SQLite database and applies schema.sql.
 * NOTE: journal_mode=WAL silently reports "memory" for :memory: databases — that is expected.
 */
export function openDb(dbPath: string): Db {
  if (dbPath !== ':memory:') {
    mkdirSync(dirname(dbPath), { recursive: true });
  }
  const db = new DatabaseSync(dbPath);
  db.exec('PRAGMA journal_mode = WAL;');
  db.exec('PRAGMA foreign_keys = ON;');
  const schema = readFileSync(join(import.meta.dirname, 'schema.sql'), 'utf8');
  db.exec(schema);
  return db;
}

/** Values node:sqlite is willing to bind. Booleans and undefined throw, so they are excluded. */
export type SqlParam = string | number | bigint | null | Uint8Array;

export function one<T>(db: Db, sql: string, ...params: SqlParam[]): T | undefined {
  const stmt: StatementSync = db.prepare(sql);
  return stmt.get(...params) as T | undefined;
}

export function many<T>(db: Db, sql: string, ...params: SqlParam[]): T[] {
  const stmt: StatementSync = db.prepare(sql);
  return stmt.all(...params) as T[];
}

export function run(db: Db, sql: string, ...params: SqlParam[]): { changes: number } {
  const stmt: StatementSync = db.prepare(sql);
  const info = stmt.run(...params);
  return { changes: Number(info.changes) };
}

/** `?,?,?` placeholder list for an IN (...) clause. */
export function placeholders(n: number): string {
  return new Array(n).fill('?').join(',');
}

/** The one and only timestamp format on the wire and in the DB: ISO-8601 UTC. */
export function nowIso(): string {
  return new Date().toISOString();
}

let lastIssuedMs = 0;

/**
 * Strictly increasing ISO-8601 UTC timestamp, per process.
 *
 * `GET /classes/:id/messages?before=<ISO>` filters on a strict `created_at <` comparison, so two
 * messages sharing a millisecond straddling a page boundary would silently drop one. Messages
 * therefore take their created_at from here: max(now, lastIssued + 1ms). Under any realistic load
 * (posting is capped at 30/min/user) this is identical to the wall clock; only a burst of more
 * than 1000 messages inside one millisecond could push it measurably ahead, and it resets to the
 * wall clock on restart. Used for messages.created_at ONLY — every other timestamp uses nowIso().
 */
export function monotonicNowIso(): string {
  const ms = Math.max(Date.now(), lastIssuedMs + 1);
  lastIssuedMs = ms;
  return new Date(ms).toISOString();
}
