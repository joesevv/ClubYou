/** zod -> ApiError('VALIDATION') adapter, so every bad body renders the same contract shape. */
import type { Request } from 'express';
import type { ZodType } from 'zod';
import { ApiError } from './errors.ts';

/** @types/express widens req.params to string | string[] | undefined; narrow it once, here. */
export function routeParam(req: Request, name: string): string {
  const value = (req.params as Record<string, unknown>)[name];
  if (typeof value !== 'string' || value.length === 0) throw ApiError.notFound('Route not found');
  return value;
}

export function parseOrThrow<T>(schema: ZodType<T>, value: unknown): T {
  const result = schema.safeParse(value);
  if (result.success) return result.data;
  const detail = result.error.issues
    .map((issue) => {
      const path = issue.path.map(String).join('.');
      return path ? `${path}: ${issue.message}` : issue.message;
    })
    .join('; ');
  throw ApiError.validation(detail || 'Invalid request');
}
