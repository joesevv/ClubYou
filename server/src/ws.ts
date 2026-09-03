/**
 * WebSocket hub at /ws.
 *
 * Protocol: the client MUST send {"type":"auth","token":"..."} as its FIRST frame within 5s,
 * otherwise the socket is closed with code 4001. The token never appears in the URL, so it
 * never lands in proxy/access logs.
 */
import type { IncomingMessage, Server as HttpServer } from 'node:http';
import type { Duplex } from 'node:stream';
import { WebSocket, WebSocketServer } from 'ws';
import type { Auth } from './auth.ts';
import type { Db } from './db.ts';
import { isMember } from './access.ts';

const AUTH_TIMEOUT_MS = 5_000;
const HEARTBEAT_MS = 30_000;
const CLOSE_AUTH_FAILED = 4001;

export type Broadcast = (classId: string, payload: Record<string, unknown>) => void;

export interface Hub {
  wss: WebSocketServer;
  broadcast: Broadcast;
  attach(server: HttpServer): void;
  close(): void;
  /** Sockets currently connected (authenticated or not). Used by tests. */
  size(): number;
}

interface SocketState {
  userId: string | null;
  subs: Set<string>;
  alive: boolean;
  authTimer: NodeJS.Timeout;
}

export function createHub(db: Db, auth: Auth): Hub {
  const wss = new WebSocketServer({ noServer: true });
  const states = new Map<WebSocket, SocketState>();

  function send(ws: WebSocket, payload: Record<string, unknown>): void {
    if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(payload));
  }

  function sendError(ws: WebSocket, code: string, message?: string): void {
    send(ws, message ? { type: 'error', code, message } : { type: 'error', code });
  }

  wss.on('connection', (ws: WebSocket) => {
    const state: SocketState = {
      userId: null,
      subs: new Set(),
      alive: true,
      authTimer: setTimeout(() => {
        if (!state.userId) ws.close(CLOSE_AUTH_FAILED, 'auth timeout');
      }, AUTH_TIMEOUT_MS),
    };
    states.set(ws, state);

    ws.on('pong', () => {
      state.alive = true;
    });

    ws.on('message', (raw) => {
      let frame: unknown;
      try {
        frame = JSON.parse(raw.toString());
      } catch {
        sendError(ws, 'BAD_REQUEST', 'Frame is not valid JSON');
        return;
      }
      if (typeof frame !== 'object' || frame === null) {
        sendError(ws, 'BAD_REQUEST', 'Frame must be a JSON object');
        return;
      }
      const msg = frame as Record<string, unknown>;
      const type = msg['type'];

      if (state.userId === null) {
        // Auth MUST be the first frame.
        if (type !== 'auth' || typeof msg['token'] !== 'string') {
          sendError(ws, 'UNAUTHORIZED', 'First frame must be {"type":"auth","token":"..."}');
          ws.close(CLOSE_AUTH_FAILED, 'auth required');
          return;
        }
        const ctx = auth.lookupSession(msg['token']);
        if (!ctx) {
          sendError(ws, 'UNAUTHORIZED', 'Invalid or expired session');
          ws.close(CLOSE_AUTH_FAILED, 'auth failed');
          return;
        }
        clearTimeout(state.authTimer);
        state.userId = ctx.user.id;
        send(ws, { type: 'ready', userId: ctx.user.id });
        return;
      }

      switch (type) {
        case 'auth':
          // Already authenticated; re-auth is not part of the protocol.
          sendError(ws, 'BAD_REQUEST', 'Already authenticated');
          return;
        case 'subscribe': {
          const classId = msg['classId'];
          if (typeof classId !== 'string' || classId.length === 0) {
            sendError(ws, 'BAD_REQUEST', 'subscribe requires a classId string');
            return;
          }
          if (!isMember(db, classId, state.userId)) {
            sendError(ws, 'FORBIDDEN', 'Not a member of this class');
            return;
          }
          state.subs.add(classId);
          send(ws, { type: 'subscribed', classId });
          return;
        }
        case 'unsubscribe': {
          const classId = msg['classId'];
          if (typeof classId !== 'string' || classId.length === 0) {
            sendError(ws, 'BAD_REQUEST', 'unsubscribe requires a classId string');
            return;
          }
          state.subs.delete(classId);
          return;
        }
        case 'ping':
          send(ws, { type: 'pong' });
          return;
        default:
          sendError(ws, 'BAD_REQUEST', 'Unknown frame type');
      }
    });

    ws.on('close', () => {
      clearTimeout(state.authTimer);
      states.delete(ws);
    });

    ws.on('error', () => {
      clearTimeout(state.authTimer);
      states.delete(ws);
    });
  });

  const heartbeat = setInterval(() => {
    for (const [ws, state] of states) {
      if (!state.alive) {
        ws.terminate();
        states.delete(ws);
        continue;
      }
      state.alive = false;
      ws.ping();
    }
  }, HEARTBEAT_MS);

  function broadcast(classId: string, payload: Record<string, unknown>): void {
    const data = JSON.stringify(payload);
    for (const [ws, state] of states) {
      if (state.userId && state.subs.has(classId) && ws.readyState === WebSocket.OPEN) {
        ws.send(data);
      }
    }
  }

  function onUpgrade(req: IncomingMessage, socket: Duplex, head: Buffer): void {
    let pathname: string;
    try {
      pathname = new URL(req.url ?? '/', 'http://localhost').pathname;
    } catch {
      socket.destroy();
      return;
    }
    if (pathname !== '/ws') {
      socket.destroy();
      return;
    }
    wss.handleUpgrade(req, socket, head, (ws) => {
      wss.emit('connection', ws, req);
    });
  }

  return {
    wss,
    broadcast,
    attach(server: HttpServer) {
      server.on('upgrade', onUpgrade);
    },
    close() {
      clearInterval(heartbeat);
      for (const [ws, state] of states) {
        clearTimeout(state.authTimer);
        ws.terminate();
      }
      states.clear();
      wss.close();
    },
    size: () => states.size,
  };
}
