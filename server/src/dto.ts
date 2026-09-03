/**
 * DTO builders — the single source of truth for every wire shape.
 * REST handlers and WebSocket broadcasts both go through here so they can never drift.
 */
import type { UserRow } from './auth.ts';
import { type Db, many, one, placeholders } from './db.ts';

export type Role = 'teacher' | 'student';
export type ChatMode = 'open' | 'react_only';
export type MessageKind = 'message' | 'announcement';

export interface UserDto {
  id: string;
  email: string;
  name: string;
  pictureUrl: string | null;
  role: Role;
}

export interface ClassDto {
  id: string;
  name: string;
  section: string | null;
  description: string | null;
  color: string;
  ownerId: string;
  ownerName: string;
  chatMode: ChatMode;
  memberCount: number;
  /** Present for member-scoped responses; omitted from class.updated broadcasts. */
  myRole?: Role;
  /** Present ONLY when myRole === 'teacher'. */
  joinCode?: string;
  createdAt: string;
}

export interface MemberDto {
  id: string;
  name: string;
  pictureUrl: string | null;
  roleInClass: Role;
  joinedAt: string;
  /** Present ONLY when the REQUESTER is a teacher of the class. */
  email?: string;
}

export interface MessageAuthorDto {
  id: string;
  name: string;
  pictureUrl: string | null;
  roleInClass: Role;
}

export interface MessageDto {
  id: string;
  classId: string;
  parentId: string | null;
  kind: MessageKind;
  body: string;
  createdAt: string;
  deletedAt: string | null;
  author: MessageAuthorDto;
  upvotes: number;
  downvotes: number;
  score: number;
  myVote: -1 | 0 | 1;
  /** Present ONLY on top-level messages. Reply objects have no `replies` key at all. */
  replies?: MessageDto[];
}

// ---------------------------------------------------------------------------
// User
// ---------------------------------------------------------------------------

export function toUserDto(row: UserRow): UserDto {
  return {
    id: row.id,
    email: row.email,
    name: row.name,
    pictureUrl: row.picture_url,
    role: row.role,
  };
}

// ---------------------------------------------------------------------------
// Class
// ---------------------------------------------------------------------------

interface ClassJoinRow {
  id: string;
  name: string;
  section: string | null;
  description: string | null;
  color: string;
  join_code: string;
  owner_id: string;
  chat_mode: ChatMode;
  created_at: string;
  owner_name: string;
  member_count: number;
  my_role: Role | null;
}

/**
 * Builds the Class DTO. `viewerId === null` yields the broadcast form:
 * no `myRole` and no `joinCode`.
 */
export function buildClassDto(
  db: Db,
  classId: string,
  viewerId: string | null,
): ClassDto | undefined {
  const row = one<ClassJoinRow>(
    db,
    `SELECT c.id, c.name, c.section, c.description, c.color, c.join_code, c.owner_id,
            c.chat_mode, c.created_at,
            u.name AS owner_name,
            (SELECT COUNT(*) FROM memberships mm WHERE mm.class_id = c.id) AS member_count,
            (SELECT m.role_in_class FROM memberships m
              WHERE m.class_id = c.id AND m.user_id = ?) AS my_role
       FROM classes c
       JOIN users u ON u.id = c.owner_id
      WHERE c.id = ?`,
    viewerId ?? '',
    classId,
  );
  if (!row) return undefined;

  const myRole = viewerId ? row.my_role : null;
  return {
    id: row.id,
    name: row.name,
    section: row.section,
    description: row.description,
    color: row.color,
    ownerId: row.owner_id,
    ownerName: row.owner_name,
    chatMode: row.chat_mode,
    memberCount: Number(row.member_count),
    ...(myRole ? { myRole } : {}),
    ...(myRole === 'teacher' ? { joinCode: row.join_code } : {}),
    createdAt: row.created_at,
  };
}

// ---------------------------------------------------------------------------
// Member
// ---------------------------------------------------------------------------

