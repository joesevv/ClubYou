/** /classes routes: list, create, join, read, patch, rotate join code, members. */
import { randomInt, randomUUID } from 'node:crypto';
import { Router } from 'express';
import { z } from 'zod';
import { requireClassTeacher, requireMembership } from '../access.ts';
import { authed } from '../auth.ts';
import { type Db, many, nowIso, one, run } from '../db.ts';
import type { RouteDeps } from '../deps.ts';
import { buildClassDto, buildMemberDto, buildMemberDtos, type ClassDto } from '../dto.ts';
import { ApiError } from '../errors.ts';
import { parseOrThrow, routeParam } from '../validate.ts';

/** Ambiguous characters (I, O, 0, 1) are deliberately absent — codes get read off a screen. */
const JOIN_CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const JOIN_CODE_LENGTH = 8;

export const CLASS_COLORS = [
  '#1E88E5',
  '#43A047',
  '#FB8C00',
  '#8E24AA',
  '#E53935',
  '#00897B',
  '#3949AB',
  '#6D4C41',
] as const;

const HEX_COLOR = /^#[0-9A-Fa-f]{6}$/;

const createSchema = z.object({
  name: z.string().trim().min(1, 'must be 1-80 characters').max(80, 'must be 1-80 characters'),
  section: z.string().trim().max(40).optional(),
  description: z.string().trim().max(500).optional(),
  color: z.string().trim().regex(HEX_COLOR, 'must look like #RRGGBB').optional(),
});

const joinSchema = z.object({
  code: z.string().trim().min(1, 'code is required').max(200),
});

const patchSchema = z
  .object({
    chatMode: z.union([z.literal('open'), z.literal('react_only')]).optional(),
    name: z.string().trim().min(1).max(80).optional(),
    section: z.string().trim().max(40).nullable().optional(),
    description: z.string().trim().max(500).nullable().optional(),
    color: z.string().trim().regex(HEX_COLOR, 'must look like #RRGGBB').optional(),
  })
  .refine((v) => Object.values(v).some((x) => x !== undefined), {
    message: 'at least one field must be provided',
  });

/** Stable djb2-ish hash so the same class name always lands on the same palette colour. */
export function colorForName(name: string): string {
  let hash = 5381;
  for (let i = 0; i < name.length; i++) {
    hash = ((hash << 5) + hash + name.charCodeAt(i)) >>> 0;
  }
  return CLASS_COLORS[hash % CLASS_COLORS.length] as string;
}

function generateJoinCode(): string {
  let code = '';
  for (let i = 0; i < JOIN_CODE_LENGTH; i++) {
    code += JOIN_CODE_ALPHABET.charAt(randomInt(JOIN_CODE_ALPHABET.length));
  }
  return code;
}

/** node:sqlite is synchronous, so check-then-insert cannot interleave with another request. */
function uniqueJoinCode(db: Db): string {
  for (let attempt = 0; attempt < 50; attempt++) {
    const code = generateJoinCode();
    const clash = one<{ one: number }>(
      db,
      'SELECT 1 AS one FROM classes WHERE join_code = ?',
      code,
    );
    if (!clash) return code;
  }
  throw new Error('could not generate a unique join code');
}

/** Accepts a bare code or the QR payload `classchat://join?code=XXXXXXXX`. */
export function normalizeJoinCode(raw: string): string {
  const trimmed = raw.trim();
  const qr = /^classchat:\/\/join\?code=([^&\s]+)/i.exec(trimmed);
  return (qr?.[1] ?? trimmed).trim().toUpperCase();
}

function classDtoOrThrow(db: Db, classId: string, viewerId: string | null): ClassDto {
  const dto = buildClassDto(db, classId, viewerId);
  if (!dto) throw ApiError.notFound('Class not found');
  return dto;
}

