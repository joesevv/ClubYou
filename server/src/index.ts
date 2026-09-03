/** Entry point: env -> config -> db -> app -> listen. */
import { createApp } from './app.ts';
import { loadConfig } from './config.ts';
import { openDb } from './db.ts';
import { createGoogleVerifier } from './google.ts';

const config = loadConfig();
const db = openDb(config.dbPath);
const verifyGoogleToken = createGoogleVerifier(config.googleClientId);
const app = createApp({ db, config, verifyGoogleToken });

app.httpServer.listen(config.port, config.host, () => {
  const shown = config.host === '0.0.0.0' ? '<your-lan-ip>' : config.host;
  console.log(`[classchat] listening on http://${shown}:${config.port}  (ws://${shown}:${config.port}/ws)`);
  console.log(`[classchat] db=${config.dbPath}  env=${config.nodeEnv}`);
  console.log(
    `[classchat] dev login ${config.devLoginEnabled ? 'ENABLED (POST /auth/dev is open — do not expose this server)' : 'disabled'}`,
  );
  console.log(
    `[classchat] google login ${config.googleClientId ? 'configured' : 'DISABLED (GOOGLE_CLIENT_ID is empty)'}`,
  );
  console.log(
    `[classchat] teacher emails: ${config.teacherEmails.length ? config.teacherEmails.join(', ') : '(none)'}`,
  );
  if (config.host === '127.0.0.1') {
    console.log(
      '[classchat] Android emulator reaches this host at http://10.0.2.2:' +
        config.port +
        '; set HOST=0.0.0.0 for a physical phone on your LAN.',
    );
  }
});

async function shutdown(signal: string): Promise<void> {
  console.log(`[classchat] ${signal} received, shutting down`);
  await app.close();
  db.close();
  process.exit(0);
}

process.on('SIGINT', () => void shutdown('SIGINT'));
process.on('SIGTERM', () => void shutdown('SIGTERM'));
