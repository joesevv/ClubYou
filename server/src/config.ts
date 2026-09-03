/** Environment -> typed config. Loaded once in src/index.ts and injected everywhere else. */

export interface Config {
  port: number;
  host: string;
  /** Google *Web* OAuth client ID. Empty string disables POST /auth/google (503). */
  googleClientId: string;
  /** Lower-cased, trimmed teacher emails from TEACHER_EMAILS. */
  teacherEmails: string[];
  /** Raw ALLOW_DEV_LOGIN === 'true'. */
  allowDevLogin: boolean;
  /** allowDevLogin AND nodeEnv !== 'production'. This is the flag routes actually use. */
  devLoginEnabled: boolean;
  dbPath: string;
  sessionTtlDays: number;
  nodeEnv: string;
}

export const API_VERSION = '1.0.0';

function intFromEnv(raw: string | undefined, fallback: number, label: string): number {
  if (raw === undefined || raw.trim() === '') return fallback;
  const n = Number(raw);
  if (!Number.isFinite(n) || !Number.isInteger(n)) {
    throw new Error(`Invalid ${label}: ${raw} (expected an integer)`);
  }
  return n;
}

export function loadConfig(env: NodeJS.ProcessEnv = process.env): Config {
  const nodeEnv = env.NODE_ENV?.trim() || 'development';
  const allowDevLogin = env.ALLOW_DEV_LOGIN === 'true';

  return {
    port: intFromEnv(env.PORT, 8080, 'PORT'),
    host: env.HOST?.trim() || '127.0.0.1',
    googleClientId: env.GOOGLE_CLIENT_ID?.trim() ?? '',
    teacherEmails: (env.TEACHER_EMAILS ?? '')
      .split(',')
      .map((e) => e.trim().toLowerCase())
      .filter((e) => e.length > 0),
    allowDevLogin,
    devLoginEnabled: allowDevLogin && nodeEnv !== 'production',
    dbPath: env.DB_PATH?.trim() || './data/classchat.db',
    sessionTtlDays: intFromEnv(env.SESSION_TTL_DAYS, 30, 'SESSION_TTL_DAYS'),
    nodeEnv,
  };
}

/** role = teacher iff the email is listed in TEACHER_EMAILS (case-insensitive, trimmed). */
export function roleForEmail(config: Config, email: string): 'teacher' | 'student' {
  return config.teacherEmails.includes(email.trim().toLowerCase()) ? 'teacher' : 'student';
}
