import assert from 'node:assert/strict';
import { after, before, describe, it } from 'node:test';
import { CLASS_COLORS, colorForName, normalizeJoinCode } from '../src/routes/classes.ts';
import { type Harness, startHarness } from './helpers.ts';

const JOIN_CODE_RE = /^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$/;

describe('normalizeJoinCode', () => {
  it('trims, uppercases and unwraps the QR payload', () => {
    assert.equal(normalizeJoinCode('  abc23xyz '), 'ABC23XYZ');
    assert.equal(normalizeJoinCode('classchat://join?code=abc23xyz'), 'ABC23XYZ');
    assert.equal(normalizeJoinCode('  CLASSCHAT://JOIN?code=ABC23XYZ  '), 'ABC23XYZ');
  });
});

describe('colorForName', () => {
  it('is deterministic and always lands in the palette', () => {
    assert.equal(colorForName('Algebra II'), colorForName('Algebra II'));
    for (const name of ['a', 'Biology', 'Physics 101', '']) {
      assert.ok((CLASS_COLORS as readonly string[]).includes(colorForName(name)));
    }
  });
});

describe('POST /classes', () => {
  let h: Harness;
  let teacher: { token: string; user: any };
  let student: { token: string; user: any };

  before(async () => {
    h = await startHarness();
    teacher = await h.devLogin('teacher@example.com', 'Terry Teacher', 'teacher');
    student = await h.devLogin('sam@example.com', 'Sam Student', 'student');
  });
  after(async () => {
    await h.close();
  });

  it('403s for a student (global users.role check)', async () => {
    const res = await h.req('POST', '/classes', {
      token: student.token,
      body: { name: 'Sneaky Class' },
    });
    assert.equal(res.status, 403);
    assert.equal(res.body.error.code, 'FORBIDDEN');
  });

  it('401s without a token', async () => {
    const res = await h.req('POST', '/classes', { body: { name: 'X' } });
    assert.equal(res.status, 401);
  });

  it('creates a class with a well-formed join code and myRole teacher', async () => {
    const res = await h.req('POST', '/classes', {
      token: teacher.token,
      body: { name: '  Algebra II  ', section: 'Period 3', description: 'Quadratics' },
    });
    assert.equal(res.status, 201);
    const cls = res.body;
    assert.match(cls.id, /^[0-9a-f-]{36}$/);
    assert.equal(cls.name, 'Algebra II', 'name is trimmed');
    assert.equal(cls.section, 'Period 3');
    assert.equal(cls.description, 'Quadratics');
    assert.match(cls.color, /^#[0-9A-F]{6}$/);
    assert.equal(cls.ownerId, teacher.user.id);
    assert.equal(cls.ownerName, 'Terry Teacher');
    assert.equal(cls.chatMode, 'open');
    assert.equal(cls.memberCount, 1);
    assert.equal(cls.myRole, 'teacher');
    assert.match(cls.joinCode, JOIN_CODE_RE);
    assert.ok(Date.parse(cls.createdAt) > 0);
    assert.deepEqual(Object.keys(cls).sort(), [
      'chatMode',
      'color',
      'createdAt',
      'description',
      'id',
      'joinCode',
      'memberCount',
      'myRole',
      'name',
      'ownerId',
      'ownerName',
      'section',
    ]);
  });

  it('defaults optional fields to null and picks a palette colour', async () => {
    const res = await h.req('POST', '/classes', {
      token: teacher.token,
      body: { name: 'Bare Class' },
    });
    assert.equal(res.status, 201);
    assert.equal(res.body.section, null);
    assert.equal(res.body.description, null);
    assert.equal(res.body.color, colorForName('Bare Class'));
  });

  it('honours an explicit colour and rejects a bad one', async () => {
    const ok = await h.req('POST', '/classes', {
      token: teacher.token,
      body: { name: 'Coloured', color: '#123ABC' },
    });
    assert.equal(ok.body.color, '#123ABC');

    const bad = await h.req('POST', '/classes', {
      token: teacher.token,
      body: { name: 'Bad Colour', color: 'red' },
    });
    assert.equal(bad.status, 400);
    assert.equal(bad.body.error.code, 'VALIDATION');
  });

  it('rejects an empty or oversized name', async () => {
    for (const name of ['', '   ', 'x'.repeat(81)]) {
      const res = await h.req('POST', '/classes', { token: teacher.token, body: { name } });
      assert.equal(res.status, 400, `name=${JSON.stringify(name.slice(0, 10))}`);
      assert.equal(res.body.error.code, 'VALIDATION');
    }
  });
});

describe('joining, reading and updating classes', () => {
  let h: Harness;
  let teacher: { token: string; user: any };
  let student: { token: string; user: any };
  let outsider: { token: string; user: any };
  let cls: any;

  before(async () => {
    h = await startHarness();
    teacher = await h.devLogin('teacher@example.com', 'Terry Teacher', 'teacher');
    student = await h.devLogin('sam@example.com', 'Sam Student', 'student');
    outsider = await h.devLogin('nobody@example.com', 'No Body', 'student');
    const created = await h.req('POST', '/classes', {
      token: teacher.token,
      body: { name: 'Algebra II', section: 'P3' },
    });
    cls = created.body;
  });
  after(async () => {
    await h.close();
  });

  it('joins with a bare code and returns the class without a joinCode', async () => {
    const res = await h.req('POST', '/classes/join', {
      token: student.token,
      body: { code: cls.joinCode },
    });
    assert.equal(res.status, 200);
    assert.equal(res.body.id, cls.id);
    assert.equal(res.body.myRole, 'student');
    assert.equal('joinCode' in res.body, false, 'students never see the join code');
    assert.equal(res.body.memberCount, 2);
  });

  it('409 ALREADY_MEMBER on a second join', async () => {
    const res = await h.req('POST', '/classes/join', {
      token: student.token,
      body: { code: cls.joinCode },
    });
    assert.equal(res.status, 409);
    assert.equal(res.body.error.code, 'ALREADY_MEMBER');
  });

  it('404 INVALID_JOIN_CODE for an unknown code', async () => {
    const res = await h.req('POST', '/classes/join', {
      token: outsider.token,
      body: { code: 'ZZZZZZZZ' },
    });
    assert.equal(res.status, 404);
    assert.equal(res.body.error.code, 'INVALID_JOIN_CODE');
  });

  it('joins with a lowercase code and with the full QR payload', async () => {
    const lower = await h.devLogin('lower@example.com', 'Lower Case', 'student');
    const a = await h.req('POST', '/classes/join', {
      token: lower.token,
      body: { code: `  ${cls.joinCode.toLowerCase()}  ` },
    });
    assert.equal(a.status, 200);
    assert.equal(a.body.id, cls.id);

    const qr = await h.devLogin('qr@example.com', 'Q R', 'student');
    const b = await h.req('POST', '/classes/join', {
      token: qr.token,
      body: { code: `classchat://join?code=${cls.joinCode}` },
    });
    assert.equal(b.status, 200);
    assert.equal(b.body.id, cls.id);
  });

  it('GET /classes/:id 404s for a non-member and for an unknown id', async () => {
    const nonMember = await h.req('GET', `/classes/${cls.id}`, { token: outsider.token });
    assert.equal(nonMember.status, 404);
    assert.equal(nonMember.body.error.code, 'NOT_FOUND');

    const unknown = await h.req('GET', '/classes/00000000-0000-4000-8000-000000000000', {
      token: teacher.token,
    });
    assert.equal(unknown.status, 404);
    assert.deepEqual(nonMember.body, unknown.body, 'indistinguishable from an unknown class');
  });

  it('GET /classes lists memberships newest first', async () => {
    const second = await h.req('POST', '/classes', {
      token: teacher.token,
      body: { name: 'Newer Class' },
    });
    assert.equal(second.status, 201);
    const res = await h.req('GET', '/classes', { token: teacher.token });
    assert.equal(res.status, 200);
    assert.equal(res.body.classes[0].id, second.body.id);
    assert.ok(res.body.classes.some((c: any) => c.id === cls.id));

    const forStudent = await h.req('GET', '/classes', { token: student.token });
    assert.deepEqual(
      forStudent.body.classes.map((c: any) => c.id),
      [cls.id],
      'only classes the caller is in',
    );
  });

  it('GET members: teachers first then alphabetical, email only for teachers', async () => {
    const asTeacher = await h.req('GET', `/classes/${cls.id}/members`, { token: teacher.token });
    assert.equal(asTeacher.status, 200);
    const names = asTeacher.body.members.map((m: any) => m.name);
    assert.deepEqual(names, ['Terry Teacher', 'Lower Case', 'Q R', 'Sam Student']);
    assert.equal(asTeacher.body.members[0].roleInClass, 'teacher');
    assert.ok(asTeacher.body.members.every((m: any) => typeof m.email === 'string'));
    assert.deepEqual(Object.keys(asTeacher.body.members[0]).sort(), [
      'email',
      'id',
      'joinedAt',
      'name',
      'pictureUrl',
      'roleInClass',
    ]);

    const asStudent = await h.req('GET', `/classes/${cls.id}/members`, { token: student.token });
    assert.equal(asStudent.status, 200);
    assert.deepEqual(
      asStudent.body.members.map((m: any) => m.name),
      names,
      'same ordering for everyone',
    );
    assert.ok(
      asStudent.body.members.every((m: any) => !('email' in m)),
      'students never see emails',
    );

    const asOutsider = await h.req('GET', `/classes/${cls.id}/members`, { token: outsider.token });
    assert.equal(asOutsider.status, 404);
  });

  it('PATCH is teacher-only, needs at least one field, and 404s for non-members', async () => {
    const byStudent = await h.req('PATCH', `/classes/${cls.id}`, {
      token: student.token,
      body: { chatMode: 'react_only' },
    });
    assert.equal(byStudent.status, 403);
    assert.equal(byStudent.body.error.code, 'FORBIDDEN');

    const byOutsider = await h.req('PATCH', `/classes/${cls.id}`, {
      token: outsider.token,
      body: { chatMode: 'react_only' },
    });
    assert.equal(byOutsider.status, 404);

    const empty = await h.req('PATCH', `/classes/${cls.id}`, { token: teacher.token, body: {} });
    assert.equal(empty.status, 400);
    assert.equal(empty.body.error.code, 'VALIDATION');

    const ok = await h.req('PATCH', `/classes/${cls.id}`, {
      token: teacher.token,
      body: { chatMode: 'react_only', name: 'Algebra II (updated)', description: 'New blurb' },
    });
    assert.equal(ok.status, 200);
    assert.equal(ok.body.chatMode, 'react_only');
    assert.equal(ok.body.name, 'Algebra II (updated)');
    assert.equal(ok.body.description, 'New blurb');
    assert.equal(ok.body.myRole, 'teacher');
    assert.match(ok.body.joinCode, JOIN_CODE_RE);

    const back = await h.req('PATCH', `/classes/${cls.id}`, {
      token: teacher.token,
      body: { chatMode: 'open' },
    });
    assert.equal(back.body.chatMode, 'open');
  });

  it('rotate replaces the join code, invalidating the old one, and is teacher-only', async () => {
    const before = (await h.req('GET', `/classes/${cls.id}`, { token: teacher.token })).body
      .joinCode;

    const byStudent = await h.req('POST', `/classes/${cls.id}/join-code/rotate`, {
      token: student.token,
    });
    assert.equal(byStudent.status, 403);

    const res = await h.req('POST', `/classes/${cls.id}/join-code/rotate`, {
      token: teacher.token,
    });
    assert.equal(res.status, 200);
    assert.match(res.body.joinCode, JOIN_CODE_RE);
    assert.notEqual(res.body.joinCode, before);

    const stale = await h.devLogin('stale@example.com', 'Stale', 'student');
    const old = await h.req('POST', '/classes/join', {
      token: stale.token,
      body: { code: before },
    });
    assert.equal(old.status, 404);
    assert.equal(old.body.error.code, 'INVALID_JOIN_CODE');

    const fresh = await h.req('POST', '/classes/join', {
      token: stale.token,
      body: { code: res.body.joinCode },
    });
    assert.equal(fresh.status, 200);
  });
});