interface MemberRow {
  id: string;
  name: string;
  picture_url: string | null;
  email: string;
  role_in_class: Role;
  joined_at: string;
}

/** Teachers first, then students; alphabetical (case-insensitive) by name inside each group. */
export function buildMemberDtos(db: Db, classId: string, includeEmail: boolean): MemberDto[] {
  const rows = many<MemberRow>(
    db,
    `SELECT u.id, u.name, u.picture_url, u.email, m.role_in_class, m.joined_at
       FROM memberships m
       JOIN users u ON u.id = m.user_id
      WHERE m.class_id = ?
      ORDER BY CASE m.role_in_class WHEN 'teacher' THEN 0 ELSE 1 END,
               u.name COLLATE NOCASE ASC`,
    classId,
  );
  return rows.map((r) => toMemberDto(r, includeEmail));
}

export function buildMemberDto(
  db: Db,
  classId: string,
  userId: string,
  includeEmail: boolean,
): MemberDto | undefined {
  const row = one<MemberRow>(
    db,
    `SELECT u.id, u.name, u.picture_url, u.email, m.role_in_class, m.joined_at
       FROM memberships m
       JOIN users u ON u.id = m.user_id
      WHERE m.class_id = ? AND m.user_id = ?`,
    classId,
    userId,
  );
  return row ? toMemberDto(row, includeEmail) : undefined;
}

function toMemberDto(row: MemberRow, includeEmail: boolean): MemberDto {
  return {
    id: row.id,
    name: row.name,
    pictureUrl: row.picture_url,
    roleInClass: row.role_in_class,
    joinedAt: row.joined_at,
    ...(includeEmail ? { email: row.email } : {}),
  };
}

// ---------------------------------------------------------------------------
// Message
// ---------------------------------------------------------------------------

interface MessageRow {
  id: string;
  class_id: string;
  author_id: string;
  parent_id: string | null;
  kind: MessageKind;
  body: string;
  created_at: string;
  deleted_at: string | null;
  author_name: string;
  author_picture: string | null;
  author_global_role: Role;
  author_role_in_class: Role | null;
}

const MESSAGE_SELECT = `
  SELECT m.id, m.class_id, m.author_id, m.parent_id, m.kind, m.body, m.created_at, m.deleted_at,
         u.name AS author_name, u.picture_url AS author_picture, u.role AS author_global_role,
         mem.role_in_class AS author_role_in_class
    FROM messages m
    JOIN users u ON u.id = m.author_id
    LEFT JOIN memberships mem ON mem.class_id = m.class_id AND mem.user_id = m.author_id`;

interface VoteTally {
  up: number;
  down: number;
}

function loadVotes(
  db: Db,
  ids: string[],
  viewerId: string | null,
): { tallies: Map<string, VoteTally>; mine: Map<string, number> } {
  const tallies = new Map<string, VoteTally>();
  const mine = new Map<string, number>();
  if (ids.length === 0) return { tallies, mine };

  const rows = many<{ message_id: string; up: number; down: number }>(
    db,
    `SELECT message_id,
            SUM(CASE WHEN value = 1 THEN 1 ELSE 0 END) AS up,
            SUM(CASE WHEN value = -1 THEN 1 ELSE 0 END) AS down
       FROM votes
      WHERE message_id IN (${placeholders(ids.length)})
      GROUP BY message_id`,
    ...ids,
  );
  for (const r of rows) tallies.set(r.message_id, { up: Number(r.up), down: Number(r.down) });

  if (viewerId) {
    const mineRows = many<{ message_id: string; value: number }>(
      db,
      `SELECT message_id, value FROM votes
        WHERE user_id = ? AND message_id IN (${placeholders(ids.length)})`,
      viewerId,
      ...ids,
    );
    for (const r of mineRows) mine.set(r.message_id, Number(r.value));
  }
  return { tallies, mine };
}

