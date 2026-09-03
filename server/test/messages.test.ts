import assert from 'node:assert/strict';
import { after, before, describe, it, mock } from 'node:test';
import { type Harness, startHarness } from './helpers.ts';

interface Actor {
  token: string;
  user: any;
}

async function setup(): Promise<{
  h: Harness;
  teacher: Actor;
  student: Actor;
  student2: Actor;
  outsider: Actor;
  classId: string;
  joinCode: string;
}> {
  const h = await startHarness();
  const teacher = await h.devLogin('teacher@example.com', 'Terry Teacher', 'teacher');
  const student = await h.devLogin('sam@example.com', 'Sam Student', 'student');
  const student2 = await h.devLogin('pat@example.com', 'Pat Pupil', 'student');
  const outsider = await h.devLogin('nobody@example.com', 'No Body', 'student');
  const created = await h.req('POST', '/classes', {
    token: teacher.token,
    body: { name: 'Algebra II' },
  });
  const classId = created.body.id as string;
  const joinCode = created.body.joinCode as string;
  for (const s of [student, student2]) {
    const r = await h.req('POST', '/classes/join', { token: s.token, body: { code: joinCode } });
    assert.equal(r.status, 200);
  }
  return { h, teacher, student, student2, outsider, classId, joinCode };
}

describe('POST /classes/:id/messages', () => {
  let ctx: Awaited<ReturnType<typeof setup>>;
  before(async () => {
    ctx = await setup();
  });
  after(async () => {
    await ctx.h.close();
  });

  it('404s for a non-member (never confirms the class exists)', async () => {
    const { h, outsider, classId } = ctx;
    const res = await h.req('POST', `/classes/${classId}/messages`, {
      token: outsider.token,
      body: { body: 'hello' },
    });
    assert.equal(res.status, 404);
    assert.equal(res.body.error.code, 'NOT_FOUND');
  });

  it('creates a top-level message with the full DTO shape', async () => {
    const { h, student, classId } = ctx;
    const res = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: '  Is the quiz on Friday?  ' },
    });
    assert.equal(res.status, 201);
    const m = res.body;
    assert.equal(m.classId, classId);
    assert.equal(m.parentId, null);
    assert.equal(m.kind, 'message');
    assert.equal(m.body, 'Is the quiz on Friday?', 'body is trimmed');
    assert.equal(m.deletedAt, null);
    assert.deepEqual(m.author, {
      id: student.user.id,
      name: 'Sam Student',
      pictureUrl: null,
      roleInClass: 'student',
    });
    assert.equal(m.upvotes, 0);
    assert.equal(m.downvotes, 0);
    assert.equal(m.score, 0);
    assert.equal(m.myVote, 0);
    assert.deepEqual(m.replies, []);
    assert.deepEqual(Object.keys(m).sort(), [
      'author',
      'body',
      'classId',
      'createdAt',
      'deletedAt',
      'downvotes',
      'id',
      'kind',
      'myVote',
      'parentId',
      'replies',
      'score',
      'upvotes',
    ]);
  });

  it('creates a reply with NO replies key', async () => {
    const { h, teacher, student, classId } = ctx;
    const parent = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'parent message' },
    });
    const reply = await h.req('POST', `/classes/${classId}/messages`, {
      token: teacher.token,
      body: { body: 'Yes, Friday.', parentId: parent.body.id },
    });
    assert.equal(reply.status, 201);
    assert.equal(reply.body.parentId, parent.body.id);
    assert.equal('replies' in reply.body, false, 'replies have no replies key');
    assert.equal(reply.body.author.roleInClass, 'teacher');
  });

  it('rejects an empty or oversized body', async () => {
    const { h, student, classId } = ctx;
    for (const body of ['', '   ', 'x'.repeat(2001)]) {
      const res = await h.req('POST', `/classes/${classId}/messages`, {
        token: student.token,
        body: { body },
      });
      assert.equal(res.status, 400);
      assert.equal(res.body.error.code, 'VALIDATION');
    }
    const ok = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'x'.repeat(2000) },
    });
    assert.equal(ok.status, 201);
  });

  it('rejects a reply to a reply with 400 VALIDATION', async () => {
    const { h, student, classId } = ctx;
    const parent = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'top' },
    });
    const reply = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'first reply', parentId: parent.body.id },
    });
    const nested = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'nested', parentId: reply.body.id },
    });
    assert.equal(nested.status, 400);
    assert.equal(nested.body.error.code, 'VALIDATION');
  });

  it('rejects a parentId from another class and an unknown parentId', async () => {
    const { h, teacher, student, classId } = ctx;
    const other = await h.req('POST', '/classes', {
      token: teacher.token,
      body: { name: 'Other Class' },
    });
    const foreign = await h.req('POST', `/classes/${other.body.id}/messages`, {
      token: teacher.token,
      body: { body: 'over here' },
    });
    const res = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'cross-class reply', parentId: foreign.body.id },
    });
    assert.equal(res.status, 400);
    assert.equal(res.body.error.code, 'VALIDATION');

    const unknown = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'ghost reply', parentId: '00000000-0000-4000-8000-000000000000' },
    });
    assert.equal(unknown.status, 400);
  });

  it('rejects a reply to a deleted message', async () => {
    const { h, student, classId } = ctx;
    const parent = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'about to go' },
    });
    await h.req('DELETE', `/messages/${parent.body.id}`, { token: student.token });
    const res = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'reply to a ghost', parentId: parent.body.id },
    });
    assert.equal(res.status, 400);
    assert.equal(res.body.error.code, 'VALIDATION');
  });
});

