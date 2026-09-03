/**
 * Server-side authorisation helpers. Every class/message route funnels through these so a
 * caller can never learn that a class exists unless they are a member of it (always 404).
 */
import { type Db, one } from './db.ts';
import type { ChatMode, Role } from './dto.ts';
import { ApiError } from './errors.ts';

export interface ClassAccess {
  classId: string;
  chatMode: ChatMode;
  ownerId: string;
  /** Role WITHIN the class — this, not users.role, gates teacher-only class actions. */
  roleInClass: Role;
}

/** Membership or 404. Unknown class and "not my class" are deliberately indistinguishable. */
export function requireMembership(db: Db, classId: string, userId: string): ClassAccess {
  const row = one<{ chat_mode: ChatMode; owner_id: string; role_in_class: Role }>(
    db,
    `SELECT c.chat_mode, c.owner_id, m.role_in_class
       FROM classes c
       JOIN memberships m ON m.class_id = c.id AND m.user_id = ?
      WHERE c.id = ?`,
    userId,
    classId,
  );
  if (!row) throw ApiError.notFound('Class not found');
  return {
    classId,
    chatMode: row.chat_mode,
    ownerId: row.owner_id,
    roleInClass: row.role_in_class,
  };
}

/** Membership (404) then teacher-in-class (403). */
export function requireClassTeacher(db: Db, classId: string, userId: string): ClassAccess {
  const access = requireMembership(db, classId, userId);
  if (access.roleInClass !== 'teacher') {
    throw ApiError.forbidden('Only a teacher of this class can do that');
  }
  return access;
}

export function isMember(db: Db, classId: string, userId: string): boolean {
  return (
    one<{ one: number }>(
      db,
      'SELECT 1 AS one FROM memberships WHERE class_id = ? AND user_id = ?',
      classId,
      userId,
    ) !== undefined
  );
}
