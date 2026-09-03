/** In-memory sliding-window rate limiter. Per-process only (fine for a single-instance server). */

export interface RateLimiter {
  /** Records a hit and returns false when the caller is over the limit. */
  hit(key: string): boolean;
  reset(key?: string): void;
}

export function createRateLimiter(limit: number, windowMs: number): RateLimiter {
  const hits = new Map<string, number[]>();

  function hit(key: string): boolean {
    const now = Date.now();
    const cutoff = now - windowMs;
    const recent = (hits.get(key) ?? []).filter((t) => t > cutoff);
    if (recent.length >= limit) {
      hits.set(key, recent);
      return false;
    }
    recent.push(now);
    hits.set(key, recent);
    return true;
  }

  function reset(key?: string): void {
    if (key === undefined) hits.clear();
    else hits.delete(key);
  }

  return { hit, reset };
}
