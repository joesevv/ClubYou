/** Message routes: list/post under a class, plus delete and vote by message id. */
import { randomUUID } from 'node:crypto';
import { Router } from 'express';
import { z } from 'zod';
import { requireMembership } from '../access.ts';
import { authed } from '../auth.ts';
import { type Db, monotonicNowIso, nowIso, one, run } from '../db.ts';
import type { RouteDeps } from '../deps.ts';
import { buildMessageDto, buildMessagePage } from '../dto.ts';
import { ApiError } from '../errors.ts';
import { parseOrThrow, routeParam } from '../validate.ts';

const DEFAULT_LIMIT = 50;
const MAX_LIMIT = 100;

const listQuerySchema = z.object({
  limit: z
    .string()
    .optional()
    .transform((v) => (v === undefined || v === '' ? DEFAULT_LIMIT : Number(v)))
    .refine(
      (n) => Number.isInteger(n) && n >= 1 && n <= MAX_LIMIT,
      `limit must be an integer between 1 and ${MAX_LIMIT}`,
    ),
  before: z
    .string()
    .optional()
    .refine(
      (v) => v === undefined || !Number.isNaN(Date.parse(v)),
      'before must be an ISO-8601 timestamp',
    ),
});

const postSchema = z.object({
  body: z.string().trim().min(1, 'must be 1-2000 characters').max(2000, 'must be 1-2000 characters'),
  parentId: z.string().min(1).nullable().optional(),
  kind: z.union([z.literal('message'), z.literal('announcement')]).optional(),
});

const voteSchema = z.object({
  value: z.union([z.literal(-1), z.literal(0), z.literal(1)]),
});

interface MessageLookupRow {
  id: string;
  class_id: string;
  author_id: string;
  deleted_at: string | null;
}

function tallyFor(db: Db, messageId: string, userId: string) {
  const agg = one<{ up: number; down: number }>(
    db,
    `SELECT SUM(CASE WHEN value = 1 THEN 1 ELSE 0 END) AS up,
            SUM(CASE WHEN value = -1 THEN 1 ELSE 0 END) AS down
       FROM votes WHERE message_id = ?`,
    messageId,
  );
  const mine = one<{ value: number }>(
    db,
    'SELECT value FROM votes WHERE message_id = ? AND user_id = ?',
    messageId,
    userId,
  );
  const upvotes = Number(agg?.up ?? 0);
  const downvotes = Number(agg?.down ?? 0);
  return { upvotes, downvotes, score: upvotes - downvotes, myVote: Number(mine?.value ?? 0) };
}