describe('announcements', () => {
  let ctx: Awaited<ReturnType<typeof setup>>;
  before(async () => {
    ctx = await setup();
  });
  after(async () => {
    await ctx.h.close();
  });

  it('a teacher of the class can post one', async () => {
    const { h, teacher, classId } = ctx;
    const res = await h.req('POST', `/classes/${classId}/messages`, {
      token: teacher.token,
      body: { body: 'Quiz moved to Monday', kind: 'announcement' },
    });
    assert.equal(res.status, 201);
    assert.equal(res.body.kind, 'announcement');
  });

  it('a student gets 403 FORBIDDEN', async () => {
    const { h, student, classId } = ctx;
    const res = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'I declare a snow day', kind: 'announcement' },
    });
    assert.equal(res.status, 403);
    assert.equal(res.body.error.code, 'FORBIDDEN');
  });

  it('an announcement cannot be a reply (400 VALIDATION)', async () => {
    const { h, teacher, classId } = ctx;
    const parent = await h.req('POST', `/classes/${classId}/messages`, {
      token: teacher.token,
      body: { body: 'root' },
    });
    const res = await h.req('POST', `/classes/${classId}/messages`, {
      token: teacher.token,
      body: { body: 'nope', kind: 'announcement', parentId: parent.body.id },
    });
    assert.equal(res.status, 400);
    assert.equal(res.body.error.code, 'VALIDATION');
  });

  it('the role check beats the parentId check for a student replying as an announcement', async () => {
    const { h, teacher, student, classId } = ctx;
    const parent = await h.req('POST', `/classes/${classId}/messages`, {
      token: teacher.token,
      body: { body: 'root 2' },
    });
    const res = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'nope', kind: 'announcement', parentId: parent.body.id },
    });
    assert.equal(res.status, 403);
    assert.equal(res.body.error.code, 'FORBIDDEN');
  });

  it('a global teacher who is only a STUDENT in this class still gets 403', async () => {
    const { h, joinCode, classId } = ctx;
    const otherTeacher = await h.devLogin('teacher2@example.com', 'Other Teacher', 'teacher');
    await h.req('POST', '/classes/join', { token: otherTeacher.token, body: { code: joinCode } });
    const res = await h.req('POST', `/classes/${classId}/messages`, {
      token: otherTeacher.token,
      body: { body: 'not my class', kind: 'announcement' },
    });
    assert.equal(res.status, 403);
    assert.equal(res.body.error.code, 'FORBIDDEN');
  });
});