export function createClassesRouter(deps: RouteDeps): Router {
  const { db, broadcast, auth } = deps;
  const router = Router();
  const guard = auth.requireAuth;

  router.get('/classes', guard, (req, res) => {
    const { user } = authed(req);
    const rows = many<{ id: string }>(
      db,
      `SELECT c.id
         FROM classes c
         JOIN memberships m ON m.class_id = c.id AND m.user_id = ?
        ORDER BY c.created_at DESC, c.rowid DESC`,
      user.id,
    );
    res.status(200).json({ classes: rows.map((r) => classDtoOrThrow(db, r.id, user.id)) });
  });

  router.post('/classes', guard, (req, res) => {
    const { user } = authed(req);
    // Class creation is the ONLY check against the global users.role.
    if (user.role !== 'teacher') {
      throw ApiError.forbidden('Only teachers can create classes');
    }
    const body = parseOrThrow(createSchema, req.body);

    const id = randomUUID();
    const now = nowIso();
    const color = body.color ?? colorForName(body.name);
    const joinCode = uniqueJoinCode(db);

    run(
      db,
      `INSERT INTO classes (id, name, section, description, color, join_code, owner_id,
                            chat_mode, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, 'open', ?)`,
      id,
      body.name,
      body.section || null,
      body.description || null,
      color,
      joinCode,
      user.id,
      now,
    );
    run(
      db,
      `INSERT INTO memberships (class_id, user_id, role_in_class, joined_at)
       VALUES (?, ?, 'teacher', ?)`,
      id,
      user.id,
      now,
    );

    res.status(201).json(classDtoOrThrow(db, id, user.id));
  });

  router.post('/classes/join', guard, (req, res) => {
    const { user } = authed(req);
    const { code } = parseOrThrow(joinSchema, req.body);
    const normalized = normalizeJoinCode(code);

    const cls = one<{ id: string }>(db, 'SELECT id FROM classes WHERE join_code = ?', normalized);
    if (!cls) throw ApiError.invalidJoinCode();

    const already = one<{ one: number }>(
      db,
      'SELECT 1 AS one FROM memberships WHERE class_id = ? AND user_id = ?',
      cls.id,
      user.id,
    );
    if (already) throw ApiError.alreadyMember();

    run(
      db,
      `INSERT INTO memberships (class_id, user_id, role_in_class, joined_at)
       VALUES (?, ?, 'student', ?)`,
      cls.id,
      user.id,
      nowIso(),
    );

    const member = buildMemberDto(db, cls.id, user.id, false);
    if (member) broadcast(cls.id, { type: 'member.joined', classId: cls.id, member });

    res.status(200).json(classDtoOrThrow(db, cls.id, user.id));
  });

  router.get('/classes/:id', guard, (req, res) => {
    const { user } = authed(req);
    const classId = routeParam(req, 'id');
    requireMembership(db, classId, user.id);
    res.status(200).json(classDtoOrThrow(db, classId, user.id));
  });

  router.patch('/classes/:id', guard, (req, res) => {
    const { user } = authed(req);
    const classId = routeParam(req, 'id');
    requireClassTeacher(db, classId, user.id);
    const body = parseOrThrow(patchSchema, req.body);

    if (body.chatMode !== undefined) {
      run(db, 'UPDATE classes SET chat_mode = ? WHERE id = ?', body.chatMode, classId);
    }
    if (body.name !== undefined) {
      run(db, 'UPDATE classes SET name = ? WHERE id = ?', body.name, classId);
    }
    if (body.section !== undefined) {
      run(db, 'UPDATE classes SET section = ? WHERE id = ?', body.section || null, classId);
    }
    if (body.description !== undefined) {
      run(db, 'UPDATE classes SET description = ? WHERE id = ?', body.description || null, classId);
    }
    if (body.color !== undefined) {
      run(db, 'UPDATE classes SET color = ? WHERE id = ?', body.color, classId);
    }

    // Broadcast form carries no joinCode and no myRole (it is the same frame for everyone).
    broadcast(classId, {
      type: 'class.updated',
      classId,
      class: classDtoOrThrow(db, classId, null),
    });
    res.status(200).json(classDtoOrThrow(db, classId, user.id));
  });

  router.post('/classes/:id/join-code/rotate', guard, (req, res) => {
    const { user } = authed(req);
    const classId = routeParam(req, 'id');
    requireClassTeacher(db, classId, user.id);
    run(db, 'UPDATE classes SET join_code = ? WHERE id = ?', uniqueJoinCode(db), classId);
    res.status(200).json(classDtoOrThrow(db, classId, user.id));
  });

  router.get('/classes/:id/members', guard, (req, res) => {
    const { user } = authed(req);
    const classId = routeParam(req, 'id');
    const access = requireMembership(db, classId, user.id);
    // Emails are only exposed to teachers OF THIS CLASS.
    res
      .status(200)
      .json({ members: buildMemberDtos(db, classId, access.roleInClass === 'teacher') });
  });

  return router;
}