export function createMessagesRouter(deps: RouteDeps): Router {
  const { db, broadcast, auth, postLimiter } = deps;
  const router = Router();
  const guard = auth.requireAuth;

  router.get('/classes/:id/messages', guard, (req, res) => {
    const { user } = authed(req);
    const classId = routeParam(req, 'id');
    requireMembership(db, classId, user.id);

    const query = parseOrThrow(listQuerySchema, {
      limit: typeof req.query['limit'] === 'string' ? req.query['limit'] : undefined,
      before: typeof req.query['before'] === 'string' ? req.query['before'] : undefined,
    });

    // Normalise `before` to the exact format stored in the DB so string comparison is valid.
    const before = query.before ? new Date(query.before).toISOString() : undefined;
    const page = buildMessagePage(db, classId, user.id, {
      limit: query.limit,
      ...(before ? { before } : {}),
    });
    res.status(200).json(page);
  });

  router.post('/classes/:id/messages', guard, (req, res) => {
    const { user } = authed(req);
    const classId = routeParam(req, 'id');

    // Contract order: membership -> rate limit -> announcement rules -> react_only -> parent.
    const access = requireMembership(db, classId, user.id);

    if (!postLimiter.hit(user.id)) {
      throw ApiError.rateLimited('Too many messages, wait a moment');
    }

    const body = parseOrThrow(postSchema, req.body);
    const kind = body.kind ?? 'message';
    const parentId = body.parentId ?? null;

    if (kind === 'announcement') {
      if (access.roleInClass !== 'teacher') {
        throw ApiError.forbidden('Only a teacher of this class can post announcements');
      }
      if (parentId !== null) {
        throw ApiError.validation('an announcement cannot be a reply');
      }
    }

    if (access.chatMode === 'react_only' && access.roleInClass === 'student') {
      throw ApiError.reactOnly('This class is in react-only mode');
    }

    if (parentId !== null) {
      const parent = one<{ one: number }>(
        db,
        `SELECT 1 AS one FROM messages
          WHERE id = ? AND class_id = ? AND parent_id IS NULL AND deleted_at IS NULL`,
        parentId,
        classId,
      );
      if (!parent) {
        throw ApiError.validation('parentId must reference a top-level message in this class');
      }
    }

    const id = randomUUID();
    run(
      db,
      `INSERT INTO messages (id, class_id, author_id, parent_id, kind, body, created_at, deleted_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, NULL)`,
      id,
      classId,
      user.id,
      parentId,
      kind,
      body.body,
      // Strictly increasing: `before` paging is a strict `<` on this value.
      monotonicNowIso(),
    );

    const isTopLevel = parentId === null;
    const dto = buildMessageDto(db, id, user.id, isTopLevel);
    if (!dto) throw new Error('message vanished after insert');

    // Broadcasts always carry myVote 0 (they are one frame shared by every subscriber).
    const broadcastDto = buildMessageDto(db, id, null, isTopLevel);
    broadcast(classId, { type: 'message.created', classId, message: broadcastDto });

    res.status(201).json(dto);
  });

  router.delete('/messages/:id', guard, (req, res) => {
    const { user } = authed(req);
    const messageId = routeParam(req, 'id');

    const msg = one<MessageLookupRow>(
      db,
      'SELECT id, class_id, author_id, deleted_at FROM messages WHERE id = ?',
      messageId,
    );
    if (!msg) throw ApiError.notFound('Message not found');

    // 404 (not 403) for non-members: never confirm that the message exists.
    const access = requireMembership(db, msg.class_id, user.id);
    if (msg.author_id !== user.id && access.roleInClass !== 'teacher') {
      throw ApiError.forbidden('Only the author or a teacher of this class can delete a message');
    }

    run(
      db,
      "UPDATE messages SET body = '', deleted_at = ? WHERE id = ?",
      msg.deleted_at ?? nowIso(),
      messageId,
    );
    broadcast(msg.class_id, {
      type: 'message.deleted',
      classId: msg.class_id,
      messageId,
    });
    res.status(204).end();
  });

  router.put('/messages/:id/vote', guard, (req, res) => {
    const { user } = authed(req);
    const messageId = routeParam(req, 'id');
    const { value } = parseOrThrow(voteSchema, req.body);

    const msg = one<MessageLookupRow>(
      db,
      'SELECT id, class_id, author_id, deleted_at FROM messages WHERE id = ?',
      messageId,
    );
    if (!msg) throw ApiError.notFound('Message not found');
    requireMembership(db, msg.class_id, user.id);
    if (msg.deleted_at) throw ApiError.validation('cannot vote on a deleted message');

    if (value === 0) {
      run(db, 'DELETE FROM votes WHERE message_id = ? AND user_id = ?', messageId, user.id);
    } else {
      run(
        db,
        `INSERT INTO votes (message_id, user_id, value, created_at) VALUES (?, ?, ?, ?)
         ON CONFLICT(message_id, user_id)
         DO UPDATE SET value = excluded.value, created_at = excluded.created_at`,
        messageId,
        user.id,
        value,
        nowIso(),
      );
    }

    const tally = tallyFor(db, messageId, user.id);
    broadcast(msg.class_id, {
      type: 'vote.updated',
      classId: msg.class_id,
      messageId,
      upvotes: tally.upvotes,
      downvotes: tally.downvotes,
      score: tally.score,
    });
    res.status(200).json({ messageId, ...tally });
  });

  return router;
}