function toMessageDto(
  row: MessageRow,
  tallies: Map<string, VoteTally>,
  mine: Map<string, number>,
  replies: MessageDto[] | null,
): MessageDto {
  const tally = tallies.get(row.id) ?? { up: 0, down: 0 };
  const myVote = (mine.get(row.id) ?? 0) as -1 | 0 | 1;
  const dto: MessageDto = {
    id: row.id,
    classId: row.class_id,
    parentId: row.parent_id,
    kind: row.kind,
    body: row.deleted_at ? '' : row.body,
    createdAt: row.created_at,
    deletedAt: row.deleted_at,
    author: {
      id: row.author_id,
      name: row.author_name,
      pictureUrl: row.author_picture,
      // Falls back to the global role if the author is no longer a member of the class.
      roleInClass: row.author_role_in_class ?? row.author_global_role,
    },
    upvotes: tally.up,
    downvotes: tally.down,
    score: tally.up - tally.down,
    myVote,
  };
  if (replies) dto.replies = replies;
  return dto;
}

/** One message by id. `includeReplies` controls whether the `replies` key exists at all. */
export function buildMessageDto(
  db: Db,
  messageId: string,
  viewerId: string | null,
  includeReplies: boolean,
): MessageDto | undefined {
  const row = one<MessageRow>(db, `${MESSAGE_SELECT} WHERE m.id = ?`, messageId);
  if (!row) return undefined;

  const replyRows = includeReplies
    ? many<MessageRow>(
        db,
        `${MESSAGE_SELECT} WHERE m.parent_id = ? ORDER BY m.created_at ASC, m.rowid ASC`,
        messageId,
      )
    : [];

  const ids = [row.id, ...replyRows.map((r) => r.id)];
  const { tallies, mine } = loadVotes(db, ids, viewerId);
  const replies = includeReplies
    ? replyRows.map((r) => toMessageDto(r, tallies, mine, null))
    : null;
  return toMessageDto(row, tallies, mine, replies);
}

export interface MessagePage {
  messages: MessageDto[];
  hasMore: boolean;
}

/**
 * A page of top-level messages, newest first, each with its replies oldest first.
 * `before` filters on top-level created_at (strictly less than).
 */
export function buildMessagePage(
  db: Db,
  classId: string,
  viewerId: string,
  opts: { limit: number; before?: string },
): MessagePage {
  const where = opts.before
    ? 'WHERE m.class_id = ? AND m.parent_id IS NULL AND m.created_at < ?'
    : 'WHERE m.class_id = ? AND m.parent_id IS NULL';
  const params: (string | number)[] = opts.before
    ? [classId, opts.before, opts.limit + 1]
    : [classId, opts.limit + 1];

  const topRows = many<MessageRow>(
    db,
    `${MESSAGE_SELECT} ${where} ORDER BY m.created_at DESC, m.rowid DESC LIMIT ?`,
    ...params,
  );

  const hasMore = topRows.length > opts.limit;
  const page = hasMore ? topRows.slice(0, opts.limit) : topRows;
  if (page.length === 0) return { messages: [], hasMore };

  const parentIds = page.map((r) => r.id);
  const replyRows = many<MessageRow>(
    db,
    `${MESSAGE_SELECT} WHERE m.parent_id IN (${placeholders(parentIds.length)})
      ORDER BY m.created_at ASC, m.rowid ASC`,
    ...parentIds,
  );

  const { tallies, mine } = loadVotes(
    db,
    [...parentIds, ...replyRows.map((r) => r.id)],
    viewerId,
  );

  const repliesByParent = new Map<string, MessageDto[]>();
  for (const r of replyRows) {
    const list = repliesByParent.get(r.parent_id ?? '') ?? [];
    list.push(toMessageDto(r, tallies, mine, null));
    repliesByParent.set(r.parent_id ?? '', list);
  }

  return {
    messages: page.map((r) => toMessageDto(r, tallies, mine, repliesByParent.get(r.id) ?? [])),
    hasMore,
  };
}
