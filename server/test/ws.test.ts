import assert from 'node:assert/strict';
import { after, before, describe, it } from 'node:test';
import { WebSocket } from 'ws';
import {
  type Harness,
  openAuthedSocket,
  openSocket,
  sleep,
  startHarness,
  type TestSocket,
} from './helpers.ts';

describe('WebSocket handshake and auth', () => {
  let h: Harness;
  before(async () => {
    h = await startHarness();
  });
  after(async () => {
    await h.close();
  });

  it('destroys the socket for any path other than /ws', async () => {
    const ws = new WebSocket(`${h.baseUrl.replace('http', 'ws')}/nope`);
    const err = await new Promise<Error>((resolve) => {
      ws.once('error', resolve);
      ws.once('open', () => resolve(new Error('unexpectedly opened')));
    });
    assert.ok(err instanceof Error);
    assert.notEqual(err.message, 'unexpectedly opened');
  });

  it('closes with 4001 when no auth frame arrives within 5s', async () => {
    const socket = await openSocket(h.wsUrl);
    const start = Date.now();
    const closed = await socket.closed(9000);
    const elapsed = Date.now() - start;
    assert.equal(closed.code, 4001);
    assert.ok(elapsed >= 4000, `closed after ${elapsed}ms, expected ~5000`);
  });

  it('rejects a bad token with an error frame then closes 4001', async () => {
    const socket = await openSocket(h.wsUrl);
    socket.send({ type: 'auth', token: 'garbage' });
    const frame = await socket.next('error');
    assert.equal(frame.code, 'UNAUTHORIZED');
    const closed = await socket.closed();
    assert.equal(closed.code, 4001);
  });

  it('closes 4001 when the first frame is not auth', async () => {
    const socket = await openSocket(h.wsUrl);
    socket.send({ type: 'ping' });
    const frame = await socket.next('error');
    assert.equal(frame.code, 'UNAUTHORIZED');
    const closed = await socket.closed();
    assert.equal(closed.code, 4001);
  });

  it('replies with ready on a good token', async () => {
    const teacher = await h.devLogin('teacher@example.com', 'Terry Teacher', 'teacher');
    const socket = await openSocket(h.wsUrl);
    socket.send({ type: 'auth', token: teacher.token });
    const frame = await socket.next();
    assert.deepEqual(frame, { type: 'ready', userId: teacher.user.id });
    socket.close();
  });

  it('answers ping with pong and rejects junk frames with BAD_REQUEST', async () => {
    const student = await h.devLogin('sam@example.com', 'Sam Student', 'student');
    const socket = await openAuthedSocket(h.wsUrl, student.token);

    socket.send({ type: 'ping' });
    assert.deepEqual(await socket.next(), { type: 'pong' });

    socket.ws.send('this is not json');
    assert.equal((await socket.next('error')).code, 'BAD_REQUEST');

    socket.send({ type: 'no-such-type' });
    assert.equal((await socket.next('error')).code, 'BAD_REQUEST');

    socket.send({ type: 'subscribe' });
    assert.equal((await socket.next('error')).code, 'BAD_REQUEST');

    socket.ws.send(JSON.stringify(['not', 'an', 'object']));
    assert.equal((await socket.next('error')).code, 'BAD_REQUEST');

    // Still alive after all that.
    socket.send({ type: 'ping' });
    assert.deepEqual(await socket.next(), { type: 'pong' });
    socket.close();
  });
});