describe('react_only mode', () => {
  let ctx: Awaited<ReturnType<typeof setup>>;
  let messageId: string;

  before(async () => {
    ctx = await setup();
    const seed = await ctx.h.req('POST', `/classes/${ctx.classId}/messages`, {
      token: ctx.teacher.token,
      body: { body: 'Discuss quietly' },
    });
    messageId = seed.body.id;
    const patched = await ctx.h.req('PATCH', `/classes/${ctx.classId}`, {
      token: ctx.teacher.token,
      body: { chatMode: 'react_only' },
    });
    assert.equal(patched.body.chatMode, 'react_only');
  });
  after(async () => {
    await ctx.h.close();
  });

  it('blocks a student post with 403 CHAT_REACT_ONLY', async () => {
    const { h, student, classId } = ctx;
    const res = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'but I have a question' },
    });
    assert.equal(res.status, 403);
    assert.equal(res.body.error.code, 'CHAT_REACT_ONLY');
  });

  it('blocks a student reply too', async () => {
    const { h, student, classId } = ctx;
    const res = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'sneaky reply', parentId: messageId },
    });
    assert.equal(res.status, 403);
    assert.equal(res.body.error.code, 'CHAT_REACT_ONLY');
  });

  it('does not block the teacher', async () => {
    const { h, teacher, classId } = ctx;
    const res = await h.req('POST', `/classes/${classId}/messages`, {
      token: teacher.token,
      body: { body: 'teachers can still talk' },
    });
    assert.equal(res.status, 201);
  });

  it('does not block a student vote', async () => {
    const { h, student } = ctx;
    const res = await h.req('PUT', `/messages/${messageId}/vote`, {
      token: student.token,
      body: { value: 1 },
    });
    assert.equal(res.status, 200);
    assert.equal(res.body.score, 1);
  });
});

describe('votes', () => {
  let ctx: Awaited<ReturnType<typeof setup>>;
  let messageId: string;

  before(async () => {
    ctx = await setup();
    const seed = await ctx.h.req('POST', `/classes/${ctx.classId}/messages`, {
      token: ctx.teacher.token,
      body: { body: 'vote on me' },
    });
    messageId = seed.body.id;
  });
  after(async () => {
    await ctx.h.close();
  });

  it('up, down, change and remove, with per-user myVote', async () => {
    const { h, student, student2 } = ctx;

    let res = await h.req('PUT', `/messages/${messageId}/vote`, {
      token: student.token,
      body: { value: 1 },
    });
    assert.deepEqual(res.body, {
      messageId,
      upvotes: 1,
      downvotes: 0,
      score: 1,
      myVote: 1,
    });

    res = await h.req('PUT', `/messages/${messageId}/vote`, {
      token: student2.token,
      body: { value: -1 },
    });
    assert.deepEqual(res.body, {
      messageId,
      upvotes: 1,
      downvotes: 1,
      score: 0,
      myVote: -1,
    });

    // student2 flips to an upvote (upsert, not a second row).
    res = await h.req('PUT', `/messages/${messageId}/vote`, {
      token: student2.token,
      body: { value: 1 },
    });
    assert.deepEqual(res.body, { messageId, upvotes: 2, downvotes: 0, score: 2, myVote: 1 });

    // 0 removes only that user's vote.
    res = await h.req('PUT', `/messages/${messageId}/vote`, {
      token: student2.token,
      body: { value: 0 },
    });
    assert.deepEqual(res.body, { messageId, upvotes: 1, downvotes: 0, score: 1, myVote: 0 });

    // myVote is per requester in the listing.
    const asStudent = await h.req('GET', `/classes/${ctx.classId}/messages`, {
      token: student.token,
    });
    const asStudent2 = await h.req('GET', `/classes/${ctx.classId}/messages`, {
      token: student2.token,
    });
    const mine = asStudent.body.messages.find((m: any) => m.id === messageId);
    const theirs = asStudent2.body.messages.find((m: any) => m.id === messageId);
    assert.equal(mine.myVote, 1);
    assert.equal(mine.score, 1);
    assert.equal(theirs.myVote, 0);
    assert.equal(theirs.score, 1);
  });

  it('rejects a bad value with 400 VALIDATION', async () => {
    const { h, student } = ctx;
    for (const value of [2, -2, '1', null]) {
      const res = await h.req('PUT', `/messages/${messageId}/vote`, {
        token: student.token,
        body: { value },
      });
      assert.equal(res.status, 400, `value=${JSON.stringify(value)}`);
      assert.equal(res.body.error.code, 'VALIDATION');
    }
  });

  it('404s for a non-member and for an unknown message', async () => {
    const { h, outsider, student } = ctx;
    const nonMember = await h.req('PUT', `/messages/${messageId}/vote`, {
      token: outsider.token,
      body: { value: 1 },
    });
    assert.equal(nonMember.status, 404);

    const unknown = await h.req('PUT', '/messages/00000000-0000-4000-8000-000000000000/vote', {
      token: student.token,
      body: { value: 1 },
    });
    assert.equal(unknown.status, 404);
  });

  it('400s on a deleted message', async () => {
    const { h, teacher, student, classId } = ctx;
    const doomed = await h.req('POST', `/classes/${classId}/messages`, {
      token: teacher.token,
      body: { body: 'about to be deleted' },
    });
    await h.req('DELETE', `/messages/${doomed.body.id}`, { token: teacher.token });
    const res = await h.req('PUT', `/messages/${doomed.body.id}/vote`, {
      token: student.token,
      body: { value: 1 },
    });
    assert.equal(res.status, 400);
    assert.equal(res.body.error.code, 'VALIDATION');
  });

  it('replies carry their own vote counts', async () => {
    const { h, student, student2, classId } = ctx;
    const reply = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'a reply', parentId: messageId },
    });
    await h.req('PUT', `/messages/${reply.body.id}/vote`, {
      token: student2.token,
      body: { value: -1 },
    });
    const list = await h.req('GET', `/classes/${classId}/messages`, { token: student2.token });
    const parent = list.body.messages.find((m: any) => m.id === messageId);
    const found = parent.replies.find((r: any) => r.id === reply.body.id);
    assert.equal(found.downvotes, 1);
    assert.equal(found.score, -1);
    assert.equal(found.myVote, -1);
    assert.equal(parent.score, 1, 'parent score untouched');
  });
});

