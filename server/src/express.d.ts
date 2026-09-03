import type { UserRow } from './auth.ts';

declare global {
  namespace Express {
    interface Request {
      /** Set by requireAuth. Absent on public routes. */
      auth?: { user: UserRow; tokenHash: string };
    }
  }
}

export {};
