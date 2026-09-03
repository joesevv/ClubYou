/** ApiError + the express error middleware that renders the contract's error body. */
import type { NextFunction, Request, Response } from 'express';

/** Error codes defined by ClassChat API contract v1. */
export type ErrorCode =
  | 'VALIDATION'
  | 'UNAUTHORIZED'
  | 'FORBIDDEN'
  | 'CHAT_REACT_ONLY'
  | 'NOT_FOUND'
  | 'INVALID_JOIN_CODE'
  | 'ALREADY_MEMBER'
  | 'RATE_LIMITED'
  | 'GOOGLE_NOT_CONFIGURED'
  | 'INTERNAL';

export class ApiError extends Error {
  readonly code: ErrorCode;
  readonly status: number;

  constructor(code: ErrorCode, status: number, message: string) {
    super(message);
    this.name = 'ApiError';
    this.code = code;
    this.status = status;
  }

  static validation(message = 'Invalid request'): ApiError {
    return new ApiError('VALIDATION', 400, message);
  }
  static unauthorized(message = 'Authentication required'): ApiError {
    return new ApiError('UNAUTHORIZED', 401, message);
  }
  static forbidden(message = 'Not allowed'): ApiError {
    return new ApiError('FORBIDDEN', 403, message);
  }
  static reactOnly(message = 'This class is in react-only mode'): ApiError {
    return new ApiError('CHAT_REACT_ONLY', 403, message);
  }
  static notFound(message = 'Not found'): ApiError {
    return new ApiError('NOT_FOUND', 404, message);
  }
  static invalidJoinCode(message = 'No class matches that join code'): ApiError {
    return new ApiError('INVALID_JOIN_CODE', 404, message);
  }
  static alreadyMember(message = 'Already a member of this class'): ApiError {
    return new ApiError('ALREADY_MEMBER', 409, message);
  }
  static rateLimited(message = 'Too many messages, slow down'): ApiError {
    return new ApiError('RATE_LIMITED', 429, message);
  }
  static googleNotConfigured(message = 'Google sign-in is not configured on this server'): ApiError {
    return new ApiError('GOOGLE_NOT_CONFIGURED', 503, message);
  }
}

/** Terminal 404 for unmatched routes — same body shape as every other error. */
export function notFoundHandler(_req: Request, _res: Response, next: NextFunction): void {
  next(ApiError.notFound('Route not found'));
}

interface BodyParserError extends Error {
  type?: string;
  status?: number;
}

export function errorHandler(
  err: unknown,
  _req: Request,
  res: Response,
  next: NextFunction,
): void {
  if (res.headersSent) {
    next(err);
    return;
  }

  if (err instanceof ApiError) {
    res.status(err.status).json({ error: { code: err.code, message: err.message } });
    return;
  }

  // body-parser failures (express.json): malformed JSON, body over the 64kb limit.
  const bp = err as BodyParserError;
  if (bp && typeof bp === 'object' && typeof bp.type === 'string') {
    if (bp.type === 'entity.too.large') {
      res
        .status(400)
        .json({ error: { code: 'VALIDATION', message: 'Request body exceeds the 64kb limit' } });
      return;
    }
    if (bp.type === 'entity.parse.failed' || bp.type === 'encoding.unsupported') {
      res.status(400).json({ error: { code: 'VALIDATION', message: 'Malformed JSON body' } });
      return;
    }
  }

  console.error('[classchat] unhandled error:', err);
  res.status(500).json({ error: { code: 'INTERNAL', message: 'Internal error' } });
}
