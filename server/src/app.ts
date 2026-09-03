/** Wires config + db + injected Google verifier into an HTTP server with a WebSocket hub. */
import { createServer, type Server as HttpServer } from 'node:http';
import express from 'express';
import type { WebSocketServer } from 'ws';
import { createAuth } from './auth.ts';
import { API_VERSION, type Config } from './config.ts';
import type { Db } from './db.ts';
import type { RouteDeps } from './deps.ts';
import { errorHandler, notFoundHandler } from './errors.ts';
import type { VerifyGoogleToken } from './google.ts';
import { createRateLimiter } from './ratelimit.ts';
import { createAuthRouter } from './routes/auth.ts';
import { createClassesRouter } from './routes/classes.ts';
import { createMessagesRouter } from './routes/messages.ts';
import { createHub } from './ws.ts';

export const POST_RATE_LIMIT = 30;
export const POST_RATE_WINDOW_MS = 60_000;

export interface AppDeps {
  db: Db;
  config: Config;
  /** Injected so tests can fake Google without network access. */
  verifyGoogleToken: VerifyGoogleToken;
}

export interface App {
  httpServer: HttpServer;
  wss: WebSocketServer;
  /** Stops the WS hub and the HTTP server. Does NOT close the db (the caller owns it). */
  close(): Promise<void>;
}

export function createApp(deps: AppDeps): App {
  const { db, config, verifyGoogleToken } = deps;

  const auth = createAuth(db, config);
  const hub = createHub(db, auth);
  const postLimiter = createRateLimiter(POST_RATE_LIMIT, POST_RATE_WINDOW_MS);

  const routeDeps: RouteDeps = {
    db,
    config,
    auth,
    broadcast: hub.broadcast,
    verifyGoogleToken,
    postLimiter,
  };

  const app = express();
  app.disable('x-powered-by');
  app.use(express.json({ limit: '64kb' }));

  app.get('/health', (_req, res) => {
    res.status(200).json({ ok: true, devLogin: config.devLoginEnabled, version: API_VERSION });
  });

  app.use(createAuthRouter(routeDeps));
  app.use(createClassesRouter(routeDeps));
  app.use(createMessagesRouter(routeDeps));

  app.use(notFoundHandler);
  app.use(errorHandler);

  const httpServer = createServer(app);
  // Node closes an idle keep-alive socket after 5 s by default, but Dart's
  // HttpClient (the Flutter app) holds pooled connections for 15 s and reuses
  // them without retrying. A request written into a socket the server is
  // closing dies as "Connection closed before full header was received", which
  // the app can only report as "Can't reach the ClassChat server". Outliving
  // the client's idle timeout means the CLIENT always drops first, so that race
  // cannot happen. headersTimeout (60 s) still has to exceed this.
  httpServer.keepAliveTimeout = 30_000;
  hub.attach(httpServer);

  return {
    httpServer,
    wss: hub.wss,
    async close(): Promise<void> {
      hub.close();
      await new Promise<void>((resolve) => {
        httpServer.close(() => resolve());
        httpServer.closeAllConnections();
      });
    },
  };
}