describe('DELETE /messages/:id', () => {
  let ctx: Awaited<ReturnType<typeof setup>>;
  before(async () => {
    ctx = await setup();
  });
  after(async () => {
    await ctx.h.close();
  });

  async function post(token: string, body: string): Promise<any> {
    const res = await ctx.h.req('POST', `/classes/${ctx.classId}/messages`, {
      token,
      body: { body },
    });
    assert.equal(res.status, 201);
    return res.body;
  }

  it('the author can delete their own message (204, soft delete)', async () => {
    const { h, student, classId } = ctx;
    const msg = await post(student.token, 'delete me');
    const res = await h.req('DELETE', `/messages/${msg.id}`, { token: student.token });
    assert.equal(res.status, 204);

    const list = await h.req('GET', `/classes/${classId}/messages`, { token: student.token });
    const found = list.body.messages.find((m: any) => m.id === msg.id);
    assert.ok(found, 'deleted messages are still returned');
    assert.equal(found.body, '');
    assert.ok(Date.parse(found.deletedAt) > 0);
  });

  it('a teacher of the class can delete a student message', async () => {
    const { h, teacher, student } = ctx;
    const msg = await post(student.token, 'teacher will remove this');
    const res = await h.req('DELETE', `/messages/${msg.id}`, { token: teacher.token });
    assert.equal(res.status, 204);
  });

  it('another student gets 403 FORBIDDEN', async () => {
    const { h, student, student2 } = ctx;
    const msg = await post(student.token, 'not yours');
    const res = await h.req('DELETE', `/messages/${msg.id}`, { token: student2.token });
    assert.equal(res.status, 403);
    assert.equal(res.body.error.code, 'FORBIDDEN');
  });

  it('a non-member gets 404, and an unknown id gets 404', async () => {
    const { h, student, outsider } = ctx;
    const msg = await post(student.token, 'private');
    const nonMember = await h.req('DELETE', `/messages/${msg.id}`, { token: outsider.token });
    assert.equal(nonMember.status, 404);

    const unknown = await h.req('DELETE', '/messages/00000000-0000-4000-8000-000000000000', {
      token: student.token,
    });
    assert.equal(unknown.status, 404);
  });

  it('keeps replies of a deleted parent visible', async () => {
    const { h, student, teacher, classId } = ctx;
    const parent = await post(student.token, 'parent to delete');
    const reply = await h.req('POST', `/classes/${classId}/messages`, {
      token: teacher.token,
      body: { body: 'still here', parentId: parent.id },
    });
    await h.req('DELETE', `/messages/${parent.id}`, { token: student.token });

    const list = await h.req('GET', `/classes/${classId}/messages`, { token: student.token });
    const found = list.body.messages.find((m: any) => m.id === parent.id);
    assert.equal(found.body, '');
    assert.equal(found.replies.length, 1);
    assert.equal(found.replies[0].id, reply.body.id);
    assert.equal(found.replies[0].body, 'still here');
  });
});

