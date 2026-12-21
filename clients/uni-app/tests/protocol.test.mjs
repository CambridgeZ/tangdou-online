import assert from 'node:assert/strict';
import test from 'node:test';
import {
  applyKickFromBottom,
  BEANS_PER_COLOR,
  COLORS,
  decodeServerPacket,
  describeErrorCode,
  generateRandomRoomCode,
  isValidArrangement,
  isValidRoomCode,
  makePresetArrangement,
  moveBeanInsert,
  otherSeat,
  PROTOCOL_BUILD,
  QUEUE_LENGTH,
  sanitizeRoomCode,
} from '../src/core/protocol.ts';

test('sanitizeRoomCode & isValidRoomCode handle raw codes and URLs', () => {
  assert.equal(sanitizeRoomCode('ab12cd'), 'AB12CD');
  assert.equal(sanitizeRoomCode('  https://example.com/?room=xy98zk&foo=1 '), 'XY98ZK');
  assert.equal(sanitizeRoomCode('a-b_1 2'), 'AB12');
  assert.equal(isValidRoomCode('AB12CD'), true);
  assert.equal(isValidRoomCode('AB1'), false);
  assert.equal(isValidRoomCode('AB12CD345'), false);

  const generated = generateRandomRoomCode();
  assert.equal(generated.length, 6);
  assert.equal(isValidRoomCode(generated), true);
});

test('makePresetArrangement produces valid 25-bean arrangements', () => {
  for (const kind of ['shuffle', 'rainbow', 'grouped']) {
    const queue = makePresetArrangement(kind);
    assert.equal(queue.length, QUEUE_LENGTH);
    assert.equal(isValidArrangement(queue), true);
    for (const color of COLORS) {
      assert.equal(queue.filter(c => c === color).length, BEANS_PER_COLOR);
    }
  }
  assert.equal(isValidArrangement(['red']), false);
});

test('moveBeanInsert shifts bean without losing count', () => {
  const queue = makePresetArrangement('grouped');
  const moved = moveBeanInsert(queue, 0, 10);
  assert.equal(moved.length, QUEUE_LENGTH);
  assert.equal(isValidArrangement(moved), true);
  assert.equal(moved[10], 'red');
  assert.deepEqual(moveBeanInsert(queue, 3, 3), queue);
});

test('applyKickFromBottom kicks first matching color and everything before it', () => {
  const queue = ['red', 'green', 'blue', 'yellow', 'blue'];
  const hit = applyKickFromBottom(queue, 'blue');
  assert.equal(hit.hit, true);
  assert.equal(hit.hitIndex, 2);
  assert.equal(hit.kickedCount, 3);
  assert.deepEqual(hit.kicked, ['red', 'green', 'blue']);
  assert.deepEqual(hit.remaining, ['yellow', 'blue']);

  const miss = applyKickFromBottom(queue, 'brown');
  assert.equal(miss.hit, false);
  assert.equal(miss.hitIndex, -1);
  assert.equal(miss.kickedCount, 0);
  assert.deepEqual(miss.remaining, queue);
});

test('decodeServerPacket validates marker, room, and monotonic seq', () => {
  const welcome = decodeServerPacket(
    JSON.stringify({
      type: 'welcome',
      marker: PROTOCOL_BUILD,
      room: 'CANDY1',
      role: 'p1',
      resume_token: 'tok',
      rules: {},
    }),
    '',
    0,
  );
  assert.ok(welcome && welcome.type === 'welcome');

  const wrongMarker = decodeServerPacket(
    JSON.stringify({ type: 'state', marker: 'other', room: 'CANDY1', seq: 1, phase: 'lobby' }),
    'CANDY1',
    0,
  );
  assert.equal(wrongMarker, null);

  const staleState = decodeServerPacket(
    JSON.stringify({ type: 'state', marker: PROTOCOL_BUILD, room: 'CANDY1', seq: 5, phase: 'lobby' }),
    'CANDY1',
    5,
  );
  assert.equal(staleState, null);

  const validState = decodeServerPacket(
    JSON.stringify({ type: 'state', marker: PROTOCOL_BUILD, room: 'CANDY1', seq: 6, phase: 'prep' }),
    'CANDY1',
    5,
  );
  assert.ok(validState && validState.type === 'state' && validState.seq === 6);
});

test('otherSeat & describeErrorCode return expected values', () => {
  assert.equal(otherSeat('p1'), 'p2');
  assert.equal(otherSeat('p2'), 'p1');
  assert.match(describeErrorCode('invalid_arrangement'), /25/);
  assert.match(describeErrorCode('voice_peer_offline'), /离线/);
});
