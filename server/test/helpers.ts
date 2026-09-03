/** Shared test harness: fresh :memory: DB + real HTTP/WS server on an ephemeral port. */
import type { AddressInfo } from 'node:net';
import { WebSocket } from 'ws';
import { type App, createApp } from '../src/app.ts';
import { type Config, loadConfig } from '../src/config.ts';
import { type Db, openDb } from '../src/db.ts';
import type { GooglePayload } from '../src/google.ts';

export interface ApiResponse<T = any> {
  status: number;
  body: T;
  headers: Headers;
}

export interface RequestOptions {
  token?: string;
  body?: unknown;
  /** Send this exact string as the body (bypasses JSON.stringify) for malformed-payload tests. */
  rawBody?: string;
  contentType?: string;
}

export interface GoogleStub {
  /** Payload the fake verifier returns. */
  payload: GooglePayload | null;
  /** When set, the fake verifier throws this instead. */
  error: Error | null;
}

export interface Harness {
  app: App;
  db: Db;
  config: Config;
  baseUrl: string;
  wsUrl: string;
  google: GoogleStub;
  req<T = any>(method: string, path: string, opts?: RequestOptions): Promise<ApiResponse<T>>;
  devLogin(
    email: string,
    name: string,
    role: 'teacher' | 'student',
  ): Promise<{ token: string; user: any }>;
  close(): Promise<void>;
}

const BASE_ENV: Record<string, string> = {
  PORT: '0',
  HOST: '127.0.0.1',
  GOOGLE_CLIENT_ID: 'test-client-id.apps.googleusercontent.com',
  TEACHER_EMAILS: 'teacher@example.com, Head.Teacher@Example.COM',
  ALLOW_DEV_LOGIN: 'true',
  DB_PATH: ':memory:',
  SESSION_TTL_DAYS: '30',
  NODE_ENV: 'test',
};

export async function startHarness(envOverrides: Record<string, string> = {}): Promise<Harness> {
  const config = loadConfig({ ...BASE_ENV, ...envOverrides });
  const db = openDb(config.dbPath);

  const google: GoogleStub = { payload: null, error: null };
  const app = createApp({
    db,
    config,
    verifyGoogleToken: async () => {
      if (google.error) throw google.error;
      if (!google.payload) throw new Error('no stubbed Google payload');
      return google.payload;
    },
  });

  await new Promise<void>((resolve) => {
    app.httpServer.listen(0, '127.0.0.1', () => resolve());
  });
  const { port } = app.httpServer.address() as AddressInfo;
  const baseUrl = `http://127.0.0.1:${port}`;

  async function req<T = any>(
    method: string,
    path: string,
    opts: RequestOptions = {},
  ): Promise<ApiResponse<T>> {
    const headers: Record<string, string> = {};
    if (opts.token) headers['authorization'] = `Bearer ${opts.token}`;
    let body: string | undefined;
    if (opts.rawBody !== undefined) {
      body = opts.rawBody;
      headers['content-type'] = opts.contentType ?? 'application/json';
    } else if (opts.body !== undefined) {
      body = JSON.stringify(opts.body);
      headers['content-type'] = opts.contentType ?? 'application/json';
    }
    const res = await fetch(`${baseUrl}${path}`, { method, headers, body });
    const text = await res.text();
    let parsed: unknown = null;
    if (text.length > 0) {
      try {
        parsed = JSON.parse(text);
      } catch {
        parsed = text;
      }
    }
    return { status: res.status, body: parsed as T, headers: res.headers };
  }

  async function devLogin(email: string, name: string, role: 'teacher' | 'student') {
    const res = await req('POST', '/auth/dev', { body: { email, name, role } });
    if (res.status !== 200) {
      throw new Error(`dev login failed: ${res.status} ${JSON.stringify(res.body)}`);
    }
    return res.body as { token: string; user: any };
  }

  return {
    app,
    db,
    config,
    baseUrl,
    wsUrl: `ws://127.0.0.1:${port}/ws`,
    google,
    req,
    devLogin,
    async close() {
      await app.close();
      db.close();
    },
  };
}

// ---------------------------------------------------------------------------
// WebSocket test client
// ---------------------------------------------------------------------------

export interface TestSocket {
  ws: WebSocket;
  send(frame: unknown): void;
  /** Next buffered/incoming frame, optionally filtered by `type`. */
  next(type?: string, timeoutMs?: number): Promise<any>;
  /** Resolves when the socket closes, with the close code. */
  closed(timeoutMs?: number): Promise<{ code: number; reason: string }>;
  close(): void;
}

export function openSocket(wsUrl: string, connect = true): Promise<TestSocket> {
  const ws = new WebSocket(wsUrl);
  const buffer: any[] = [];
  const waiters: { type?: string; resolve: (v: any) => void }[] = [];
  let closeInfo: { code: number; reason: string } | null = null;
  const closeWaiters: ((v: { code: number; reason: string }) => void)[] = [];

  ws.on('message', (raw) => {
    let frame: any;
    try {
      frame = JSON.parse(raw.toString());
    } catch {
      frame = { type: '__unparseable__', raw: raw.toString() };
    }
    const idx = waiters.findIndex((w) => w.type === undefined || w.type === frame.type);
    if (idx >= 0) {
      const [waiter] = waiters.splice(idx, 1);
      waiter!.resolve(frame);
    } else {
      buffer.push(frame);
    }
  });

  ws.on('close', (code, reason) => {
    closeInfo = { code, reason: reason.toString() };
    for (const resolve of closeWaiters.splice(0)) resolve(closeInfo);
  });

  const socket: TestSocket = {
    ws,
    send: (frame) => ws.send(JSON.stringify(frame)),
    next(type?: string, timeoutMs = 3000) {
      const idx = buffer.findIndex((f) => type === undefined || f.type === type);
      if (idx >= 0) return Promise.resolve(buffer.splice(idx, 1)[0]);
      return new Promise((resolve, reject) => {
        const timer = setTimeout(
          () => reject(new Error(`timed out waiting for frame ${type ?? '<any>'}`)),
          timeoutMs,
        );
        waiters.push({
          type,
          resolve: (v) => {
            clearTimeout(timer);
            resolve(v);
          },
        });
      });
    },
    closed(timeoutMs = 8000) {
      if (closeInfo) return Promise.resolve(closeInfo);
      return new Promise((resolve, reject) => {
        const timer = setTimeout(() => reject(new Error('timed out waiting for close')), timeoutMs);
        closeWaiters.push((v) => {
          clearTimeout(timer);
          resolve(v);
        });
      });
    },
    close: () => ws.close(),
  };

  if (!connect) return Promise.resolve(socket);
  return new Promise((resolve, reject) => {
    ws.once('open', () => resolve(socket));
    ws.once('error', reject);
  });
}

/** Opens a socket, authenticates it, and waits for the `ready` frame. */
export async function openAuthedSocket(wsUrl: string, token: string): Promise<TestSocket> {
  const socket = await openSocket(wsUrl);
  socket.send({ type: 'auth', token });
  await socket.next('ready');
  return socket;
}

export function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

export function googlePayload(over: Partial<GooglePayload> = {}): GooglePayload {
  return {
    sub: 'google-sub-1',
    email: 'teacher@example.com',
    emailVerified: true,
    name: 'Terry Teacher',
    picture: 'https://example.com/t.png',
    ...over,
  };
}