describe('GET /classes/:id/messages', () => {
  let ctx: Awaited<ReturnType<typeof setup>>;
  const created: any[] = [];

  before(async () => {
    ctx = await setup();
    for (let i = 0; i < 5; i++) {
      const res = await ctx.h.req('POST', `/classes/${ctx.classId}/messages`, {
        token: ctx.teacher.token,
        body: { body: `message ${i}` },
      });
      created.push(res.body);
    }
    const reply = await ctx.h.req('POST', `/classes/${ctx.classId}/messages`, {
      token: ctx.student.token,
      body: { body: 'reply to 0', parentId: created[0].id },
    });
    assert.equal(reply.status, 201);
  });
  after(async () => {
    await ctx.h.close();
  });

  it('404s for a non-member', async () => {
    const res = await ctx.h.req('GET', `/classes/${ctx.classId}/messages`, {
      token: ctx.outsider.token,
    });
    assert.equal(res.status, 404);
  });

  it('returns top-level messages newest first with replies oldest first', async () => {
    const res = await ctx.h.req('GET', `/classes/${ctx.classId}/messages`, {
      token: ctx.teacher.token,
    });
    assert.equal(res.status, 200);
    assert.equal(res.body.hasMore, false);
    assert.deepEqual(
      res.body.messages.map((m: any) => m.body),
      ['message 4', 'message 3', 'message 2', 'message 1', 'message 0'],
    );
    const oldest = res.body.messages[4];
    assert.equal(oldest.replies.length, 1);
    assert.equal(oldest.replies[0].body, 'reply to 0');
    assert.equal('replies' in oldest.replies[0], false);
    assert.ok(res.body.messages.every((m: any) => m.parentId === null));
  });

  it('paginates with limit + hasMore and before', async () => {
    const { h, teacher, classId } = ctx;
    const first = await h.req('GET', `/classes/${classId}/messages?limit=2`, {
      token: teacher.token,
    });
    assert.equal(first.body.hasMore, true);
    assert.deepEqual(
      first.body.messages.map((m: any) => m.body),
      ['message 4', 'message 3'],
    );

    const cursor = first.body.messages[1].createdAt;
    const second = await h.req(
      `GET`,
      `/classes/${classId}/messages?limit=2&before=${encodeURIComponent(cursor)}`,
      { token: teacher.token },
    );
    assert.equal(second.body.hasMore, true);
    assert.deepEqual(
      second.body.messages.map((m: any) => m.body),
      ['message 2', 'message 1'],
    );

    const third = await h.req(
      'GET',
      `/classes/${classId}/messages?limit=2&before=${encodeURIComponent(second.body.messages[1].createdAt)}`,
      { token: teacher.token },
    );
    assert.equal(third.body.hasMore, false);
    assert.deepEqual(
      third.body.messages.map((m: any) => m.body),
      ['message 0'],
    );
  });

  it('rejects an invalid limit or before with 400 VALIDATION', async () => {
    const { h, teacher, classId } = ctx;
    for (const qs of ['limit=0', 'limit=101', 'limit=abc', 'limit=1.5', 'limit=-3', 'before=soon']) {
      const res = await h.req('GET', `/classes/${classId}/messages?${qs}`, { token: teacher.token });
      assert.equal(res.status, 400, qs);
      assert.equal(res.body.error.code, 'VALIDATION');
    }
    const ok = await h.req('GET', `/classes/${classId}/messages?limit=100`, { token: teacher.token });
    assert.equal(ok.status, 200);
  });

  it('returns an empty page for a class with no messages', async () => {
    const { h, teacher } = ctx;
    const empty = await h.req('POST', '/classes', {
      token: teacher.token,
      body: { name: 'Silent Class' },
    });
    const res = await h.req('GET', `/classes/${empty.body.id}/messages`, { token: teacher.token });
    assert.deepEqual(res.body, { messages: [], hasMore: false });
  });
});

