/** Real Google ID-token verifier. Injected into createApp so tests can swap in a fake. */
import { OAuth2Client } from 'google-auth-library';

export interface GooglePayload {
  sub: string;
  email: string;
  emailVerified: boolean;
  name: string;
  picture: string | null;
}

export type VerifyGoogleToken = (idToken: string) => Promise<GooglePayload>;

/**
 * Verifies the ID token against the configured *Web* client ID.
 * Throws on any failure; the route turns that into 401 UNAUTHORIZED.
 */
export function createGoogleVerifier(clientId: string): VerifyGoogleToken {
  const client = new OAuth2Client(clientId);
  return async (idToken: string): Promise<GooglePayload> => {
    const ticket = await client.verifyIdToken({ idToken, audience: clientId });
    const payload = ticket.getPayload();
    if (!payload) throw new Error('Google ID token has no payload');
    if (!payload.email) throw new Error('Google ID token has no email');
    return {
      sub: payload.sub,
      email: payload.email,
      emailVerified: payload.email_verified === true,
      name: payload.name ?? payload.email,
      picture: payload.picture ?? null,
    };
  };
}