describe('WebSocket subscriptions and broadcasts', () => {
  let h: Harness;
  let teacher: { token: string; user: any };
  let student: { token: string; user: any };
  let outsider: { token: string; user: any };
  let classId: string;
  let joinCode: string;
  let teacherSocket: TestSocket;
  let studentSocket: TestSocket;

  before(async () => {
    h = await startHarness();
    teacher = await h.devLogin('teacher@example.com', 'Terry Teacher', 'teacher');
    student = await h.devLogin('sam@example.com', 'Sam Student', 'student');
    outsider = await h.devLogin('nobody@example.com', 'No Body', 'student');
    const created = await h.req('POST', '/classes', {
      token: teacher.token,
      body: { name: 'Algebra II' },
    });
    classId = created.body.id;
    joinCode = created.body.joinCode;
    await h.req('POST', '/classes/join', { token: student.token, body: { code: joinCode } });

    teacherSocket = await openAuthedSocket(h.wsUrl, teacher.token);
    studentSocket = await openAuthedSocket(h.wsUrl, student.token);
    for (const s of [teacherSocket, studentSocket]) {
      s.send({ type: 'subscribe', classId });
      assert.deepEqual(await s.next('subscribed'), { type: 'subscribed', classId });
    }
  });

  after(async () => {
    teacherSocket.close();
    studentSocket.close();
    await h.close();
  });

  it('refuses to subscribe a non-member and keeps the socket open', async () => {
    const socket = await openAuthedSocket(h.wsUrl, outsider.token);
    socket.send({ type: 'subscribe', classId });
    const frame = await socket.next('error');
    assert.equal(frame.code, 'FORBIDDEN');
    assert.equal(typeof frame.message, 'string');
    assert.equal(socket.ws.readyState, WebSocket.OPEN, 'socket stays open');
    socket.send({ type: 'ping' });
    assert.deepEqual(await socket.next(), { type: 'pong' });
    socket.close();
  });

  it('delivers message.created to every subscriber including the author', async () => {
    const posted = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'anyone there?' },
    });
    assert.equal(posted.status, 201);

    for (const s of [teacherSocket, studentSocket]) {
      const frame = await s.next('message.created');
      assert.equal(frame.classId, classId);
      assert.equal(frame.message.id, posted.body.id);
      assert.equal(frame.message.body, 'anyone there?');
      assert.equal(frame.message.myVote, 0, 'broadcasts always carry myVote 0');
      assert.deepEqual(frame.message.replies, [], 'top-level broadcasts carry replies: []');
      assert.equal(frame.message.author.roleInClass, 'student');
    }
  });

  it('delivers a reply broadcast without a replies key', async () => {
    const parent = await h.req('POST', `/classes/${classId}/messages`, {
      token: teacher.token,
      body: { body: 'thread root' },
    });
    await teacherSocket.next('message.created');
    await studentSocket.next('message.created');

    const reply = await h.req('POST', `/classes/${classId}/messages`, {
      token: teacher.token,
      body: { body: 'a reply', parentId: parent.body.id },
    });
    assert.equal(reply.status, 201);
    for (const s of [teacherSocket, studentSocket]) {
      const frame = await s.next('message.created');
      assert.equal(frame.message.id, reply.body.id);
      assert.equal(frame.message.parentId, parent.body.id);
      assert.equal('replies' in frame.message, false);
    }
  });

  it('delivers vote.updated to every subscriber', async () => {
    const posted = await h.req('POST', `/classes/${classId}/messages`, {
      token: teacher.token,
      body: { body: 'vote here' },
    });
    await teacherSocket.next('message.created');
    await studentSocket.next('message.created');

    const vote = await h.req('PUT', `/messages/${posted.body.id}/vote`, {
      token: student.token,
      body: { value: 1 },
    });
    assert.equal(vote.status, 200);
    for (const s of [teacherSocket, studentSocket]) {
      const frame = await s.next('vote.updated');
      assert.deepEqual(frame, {
        type: 'vote.updated',
        classId,
        messageId: posted.body.id,
        upvotes: 1,
        downvotes: 0,
        score: 1,
      });
    }
  });

  it('delivers message.deleted to every subscriber', async () => {
    const posted = await h.req('POST', `/classes/${classId}/messages`, {
      token: student.token,
      body: { body: 'delete me' },
    });
    await teacherSocket.next('message.created');
    await studentSocket.next('message.created');

    const del = await h.req('DELETE', `/messages/${posted.body.id}`, { token: student.token });
    assert.equal(del.status, 204);
    for (const s of [teacherSocket, studentSocket]) {
      assert.deepEqual(await s.next('message.deleted'), {
        type: 'message.deleted',
        classId,
        messageId: posted.body.id,
      });
    }
  });

  it('delivers class.updated without joinCode or myRole', async () => {
    const res = await h.req('PATCH', `/classes/${classId}`, {
      token: teacher.token,
      body: { chatMode: 'react_only' },
    });
    assert.equal(res.status, 200);
    for (const s of [teacherSocket, studentSocket]) {
      const frame = await s.next('class.updated');
      assert.equal(frame.classId, classId);
      assert.equal(frame.class.chatMode, 'react_only');
      assert.equal('joinCode' in frame.class, false, 'never broadcast the join code');
      assert.equal('myRole' in frame.class, false);
      assert.equal(frame.class.ownerName, 'Terry Teacher');
    }
    await h.req('PATCH', `/classes/${classId}`, {
      token: teacher.token,
      body: { chatMode: 'open' },
    });
    await teacherSocket.next('class.updated');
    await studentSocket.next('class.updated');
  });

  it('delivers member.joined without an email', async () => {
    const joiner = await h.devLogin('newbie@example.com', 'New Bie', 'student');
    const res = await h.req('POST', '/classes/join', {
      token: joiner.token,
      body: { code: joinCode },
    });
    assert.equal(res.status, 200);
    for (const s of [teacherSocket, studentSocket]) {
      const frame = await s.next('member.joined');
      assert.equal(frame.classId, classId);
      assert.equal(frame.member.id, joiner.user.id);
      assert.equal(frame.member.name, 'New Bie');
      assert.equal(frame.member.roleInClass, 'student');
      assert.equal('email' in frame.member, false, 'never broadcast member emails');
    }
  });

  it('stops delivering after unsubscribe', async () => {
    studentSocket.send({ type: 'unsubscribe', classId });
    await sleep(50);
    const posted = await h.req('POST', `/classes/${classId}/messages`, {
      token: teacher.token,
      body: { body: 'after unsubscribe' },
    });
    assert.equal(posted.status, 201);
    const frame = await teacherSocket.next('message.created');
    assert.equal(frame.message.id, posted.body.id);

    await assert.rejects(
      () => studentSocket.next('message.created', 300),
      /timed out/,
      'unsubscribed socket receives nothing',
    );
  });

  it('does not deliver a class the socket never subscribed to', async () => {
    const other = await h.req('POST', '/classes', {
      token: teacher.token,
      body: { name: 'Unwatched Class' },
    });
    const posted = await h.req('POST', `/classes/${other.body.id}/messages`, {
      token: teacher.token,
      body: { body: 'silence' },
    });
    assert.equal(posted.status, 201);
    await assert.rejects(() => teacherSocket.next('message.created', 300), /timed out/);
  });
});