describe('pagination across same-millisecond posts', () => {
  let ctx: Awaited<ReturnType<typeof setup>>;
  before(async () => {
    ctx = await setup();
  });
  // In an after hook, not inline: a failed assertion would otherwise leak the listening server
  // and hang the whole runner instead of reporting the failure.
  after(async () => {
    await ctx.h.close();
  });

  it('walks 3 tightly-posted messages with limit=1 + before, no duplicate and no drop', async () => {
    const { h, teacher, classId } = ctx;

    // No sleeps. The wall clock is FROZEN for the duration of the loop so the collision is
    // deterministic rather than a ~6% flake: with a plain `new Date().toISOString()` all three
    // messages get the identical createdAt and the strict `<` cursor drops two of them.
    // (Verified: with monotonicNowIso() swapped back to nowIso(), this loop yields 1 distinct
    // timestamp instead of 3 and the paging walk below returns 'tight 2' only.)
    const posted: any[] = [];
    mock.timers.enable({ apis: ['Date'], now: Date.now() });
    try {
      for (let i = 0; i < 3; i++) {
        const res = await h.req('POST', `/classes/${classId}/messages`, {
          token: teacher.token,
          body: { body: `tight ${i}` },
        });
        assert.equal(res.status, 201);
        posted.push(res.body);
      }
    } finally {
      mock.timers.reset();
    }

    const stamps = posted.map((m) => m.createdAt);
    assert.equal(new Set(stamps).size, 3, `createdAt values must be distinct: ${stamps.join(', ')}`);
    assert.ok(stamps[0] < stamps[1] && stamps[1] < stamps[2], 'createdAt strictly increases');

    // Page one at a time, newest first, using the last item's createdAt as the cursor.
    const seen: string[] = [];
    let before: string | undefined;
    for (let page = 0; page < 10; page++) {
      const qs = before ? `limit=1&before=${encodeURIComponent(before)}` : 'limit=1';
      const res = await h.req('GET', `/classes/${classId}/messages?${qs}`, { token: teacher.token });
      assert.equal(res.status, 200);
      assert.equal(res.body.messages.length, 1, `page ${page} should hold exactly one message`);
      const msg = res.body.messages[0];
      seen.push(msg.body);
      before = msg.createdAt;
      if (!res.body.hasMore) break;
    }

    assert.deepEqual(seen, ['tight 2', 'tight 1', 'tight 0'], 'every message exactly once');
    assert.equal(new Set(seen).size, 3, 'no duplicates');

    // The cursor past the oldest message yields an empty final page.
    const past = await h.req(
      'GET',
      `/classes/${classId}/messages?limit=1&before=${encodeURIComponent(before as string)}`,
      { token: teacher.token },
    );
    assert.deepEqual(past.body, { messages: [], hasMore: false });
  });
});

describe('post rate limit', () => {
  let ctx: Awaited<ReturnType<typeof setup>>;
  before(async () => {
    ctx = await setup();
  });
  after(async () => {
    await ctx.h.close();
  });

  it('429 RATE_LIMITED on the 31st post in a minute, and it is per user', async () => {
    const { h, student, student2, classId } = ctx;

    for (let i = 0; i < 30; i++) {
      const res = await h.req('POST', `/classes/${classId}/messages`, {
        token: student.token,
        body: { body: `spam ${i}` },
      });
      assert.equal(res.status, 201, `post ${i + 1} should succeed`);
    }
    const blocked = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'spam 31' },
    });
    assert.equal(blocked.status, 429);
    assert.equal(blocked.body.error.code, 'RATE_LIMITED');

    const other = await h.req('POST', `/classes/${classId}/messages`, {
      token: student2.token,
      body: { body: 'I am a different user' },
    });
    assert.equal(other.status, 201, 'the limit is per user');
  });
});
