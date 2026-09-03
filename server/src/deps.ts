/** Shared dependency bundle handed to every router (keeps routers free of module-level state). */
import type { Auth } from './auth.ts';
import type { Config } from './config.ts';
import type { Db } from './db.ts';
import type { VerifyGoogleToken } from './google.ts';
import type { RateLimiter } from './ratelimit.ts';
import type { Broadcast } from './ws.ts';

export interface RouteDeps {
  db: Db;
  config: Config;
  auth: Auth;
  broadcast: Broadcast;
  verifyGoogleToken: VerifyGoogleToken;
  postLimiter: RateLimiter;
}
