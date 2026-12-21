import assert from 'node:assert/strict';
import test from 'node:test';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { WebSocket } from 'ws';
import {
  MARKER,
  COLORS,
  isValidArrangement,
  applyKickFromBottom,
  resolveRpsWinner,
  resolveRpsTimeout,
  findQuickMatchRoom,
} from './authoritative_server.mjs';

async function startServer(extraEnv = {}) {
  const child = spawn(process.execPath, ['authoritative_server.mjs'], {
    cwd: import.meta.dirname,
    env: {
      ...process.env,
      HOST: '127.0.0.1',
      PORT: '0',
      RPS_REVEAL_MS: '250',
      STATE_SNAPSHOT_FILE: 'off',
      ...extraEnv,
    },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let errors = '';
  child.stderr.on('data', chunk => { errors += chunk; });
  const ready = await new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('server startup timeout: ' + errors)), 10000);
    child.once('exit', code => { clearTimeout(timer); reject(new Error('server exit ' + code + ': ' + errors)); });
    let output = '';
    child.stdout.on('data', chunk => {
      output += chunk;
      if (output.includes('\n')) {
        try {
          const value = JSON.parse(output.split('\n')[0]);
          clearTimeout(timer);
          resolve(value);
        } catch (error) { reject(error); }
      }
    });
  }).catch(error => { child.kill(); throw error; });
  return { child, port: ready.port, url: `ws://127.0.0.1:${ready.port}/ws` };
}

async function openClient(url, room, { name = '', resume = '', mode = '' } = {}) {
  const params = new URLSearchParams();
  if (mode) params.set('mode', mode);
  else params.set('room', room);
  if (name) params.set('name', name);
  if (resume) params.set('resume', resume);
  const ws = new WebSocket(`${url}?${params.toString()}`);
  const messages = [];
  const waiters = new Set();
  ws.on('error', () => {});
  ws.on('message', bytes => {
    const value = JSON.parse(bytes.toString());
    messages.push(value);
    if (messages.length > 200) messages.shift();
    for (const waiter of waiters) {
      if (waiter.predicate(value)) {
        waiters.delete(waiter);
        clearTimeout(waiter.timer);
        waiter.resolve(value);
      }
    }
  });
  function wait(predicate, timeoutMs = 6000) {
    const existing = messages.find(predicate);
    if (existing) return Promise.resolve(existing);
    return new Promise((resolve, reject) => {
      const waiter = {
        predicate,
        resolve,
        timer: setTimeout(() => { waiters.delete(waiter); reject(new Error('packet timeout')); }, timeoutMs),
      };
      waiters.add(waiter);
    });
  }
  function waitNext(predicate, timeoutMs = 6000) {
    const startLen = messages.length;
    return new Promise((resolve, reject) => {
      const wrapped = v => predicate(v);
      for (let i = startLen; i < messages.length; i += 1) {
        if (wrapped(messages[i])) { resolve(messages[i]); return; }
      }
      const waiter = {
        predicate: wrapped,
        resolve,
        timer: setTimeout(() => { waiters.delete(waiter); reject(new Error('next packet timeout')); }, timeoutMs),
      };
      waiters.add(waiter);
    });
  }
  const welcome = await wait(v => v.type === 'welcome');
  return {
    ws,
    welcome,
    messages,
    wait,
    waitNext,
    send: payload => ws.send(JSON.stringify(payload)),
  };
}

function makeGroupedQueue(order = COLORS) {
  const arr = [];
  for (const c of order) {
    for (let i = 0; i < 5; i += 1) arr.push(c);
  }
  return arr;
}

test('pure game rules: arrangement validation, kick-from-bottom & shift, and RPS', () => {
  assert.equal(isValidArrangement(makeGroupedQueue()), true);
  assert.equal(isValidArrangement(makeGroupedQueue().slice(0, 24)), false);
  const bad = makeGroupedQueue();
  bad[0] = 'green'; // 4 red, 6 green
  assert.equal(isValidArrangement(bad), false);

  // Kick from bottom (index 0): find first 'blue', kick it and everything before it, shift remaining forward
  const q = ['red', 'yellow', 'blue', 'green', 'blue', 'brown'];
  const r1 = applyKickFromBottom(q, 'blue');
  assert.equal(r1.hit, true);
  assert.equal(r1.hitIndex, 2);
  assert.deepEqual(r1.kicked, ['red', 'yellow', 'blue']);
  assert.deepEqual(r1.remaining, ['green', 'blue', 'brown']);

  // Miss when color does not exist
  const r2 = applyKickFromBottom(r1.remaining, 'red');
  assert.equal(r2.hit, false);
  assert.deepEqual(r2.kicked, []);
  assert.deepEqual(r2.remaining, ['green', 'blue', 'brown']);

  assert.equal(resolveRpsWinner('rock', 'scissors'), 'p1');
  assert.equal(resolveRpsWinner('scissors', 'paper'), 'p1');
  assert.equal(resolveRpsWinner('paper', 'rock'), 'p1');
  assert.equal(resolveRpsWinner('rock', 'rock'), 'tie');
  assert.equal(resolveRpsWinner('rock', 'paper'), 'p2');

  // RPS timeout rules: side that failed to pick within 10s automatically loses; both empty -> tie rematch
  assert.deepEqual(resolveRpsTimeout('rock', ''), { winner: 'p1', loser: 'p2', timedOutSides: ['p2'] });
  assert.deepEqual(resolveRpsTimeout('', 'paper'), { winner: 'p2', loser: 'p1', timedOutSides: ['p1'] });
  assert.deepEqual(resolveRpsTimeout('', ''), { winner: 'tie', loser: '', timedOutSides: ['p1', 'p2'] });
  assert.deepEqual(resolveRpsTimeout('scissors', 'paper'), { winner: 'p1', loser: 'p2', timedOutSides: [] });
});

test('full match lifecycle: lobby -> secret prep -> RPS tie & winner -> blind battle -> grand reveal -> rematch', { timeout: 25000 }, async () => {
  const { child, url, port } = await startServer();
  const clients = [];
  const connect = async (...args) => { const c = await openClient(url, ...args); clients.push(c); return c; };
  try {
    // Health & bootstrap check
    const health = await (await fetch(`http://127.0.0.1:${port}/healthz`)).json();
    assert.equal(health.ok, true);
    assert.equal(health.marker, MARKER);
    const boot = await (await fetch(`http://127.0.0.1:${port}/multiplayer/bootstrap.json`)).json();
    assert.equal(boot.build, MARKER);
    assert.equal(boot.signalingUrl, `ws://127.0.0.1:${port}/ws`);

    const p1 = await connect('CANDY1', { name: '小红豆' });
    const p2 = await connect('CANDY1', { name: '小蓝豆' });
    const spec = await connect('CANDY1');
    const other = await connect('ROOM99', { name: '路人甲' });

    assert.equal(p1.welcome.role, 'p1');
    assert.equal(p2.welcome.role, 'p2');
    assert.equal(spec.welcome.role, 'spectator');
    assert.equal(other.welcome.role, 'p1');

    // Lobby ready -> prep
    p1.send({ type: 'set_lobby_ready', ready: true });
    p2.send({ type: 'set_lobby_ready', ready: true });
    const p1Prep = await p1.wait(m => m.type === 'state' && m.phase === 'prep');
    const p2Prep = await p2.wait(m => m.type === 'state' && m.phase === 'prep');
    const specPrep = await spec.wait(m => m.type === 'state' && m.phase === 'prep');
    assert.equal(p1Prep.prep.your_queue.length, 25);
    assert.equal(p2Prep.prep.your_queue.length, 25);
    assert.deepEqual(specPrep.prep.your_queue, []); // Spectator never sees hidden queues

    // Invalid arrangement rejected
    p1.send({ type: 'update_arrangement', queue: ['red'] });
    const errMsg = await p1.wait(m => m.type === 'error' && m.code === 'invalid_arrangement');
    assert.equal(errMsg.code, 'invalid_arrangement');

    // Valid custom arrangements:
    // p1 queue: 5 red, 5 green, 5 blue, 5 yellow, 5 brown
    // p2 queue: 5 brown, 5 yellow, 5 blue, 5 green, 5 red
    // Notice: If p1 attacks 'red' on p2, p2's FIRST 'red' is at index 20 -> kicks 21 beans (leaving 4 reds),
    // then 4 more 'red' attacks empty p2 completely!
    const q1 = makeGroupedQueue(['red', 'green', 'blue', 'yellow', 'brown']);
    const q2 = makeGroupedQueue(['brown', 'yellow', 'blue', 'green', 'red']);
    p1.send({ type: 'lock_arrangement', queue: q1 });
    p2.send({ type: 'lock_arrangement', queue: q2 });

    // Enter RPS
    await p1.wait(m => m.type === 'state' && m.phase === 'rps');
    await p2.wait(m => m.type === 'state' && m.phase === 'rps');

    // Round 1: Tie (rock vs rock), verify opponent choice hidden before both pick
    p1.send({ type: 'rps_pick', choice: 'rock' });
    const p2SawPick = await p2.wait(m => m.type === 'state' && m.phase === 'rps' && m.players.p1.rps_picked === true);
    assert.equal(p2SawPick.rps.reveal, null);
    assert.equal(p2SawPick.rps.your_choice, '');
    p2.send({ type: 'rps_pick', choice: 'rock' });
    const tieReveal = await p1.wait(m => m.type === 'state' && m.phase === 'rps' && m.rps.reveal?.winner === 'tie');
    assert.deepEqual(tieReveal.rps.reveal.choices, { p1: 'rock', p2: 'rock' });

    // Wait for Round 2 tiebreaker
    await p1.wait(m => m.type === 'state' && m.phase === 'rps' && m.rps.round === 2 && m.rps.reveal === null);
    p1.send({ type: 'rps_pick', choice: 'scissors' });
    p2.send({ type: 'rps_pick', choice: 'paper' }); // p1 wins RPS!

    const b1 = await p1.wait(m => m.type === 'state' && m.phase === 'battle');
    const b2 = await p2.wait(m => m.type === 'state' && m.phase === 'battle');
    assert.equal(b1.battle.first_turn, 'p1');
    assert.equal(b1.battle.current_turn, 'p1');
    assert.equal(b2.battle.current_turn, 'p1');

    // Out-of-turn attack ignored
    p2.send({ type: 'attack_pick', color: 'brown' });

    // Turn 1: p1 picks 'red' (hits p2 index 20 -> kicks 21 beans secretly!)
    p1.send({ type: 'attack_pick', color: 'red' });
    const afterT1P1 = await p1.wait(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === 2);
    const afterT1P2 = await p2.wait(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === 2);
    const afterT1Spec = await spec.wait(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === 2);

    // ASYMMETRIC FOG-OF-WAR ASSERTIONS:
    // 1) Attacker (p1) STILL knows nothing about their attack's effect or p2's remaining queue!
    assert.equal(afterT1P1.reveal, undefined);
    assert.deepEqual(afterT1P1.battle.your_attacks, [{ turn: 1, color: 'red', timed_out: false }]);
    assert.equal('kicked_count' in afterT1P1.battle.your_attacks[0], false);
    assert.equal('hit' in afterT1P1.battle.your_attacks[0], false);
    assert.equal(afterT1P1.battle.your_remaining, 25);
    assert.deepEqual(afterT1P1.battle.your_queue, q1);
    assert.deepEqual(afterT1P1.battle.your_incoming, []);
    assert.equal(JSON.stringify(afterT1P1).includes('"kicked_count"'), false);
    assert.equal(JSON.stringify(afterT1P1).includes('"removed_count"'), false);

    // 2) Defender (p2) IMMEDIATELY sees which of their own beans vanished and their shifted remaining queue!
    assert.equal(afterT1P2.reveal, undefined);
    assert.deepEqual(afterT1P2.battle.your_attacks, []);
    assert.deepEqual(afterT1P2.battle.turn_timeline, [{ turn: 1, attacker: 'p1', timed_out: false }]);
    assert.equal('color' in afterT1P2.battle.turn_timeline[0], false);
    assert.equal(afterT1P2.battle.your_remaining, 4);
    assert.deepEqual(afterT1P2.battle.your_queue, ['red', 'red', 'red', 'red']);
    assert.equal(afterT1P2.battle.your_incoming.length, 1);
    assert.equal(afterT1P2.battle.your_incoming[0].turn, 1);
    assert.equal(afterT1P2.battle.your_incoming[0].hit, true);
    assert.equal(afterT1P2.battle.your_incoming[0].hit_index, 20);
    assert.equal(afterT1P2.battle.your_incoming[0].removed_count, 21);
    assert.deepEqual(afterT1P2.battle.your_incoming[0].removed_beans, q2.slice(0, 21));
    assert.deepEqual(afterT1P2.battle.your_incoming[0].before_queue, q2);
    assert.equal('color' in afterT1P2.battle.your_incoming[0], false);

    // 3) Spectator still sees neither queue nor damage before reveal
    assert.deepEqual(afterT1Spec.battle.your_queue, []);
    assert.deepEqual(afterT1Spec.battle.your_incoming, []);
    assert.equal(afterT1Spec.battle.your_remaining, 0);

    // Reconnect mid-battle with resume_token
    const closedOld = once(p1.ws, 'close');
    const p1Resumed = await connect('CANDY1', { resume: p1.welcome.resume_token });
    assert.equal(p1Resumed.welcome.role, 'p1');
    assert.equal((await closedOld)[0], 4001);
    const resumedState = await p1Resumed.wait(m => m.type === 'state' && m.phase === 'battle');
    assert.equal(resumedState.battle.turn_number, 2);
    assert.deepEqual(resumedState.battle.your_initial_queue, q1);

    // Play out remaining turns: p2 keeps picking 'red' (slowly 1 bean per turn), p1 picks 'red' 4 more times to win!
    for (let step = 0; step < 4; step += 1) {
      const turnForP2 = 2 + step * 2;
      p2.send({ type: 'attack_pick', color: 'red' });
      await p1Resumed.wait(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === turnForP2 + 1);
      p1Resumed.send({ type: 'attack_pick', color: 'red' });
      if (step < 3) {
        await p2.wait(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === turnForP2 + 2);
      }
    }

    // GRAND REVEAL on finish!
    const fin1 = await p1Resumed.wait(m => m.type === 'state' && m.phase === 'finished');
    const fin2 = await p2.wait(m => m.type === 'state' && m.phase === 'finished');
    assert.equal(fin1.reveal.winner, 'p1');
    assert.equal(fin2.reveal.winner, 'p1');
    assert.deepEqual(fin1.reveal.initial_queues.p1, q1);
    assert.deepEqual(fin1.reveal.initial_queues.p2, q2);
    assert.deepEqual(fin1.reveal.final_queues.p2, []);
    assert.equal(fin1.reveal.final_queues.p1.length, 21); // p2 hit 4 red beans at indices 0..3
    assert.equal(fin1.reveal.battle_log.length, 9);
    assert.equal(fin1.reveal.battle_log[0].kicked_count, 21);
    assert.equal(fin1.reveal.stats.p1.max_kick, 21);
    assert.equal(fin1.reveal.stats.p1.total_kicked, 25);

    // Room isolation check
    const otherState = await other.wait(m => m.type === 'state');
    assert.equal(otherState.phase, 'lobby');
    assert.equal(otherState.players.p2.occupied, false);

    // Rematch flow -> straight back into prep!
    p1Resumed.send({ type: 'rematch_ready', ready: true });
    p2.send({ type: 'rematch_ready', ready: true });
    const rematchPrep = await p1Resumed.wait(m => m.type === 'state' && m.phase === 'prep' && m.match_number === 2);
    assert.equal(rematchPrep.prep.your_queue.length, 25);
  } finally {
    for (const c of clients) c.ws.terminate();
    child.kill('SIGTERM');
    await once(child, 'exit');
  }
});

test('prep phase auto-locks arrangements when countdown expires', { timeout: 15000 }, async () => {
  const { child, url } = await startServer({ PREP_DURATION_MS: '2000' });
  const clients = [];
  try {
    const p1 = await openClient(url, 'AUTO1', { name: '甲' }); clients.push(p1);
    const p2 = await openClient(url, 'AUTO1', { name: '乙' }); clients.push(p2);
    p1.send({ type: 'set_lobby_ready', ready: true });
    p2.send({ type: 'set_lobby_ready', ready: true });
    await p1.wait(m => m.type === 'state' && m.phase === 'prep');
    // Neither locks; after 2s server auto-locks both and moves to RPS!
    const rpsState = await p1.wait(m => m.type === 'state' && m.phase === 'rps', 5000);
    assert.equal(rpsState.players.p1.arrangement_locked, true);
    assert.equal(rpsState.players.p2.arrangement_locked, true);
  } finally {
    for (const c of clients) c.ws.terminate();
    child.kill('SIGTERM');
    await once(child, 'exit');
  }
});

test('voice call lifecycle: invite, reject, cancel, accept, WebRTC signaling relay, mute, rematch persistence, hangup, timeout & disconnect', { timeout: 20000 }, async () => {
  const { child, url } = await startServer({ VOICE_RING_TIMEOUT_MS: '1200' });
  const clients = [];
  const connect = async (...args) => { const c = await openClient(url, ...args); clients.push(c); return c; };
  try {
    const p1 = await connect('VOICE1', { name: '豆豆甲' });
    // Opponent not joined yet -> voice_peer_offline
    p1.send({ type: 'voice_invite' });
    const offlineErr = await p1.wait(m => m.type === 'error' && m.code === 'voice_peer_offline');
    assert.equal(offlineErr.code, 'voice_peer_offline');

    const p2 = await connect('VOICE1', { name: '豆豆乙' });
    const spec = await connect('VOICE1');
    await p1.wait(m => m.type === 'state' && m.both_connected === true);

    // 1. Invite -> ringing -> reject
    p1.send({ type: 'voice_invite' });
    const ring1 = await p2.wait(m => m.type === 'state' && m.voice?.status === 'ringing');
    assert.equal(ring1.voice.caller, 'p1');
    assert.equal(ring1.voice.callee, 'p2');
    assert.ok(ring1.voice.call_id.length >= 8);

    p2.send({ type: 'voice_reject', call_id: ring1.voice.call_id });
    const afterReject = await p1.wait(m => m.type === 'state' && m.voice?.status === 'idle' && m.voice?.notice?.kind === 'rejected');
    assert.equal(afterReject.voice.notice.actor, 'p2');

    // 2. Invite -> cancel by caller
    const ring2Promise = p1.waitNext(m => m.type === 'state' && m.voice?.status === 'ringing' && m.voice?.caller === 'p2');
    p2.send({ type: 'voice_invite' });
    const ring2 = await ring2Promise;
    p2.send({ type: 'voice_cancel', call_id: ring2.voice.call_id });
    const afterCancel = await p1.wait(m => m.type === 'state' && m.voice?.status === 'idle' && m.voice?.notice?.kind === 'cancelled');
    assert.equal(afterCancel.voice.notice.actor, 'p2');

    // 3. Invite -> timeout auto-cancel
    const ringTimeoutPromise = p2.waitNext(m => m.type === 'state' && m.voice?.status === 'ringing' && m.voice?.caller === 'p1');
    p1.send({ type: 'voice_invite' });
    const ringTimeout = await ringTimeoutPromise;
    assert.notEqual(ringTimeout.voice.call_id, ring1.voice.call_id);
    const afterTimeout = await p1.wait(m => m.type === 'state' && m.voice?.status === 'idle' && m.voice?.notice?.kind === 'timeout', 4000);
    assert.equal(afterTimeout.voice.notice.kind, 'timeout');

    // 4. Invite -> accept -> active + WebRTC signaling relay (offer / answer / ice) strictly between p1 & p2
    const ring3Promise = p2.waitNext(m => m.type === 'state' && m.voice?.status === 'ringing' && m.voice?.caller === 'p1');
    p1.send({ type: 'voice_invite' });
    const ring3 = await ring3Promise;
    assert.notEqual(ring3.voice.call_id, ringTimeout.voice.call_id);
    p2.send({ type: 'voice_accept', call_id: ring3.voice.call_id });
    const activeP1 = await p1.wait(m => m.type === 'state' && m.voice?.status === 'active' && m.voice?.call_id === ring3.voice.call_id);
    assert.equal(activeP1.voice.caller, 'p1');
    assert.equal(activeP1.voice.callee, 'p2');

    p1.send({ type: 'voice_signal', call_id: ring3.voice.call_id, signal_type: 'offer', sdp: 'v=0\r\no=- 1 1 IN IP4 127.0.0.1\r\n' });
    const gotOffer = await p2.wait(m => m.type === 'voice_signal' && m.signal_type === 'offer');
    assert.equal(gotOffer.from, 'p1');
    assert.equal(gotOffer.call_id, ring3.voice.call_id);
    assert.ok(gotOffer.sdp.startsWith('v=0'));

    p2.send({ type: 'voice_signal', call_id: ring3.voice.call_id, signal_type: 'answer', sdp: 'v=0\r\no=- 2 2 IN IP4 127.0.0.1\r\n' });
    const gotAnswer = await p1.wait(m => m.type === 'voice_signal' && m.signal_type === 'answer');
    assert.equal(gotAnswer.from, 'p2');

    p1.send({ type: 'voice_signal', call_id: ring3.voice.call_id, signal_type: 'ice', candidate: { candidate: 'candidate:1 1 UDP 2122252543 127.0.0.1 54321 typ host', sdpMid: '0', sdpMLineIndex: 0 } });
    const gotIce = await p2.wait(m => m.type === 'voice_signal' && m.signal_type === 'ice');
    assert.equal(gotIce.from, 'p1');
    assert.ok(gotIce.candidate.candidate.includes('typ host'));

    // Spectator never receives private voice_signal packets
    assert.equal(spec.messages.some(m => m.type === 'voice_signal'), false);

    // 5. Mic mute synced across players
    p1.send({ type: 'voice_mute', muted: true });
    const mutedState = await p2.wait(m => m.type === 'state' && m.voice?.status === 'active' && m.voice?.muted?.p1 === true);
    assert.equal(mutedState.voice.muted.p2, false);

    // 6. Voice call stays active when transitioning lobby -> prep!
    p1.send({ type: 'set_lobby_ready', ready: true });
    p2.send({ type: 'set_lobby_ready', ready: true });
    const prepWithVoice = await p1.wait(m => m.type === 'state' && m.phase === 'prep');
    assert.equal(prepWithVoice.voice.status, 'active');
    assert.equal(prepWithVoice.voice.call_id, ring3.voice.call_id);

    // 7. Hangup cleanly ends call
    p2.send({ type: 'voice_hangup', call_id: ring3.voice.call_id });
    const afterHangup = await p1.wait(m => m.type === 'state' && m.voice?.status === 'idle' && m.voice?.notice?.kind === 'ended');
    assert.equal(afterHangup.voice.notice.actor, 'p2');

    // 8. Simultaneous invite glare connects immediately, and disconnect cleans up active call
    const glareRingPromise = p2.waitNext(m => m.type === 'state' && m.voice?.status === 'ringing' && m.voice?.caller === 'p1');
    p1.send({ type: 'voice_invite' });
    const glareRing = await glareRingPromise;
    assert.notEqual(glareRing.voice.call_id, ring3.voice.call_id);
    p2.send({ type: 'voice_invite' });
    await p1.wait(m => m.type === 'state' && m.voice?.status === 'active' && m.voice?.call_id === glareRing.voice.call_id);

    p2.ws.close(1000, 'bye');
    const afterPeerLeft = await p1.wait(m => m.type === 'state' && m.voice?.status === 'idle' && m.voice?.notice?.kind === 'peer_offline');
    assert.equal(afterPeerLeft.voice.notice.actor, 'p2');
  } finally {
    for (const c of clients) c.ws.terminate();
    child.kill('SIGTERM');
    await once(child, 'exit');
  }
});

test('battle turn timeout forfeits current turn without kicking beans and passes turn cleanly', { timeout: 15000 }, async () => {
  const { child, url } = await startServer({ TURN_DURATION_MS: '1200' });
  const clients = [];
  try {
    const p1 = await openClient(url, 'TIME1', { name: '快豆' }); clients.push(p1);
    const p2 = await openClient(url, 'TIME1', { name: '慢豆' }); clients.push(p2);
    assert.equal(p1.welcome.rules.turn_duration_ms, 1200);
    p1.send({ type: 'set_lobby_ready', ready: true });
    p2.send({ type: 'set_lobby_ready', ready: true });
    await p1.wait(m => m.type === 'state' && m.phase === 'prep');
    const q1 = makeGroupedQueue(['red', 'green', 'blue', 'yellow', 'brown']);
    const q2 = makeGroupedQueue(['brown', 'yellow', 'blue', 'green', 'red']);
    p1.send({ type: 'lock_arrangement', queue: q1 });
    p2.send({ type: 'lock_arrangement', queue: q2 });
    await p1.wait(m => m.type === 'state' && m.phase === 'rps');
    p1.send({ type: 'rps_pick', choice: 'rock' });
    p2.send({ type: 'rps_pick', choice: 'scissors' }); // p1 goes first

    const startBattle = await p1.wait(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === 1);
    assert.equal(startBattle.battle.current_turn, 'p1');
    assert.equal(startBattle.battle.turn_duration_ms, 1200);
    assert.equal(startBattle.battle.turn_remaining_ms > 0 && startBattle.battle.turn_remaining_ms <= 1200, true);

    // p1 does nothing for 1.2s -> server auto-forfeits turn 1 and hands turn 2 to p2!
    const afterToP1 = await p1.wait(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === 2, 4000);
    const afterToP2 = await p2.wait(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === 2, 4000);
    assert.equal(afterToP1.event.kind, 'turn_timeout');
    assert.equal(afterToP1.event.actor, 'p1');
    assert.equal(afterToP1.battle.current_turn, 'p2');
    assert.deepEqual(afterToP1.battle.your_attacks, [{ turn: 1, color: '', timed_out: true }]);
    assert.equal(afterToP2.battle.your_remaining, 25);
    assert.deepEqual(afterToP2.battle.your_queue, q2);
    assert.equal(afterToP2.battle.your_incoming[0].timed_out, true);
    assert.equal(afterToP2.battle.your_incoming[0].removed_count, 0);
    assert.deepEqual(afterToP2.battle.turn_timeline, [{ turn: 1, attacker: 'p1', timed_out: true }]);
    assert.equal(afterToP2.battle.turn_remaining_ms > 200, true);
  } finally {
    for (const c of clients) c.ws.terminate();
    child.kill('SIGTERM');
    await once(child, 'exit');
  }
});

test('RPS 10s time limit: double timeout rematches, single timeout auto-forfeits to opponent, disconnect pauses timer', { timeout: 20000 }, async () => {
  const { child, url } = await startServer({ RPS_DURATION_MS: '1200', RPS_REVEAL_MS: '250' });
  const clients = [];
  try {
    const p1 = await openClient(url, 'RPST1', { name: '快拳豆' }); clients.push(p1);
    const p2 = await openClient(url, 'RPST1', { name: '慢拳豆' }); clients.push(p2);
    assert.equal(p1.welcome.rules.rps_duration_ms, 1200);

    p1.send({ type: 'set_lobby_ready', ready: true });
    p2.send({ type: 'set_lobby_ready', ready: true });
    await p1.wait(m => m.type === 'state' && m.phase === 'prep');
    const q1 = makeGroupedQueue(['red', 'green', 'blue', 'yellow', 'brown']);
    const q2 = makeGroupedQueue(['brown', 'yellow', 'blue', 'green', 'red']);
    p1.send({ type: 'lock_arrangement', queue: q1 });
    p2.send({ type: 'lock_arrangement', queue: q2 });

    const rpsStart = await p1.wait(m => m.type === 'state' && m.phase === 'rps' && m.rps.round === 1);
    assert.equal(rpsStart.rps.duration_ms, 1200);
    assert.equal(rpsStart.rps.remaining_ms > 0 && rpsStart.rps.remaining_ms <= 1200, true);
    assert.equal(rpsStart.rps.timer_paused, false);

    // Round 1: neither side picks within 1.2s -> double timeout tie -> round 2 rematch with fresh timer!
    const doubleTo = await p1.wait(m => m.type === 'state' && m.phase === 'rps' && m.rps.reveal?.winner === 'tie', 4000);
    assert.equal(doubleTo.event.kind, 'rps_timeout_tie');
    assert.deepEqual(doubleTo.rps.reveal.timed_out_sides, ['p1', 'p2']);
    assert.deepEqual(doubleTo.rps.reveal.choices, { p1: '', p2: '' });

    const round2 = await p1.wait(m => m.type === 'state' && m.phase === 'rps' && m.rps.round === 2 && m.rps.reveal === null, 4000);
    assert.equal(round2.rps.remaining_ms > 200, true);

    // Round 2: p2 disconnects mid-RPS -> timer pauses instead of unfairly forfeiting, then resumes on reconnect!
    p2.ws.close(1000, 'brief drop');
    const pausedSnap = await p1.wait(m => m.type === 'state' && m.phase === 'rps' && m.rps.timer_paused === true, 4000);
    assert.equal(pausedSnap.both_connected, false);
    const p2Resumed = await openClient(url, 'RPST1', { resume: p2.welcome.resume_token }); clients.push(p2Resumed);
    const resumedSnap = await p1.wait(m => m.type === 'state' && m.phase === 'rps' && m.rps.round === 2 && m.rps.timer_paused === false && m.both_connected === true, 4000);
    assert.equal(resumedSnap.rps.reveal, null);

    // Round 2: only p1 picks 'rock', p2 makes no move -> p2 automatically loses, p1 wins first turn!
    p1.send({ type: 'rps_pick', choice: 'rock' });
    const forfeitReveal = await p1.wait(m => m.type === 'state' && m.phase === 'rps' && m.rps.round === 2 && m.rps.reveal !== null, 4000);
    assert.equal(forfeitReveal.event.kind, 'rps_timeout_forfeit');
    assert.equal(forfeitReveal.event.actor, 'p2');
    assert.equal(forfeitReveal.rps.reveal.winner, 'p1');
    assert.deepEqual(forfeitReveal.rps.reveal.timed_out_sides, ['p2']);
    assert.deepEqual(forfeitReveal.rps.reveal.choices, { p1: 'rock', p2: '' });

    const battleAfterForfeit = await p2Resumed.wait(m => m.type === 'state' && m.phase === 'battle', 4000);
    assert.equal(battleAfterForfeit.battle.first_turn, 'p1');
    assert.equal(battleAfterForfeit.battle.current_turn, 'p1');
  } finally {
    for (const c of clients) c.ws.terminate();
    child.kill('SIGTERM');
    await once(child, 'exit');
  }
});

test('RPS 10s time limit: p1 timeout auto-forfeits and grants p2 first turn', { timeout: 15000 }, async () => {
  const { child, url } = await startServer({ RPS_DURATION_MS: '1000', RPS_REVEAL_MS: '200' });
  const clients = [];
  try {
    const p1 = await openClient(url, 'RPST2', { name: '挂机豆' }); clients.push(p1);
    const p2 = await openClient(url, 'RPST2', { name: '先手豆' }); clients.push(p2);
    p1.send({ type: 'set_lobby_ready', ready: true });
    p2.send({ type: 'set_lobby_ready', ready: true });
    await p1.wait(m => m.type === 'state' && m.phase === 'prep');
    const q1 = makeGroupedQueue(['red', 'green', 'blue', 'yellow', 'brown']);
    const q2 = makeGroupedQueue(['brown', 'yellow', 'blue', 'green', 'red']);
    p1.send({ type: 'lock_arrangement', queue: q1 });
    p2.send({ type: 'lock_arrangement', queue: q2 });
    await p2.wait(m => m.type === 'state' && m.phase === 'rps');

    // Only p2 picks scissors; p1 does nothing -> p1 auto-loses, p2 goes first
    p2.send({ type: 'rps_pick', choice: 'scissors' });
    const reveal = await p1.wait(m => m.type === 'state' && m.phase === 'rps' && m.rps.reveal !== null, 4000);
    assert.equal(reveal.event.kind, 'rps_timeout_forfeit');
    assert.equal(reveal.event.actor, 'p1');
    assert.equal(reveal.rps.reveal.winner, 'p2');
    assert.deepEqual(reveal.rps.reveal.timed_out_sides, ['p1']);

    const battle = await p2.wait(m => m.type === 'state' && m.phase === 'battle', 4000);
    assert.equal(battle.battle.first_turn, 'p2');
    assert.equal(battle.battle.current_turn, 'p2');
  } finally {
    for (const c of clients) c.ws.terminate();
    child.kill('SIGTERM');
    await once(child, 'exit');
  }
});

test('robustness: prep timer pauses on disconnect, active seats block strangers, keep_waiting / takeover code / claim_win all work', { timeout: 25000 }, async () => {
  const { child, url } = await startServer({
    PREP_DURATION_MS: '2200',
    RECONNECT_GRACE_MS: '1100',
    TAKEOVER_CODE_TTL_MS: '30000',
  });
  const clients = [];
  const connect = async (...args) => { const c = await openClient(url, ...args); clients.push(c); return c; };
  try {
    const p1 = await connect('SAFE1', { name: '守擂豆' });
    const p2 = await connect('SAFE1', { name: '掉线豆' });
    p1.send({ type: 'set_lobby_ready', ready: true });
    p2.send({ type: 'set_lobby_ready', ready: true });
    await p1.wait(m => m.type === 'state' && m.phase === 'prep');

    // p2 drops mid-prep -> prep timer must pause and NOT auto-advance into RPS
    p2.ws.terminate();
    const pausedPrep = await p1.wait(m => m.type === 'state' && m.phase === 'prep' && m.prep?.timer_paused === true, 4000);
    assert.equal(pausedPrep.both_connected, false);
    assert.equal(pausedPrep.offline_recovery.target_side, 'p2');
    assert.equal(pausedPrep.offline_recovery.grace_expired, false);
    assert.equal(pausedPrep.offline_recovery.can_claim_win, false);

    // Attempting claim_win before grace expiry is rejected
    p1.send({ type: 'offline_action', action: 'claim_win' });
    const earlyErr = await p1.wait(m => m.type === 'error' && m.code === 'grace_not_expired', 3000);
    assert.equal(earlyErr.code, 'grace_not_expired');

    // Wait for grace to expire (>1.1s); still in prep (timer paused!), can_claim_win becomes true
    const expiredSnap = await p1.wait(m => m.type === 'state' && m.phase === 'prep' && m.offline_recovery?.grace_expired === true, 4000);
    assert.equal(expiredSnap.offline_recovery.can_claim_win, true);

    // A stranger joining without resume_token MUST become spectator (never hijacks p2!)
    const stranger = await connect('SAFE1', { name: '陌生豆' });
    assert.equal(stranger.welcome.role, 'spectator');
    const strangerState = await stranger.wait(m => m.type === 'state' && m.phase === 'prep');
    assert.equal(strangerState.offline_recovery, null);
    assert.equal(strangerState.takeover_available, false);

    // p1 clicks keep_waiting -> extends grace and clears grace_expired
    p1.send({ type: 'offline_action', action: 'keep_waiting' });
    const extendedSnap = await p1.wait(m => m.type === 'state' && m.event?.kind === 'offline_keep_waiting', 3000);
    assert.equal(extendedSnap.offline_recovery.grace_expired, false);
    assert.equal(extendedSnap.offline_recovery.can_claim_win, false);

    // p1 issues one-time takeover code -> visible ONLY to p1, spectator only sees takeover_available=true
    p1.send({ type: 'offline_action', action: 'issue_takeover' });
    const issuedSnap = await p1.wait(m => m.type === 'state' && Boolean(m.offline_recovery?.takeover_code), 3000);
    const tCode = issuedSnap.offline_recovery.takeover_code;
    assert.equal(/^[A-Z0-9]{6}$/.test(tCode), true);
    const specSawAvail = await stranger.wait(m => m.type === 'state' && m.takeover_available === true, 3000);
    assert.equal(specSawAvail.offline_recovery, null);
    assert.equal(JSON.stringify(specSawAvail).includes(tCode), false);

    // Bad code rejected
    stranger.send({ type: 'claim_takeover', code: 'ZZZZZZ' });
    const badCodeErr = await stranger.wait(m => m.type === 'error' && m.code === 'invalid_takeover_code', 3000);
    assert.equal(badCodeErr.code, 'invalid_takeover_code');

    // Valid one-time code upgrades spectator into p2 with a fresh rotated resume_token
    const newWelcomePromise = stranger.waitNext(m => m.type === 'welcome' && m.role === 'p2', 3000);
    const resumedPrepPromise = p1.waitNext(m => m.type === 'state' && m.phase === 'prep' && m.event?.kind === 'seat_taken_over', 3000);
    stranger.send({ type: 'claim_takeover', code: tCode, name: '换机回归豆' });
    const newWelcome = await newWelcomePromise;
    assert.equal(newWelcome.role, 'p2');
    assert.notEqual(newWelcome.resume_token, p2.welcome.resume_token);

    const resumedPrep = await resumedPrepPromise;
    assert.equal(resumedPrep.both_connected, true);
    assert.equal(resumedPrep.prep.timer_paused, false);
    assert.equal(resumedPrep.players.p2.name, '换机回归豆');
    assert.equal(resumedPrep.offline_recovery, null);

    // Move to battle, drop p2 again, wait for grace expiry, and verify claim_win finishes with opponent_disconnect
    const q1 = makeGroupedQueue(['red', 'green', 'blue', 'yellow', 'brown']);
    const q2 = makeGroupedQueue(['brown', 'yellow', 'blue', 'green', 'red']);
    p1.send({ type: 'lock_arrangement', queue: q1 });
    stranger.send({ type: 'lock_arrangement', queue: q2 });
    await p1.wait(m => m.type === 'state' && m.phase === 'rps');
    p1.send({ type: 'rps_pick', choice: 'rock' });
    stranger.send({ type: 'rps_pick', choice: 'scissors' });
    await p1.wait(m => m.type === 'state' && m.phase === 'battle');

    stranger.ws.terminate();
    await p1.wait(m => m.type === 'state' && m.phase === 'battle' && m.offline_recovery?.can_claim_win === true, 4000);
    p1.send({ type: 'offline_action', action: 'claim_win' });
    const forfeitWin = await p1.wait(m => m.type === 'state' && m.phase === 'finished', 3000);
    assert.equal(forfeitWin.reveal.winner, 'p1');
    assert.equal(forfeitWin.reveal.finish_reason, 'opponent_disconnect');
    assert.deepEqual(forfeitWin.reveal.initial_queues.p1, q1);
    assert.deepEqual(forfeitWin.reveal.initial_queues.p2, q2);
  } finally {
    for (const c of clients) c.ws.terminate();
    child.kill('SIGTERM');
    await once(child, 'exit');
  }
});

test('robustness: server atomic JSON snapshot persists active battle across full server restart', { timeout: 25000 }, async () => {
  const tempDir = mkdtempSync(join(tmpdir(), 'tangdou-snap-'));
  const snapshotFile = join(tempDir, 'rooms_snapshot.json');
  const clients = [];
  let srv1 = null;
  let srv2 = null;
  try {
    srv1 = await startServer({ STATE_SNAPSHOT_FILE: snapshotFile });
    const p1 = await openClient(srv1.url, 'PERS1', { name: '存档甲' }); clients.push(p1);
    const p2 = await openClient(srv1.url, 'PERS1', { name: '存档乙' }); clients.push(p2);
    p1.send({ type: 'set_lobby_ready', ready: true });
    p2.send({ type: 'set_lobby_ready', ready: true });
    await p1.wait(m => m.type === 'state' && m.phase === 'prep');
    const q1 = makeGroupedQueue(['red', 'green', 'blue', 'yellow', 'brown']);
    const q2 = makeGroupedQueue(['brown', 'yellow', 'blue', 'green', 'red']);
    p1.send({ type: 'lock_arrangement', queue: q1 });
    p2.send({ type: 'lock_arrangement', queue: q2 });
    await p1.wait(m => m.type === 'state' && m.phase === 'rps');
    p1.send({ type: 'rps_pick', choice: 'paper' });
    p2.send({ type: 'rps_pick', choice: 'rock' });
    await p1.wait(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === 1);
    p1.send({ type: 'attack_pick', color: 'red' }); // kicks 21 beans of p2, leaving 4 reds
    await p2.wait(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === 2);

    // Restart server #1 cleanly with SIGTERM; clients should receive 1012 and snapshot must exist
    const p1Closed = once(p1.ws, 'close');
    srv1.child.kill('SIGTERM');
    await once(srv1.child, 'exit');
    const [closeCode] = await p1Closed;
    assert.equal(closeCode, 1012);
    assert.equal(existsSync(snapshotFile), true);
    const disk = JSON.parse(readFileSync(snapshotFile, 'utf8'));
    assert.equal(disk.rooms.length, 1);
    assert.equal(disk.rooms[0].code, 'PERS1');
    assert.equal(disk.rooms[0].phase, 'battle');

    // Boot fresh server #2 pointing at the same snapshot file
    srv2 = await startServer({ STATE_SNAPSHOT_FILE: snapshotFile });
    const health = await (await fetch(`http://127.0.0.1:${srv2.port}/healthz`)).json();
    assert.equal(health.snapshot_enabled, true);
    assert.equal(health.restored_rooms, 1);

    // Reconnect both players using their persisted resume_tokens
    const p1Back = await openClient(srv2.url, 'PERS1', { resume: p1.welcome.resume_token }); clients.push(p1Back);
    const p1OnlyState = await p1Back.wait(m => m.type === 'state' && m.phase === 'battle');
    assert.equal(p1Back.welcome.role, 'p1');
    assert.equal(p1OnlyState.battle.turn_timer_paused, true);
    assert.equal(p1OnlyState.battle.turn_number, 2);
    assert.deepEqual(p1OnlyState.battle.your_attacks, [{ turn: 1, color: 'red', timed_out: false }]);

    const p2Back = await openClient(srv2.url, 'PERS1', { resume: p2.welcome.resume_token }); clients.push(p2Back);
    const p2Restored = await p2Back.wait(m => m.type === 'state' && m.phase === 'battle' && m.both_connected === true);
    assert.equal(p2Back.welcome.role, 'p2');
    assert.equal(p2Restored.battle.turn_timer_paused, false);
    assert.equal(p2Restored.battle.your_remaining, 4);
    assert.deepEqual(p2Restored.battle.your_queue, ['red', 'red', 'red', 'red']);
    assert.equal(p2Restored.battle.current_turn, 'p2');

    // Continue playing seamlessly after restart!
    p2Back.send({ type: 'attack_pick', color: 'brown' });
    const turn3 = await p1Back.wait(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === 3);
    assert.equal(turn3.battle.current_turn, 'p1');
  } finally {
    for (const c of clients) c.ws.terminate();
    if (srv1 && srv1.child.exitCode === null) { srv1.child.kill('SIGTERM'); await once(srv1.child, 'exit'); }
    if (srv2 && srv2.child.exitCode === null) { srv2.child.kill('SIGTERM'); await once(srv2.child, 'exit'); }
    rmSync(tempDir, { recursive: true, force: true });
  }
});

test('robustness: voice short-disconnect grace auto-recovers call and emits resume_hint after grace expiry', { timeout: 20000 }, async () => {
  const { child, url } = await startServer({ VOICE_RECONNECT_GRACE_MS: '1100' });
  const clients = [];
  const connect = async (...args) => { const c = await openClient(url, ...args); clients.push(c); return c; };
  try {
    const p1 = await connect('VGRACE', { name: '麦甲' });
    const p2 = await connect('VGRACE', { name: '麦乙' });
    await p1.wait(m => m.type === 'state' && m.both_connected === true);

    p1.send({ type: 'voice_invite' });
    const ring = await p2.wait(m => m.type === 'state' && m.voice?.status === 'ringing');
    const origCallId = ring.voice.call_id;
    p2.send({ type: 'voice_accept', call_id: origCallId });
    await p1.wait(m => m.type === 'state' && m.voice?.status === 'active' && m.voice?.call_id === origCallId);

    // 1. Unexpected network drop (terminate) -> call enters reconnecting grace instead of instant hangup
    p2.ws.terminate();
    const reconnectingSnap = await p1.wait(m => m.type === 'state' && m.voice?.status === 'active' && m.voice?.reconnecting === true, 3000);
    assert.equal(reconnectingSnap.voice.reconnect_remaining_ms > 0, true);

    // Reconnect within grace -> auto-recovers call with rotated call_id and 'reconnected' notice
    const p2Fast = await connect('VGRACE', { resume: p2.welcome.resume_token });
    const recoveredSnap = await p1.wait(m => m.type === 'state' && m.voice?.status === 'active' && m.voice?.reconnecting === false && m.voice?.notice?.kind === 'reconnected', 3000);
    assert.notEqual(recoveredSnap.voice.call_id, origCallId);

    // 2. Drop again and stay offline beyond VOICE_RECONNECT_GRACE_MS -> hangs up cleanly, then emits resume_hint on reconnect
    p2Fast.ws.terminate();
    const expiredVoice = await p1.wait(m => m.type === 'state' && m.voice?.status === 'idle' && m.voice?.notice?.kind === 'peer_offline', 4000);
    assert.equal(expiredVoice.voice.notice.actor, 'p2');

    const p2Late = await connect('VGRACE', { resume: p2.welcome.resume_token });
    const hintSnap = await p1.wait(m => m.type === 'state' && m.voice?.status === 'idle' && m.voice?.notice?.kind === 'resume_hint', 3000);
    assert.equal(hintSnap.voice.notice.actor, 'p2');
    assert.equal(p2Late.welcome.role, 'p2');
  } finally {
    for (const c of clients) c.ws.terminate();
    child.kill('SIGTERM');
    await once(child, 'exit');
  }
});

test('pure quick-match selection skips locked, full, empty, and non-lobby rooms and prioritizes ready/oldest', () => {
  const mkRoom = (code, { phase = 'lobby', locked = false, createdAt = 100, p1 = null, p2 = null } = {}) => ({
    code,
    phase,
    locked,
    createdAt,
    seats: {
      p1: { token: p1 ? 't1' : '', connected: Boolean(p1?.connected), lobbyReady: Boolean(p1?.ready) },
      p2: { token: p2 ? 't2' : '', connected: Boolean(p2?.connected), lobbyReady: Boolean(p2?.ready) },
    },
  });

  const map = new Map([
    ['LOCKED', mkRoom('LOCKED', { locked: true, createdAt: 1, p1: { connected: true, ready: true } })],
    ['INPREP', mkRoom('INPREP', { phase: 'prep', createdAt: 2, p1: { connected: true, ready: true } })],
    ['FULLRM', mkRoom('FULLRM', { createdAt: 3, p1: { connected: true }, p2: { connected: true } })],
    ['EMPTYR', mkRoom('EMPTYR', { createdAt: 4 })],
    ['OFFLIN', mkRoom('OFFLIN', { createdAt: 5, p1: { connected: false, ready: true } })],
    ['WAIT02', mkRoom('WAIT02', { createdAt: 20, p1: { connected: true, ready: false } })],
    ['WAIT01', mkRoom('WAIT01', { createdAt: 10, p1: { connected: true, ready: false } })],
  ]);
  assert.equal(findQuickMatchRoom(map)?.code, 'WAIT01');

  map.set('READY1', mkRoom('READY1', { createdAt: 50, p1: { connected: true, ready: true } }));
  assert.equal(findQuickMatchRoom(map)?.code, 'READY1');
});

test('quick match auto-pairs waiting public rooms, skips locked rooms, allows room-code join, and persists lock', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'tangdou-quicklock-'));
  const snapFile = join(dir, 'state.json');
  let srv = await startServer({ STATE_SNAPSHOT_FILE: snapFile });
  const clients = [];
  const connect = async (room, opts) => {
    const c = await openClient(srv.url, room, opts);
    clients.push(c);
    return c;
  };
  try {
    // 1. First quick-match player finds no waiting room -> creates a new public room
    const q1 = await connect('', { mode: 'quick', name: '快配一号' });
    assert.equal(q1.welcome.role, 'p1');
    assert.equal(q1.welcome.join_mode, 'quick_created');
    assert.equal(q1.welcome.locked, false);
    assert.match(q1.welcome.room, /^[A-Z0-9]{6}$/);

    let health = await (await fetch(`http://127.0.0.1:${srv.port}/healthz`)).json();
    assert.equal(health.waiting_public_rooms, 1);

    // 2. Second quick-match player joins q1's waiting public room directly
    const q2 = await connect('', { mode: 'quick', name: '快配二号' });
    assert.equal(q2.welcome.role, 'p2');
    assert.equal(q2.welcome.join_mode, 'quick_matched');
    assert.equal(q2.welcome.room, q1.welcome.room);
    await q1.wait(m => m.type === 'state' && m.both_connected === true && m.players?.p2?.name === '快配二号');

    health = await (await fetch(`http://127.0.0.1:${srv.port}/healthz`)).json();
    assert.equal(health.waiting_public_rooms, 0);

    // 3. Direct room created by host, then locked -> quick-match skips it and creates another room
    const host = await connect('LOCK88', { name: '房主小甜' });
    assert.equal(host.welcome.role, 'p1');
    assert.equal(host.welcome.join_mode, 'direct');
    assert.equal(host.welcome.locked, false);

    host.send({ type: 'set_room_lock', locked: true });
    const lockedSnap = await host.wait(m => m.type === 'state' && m.locked === true && m.event?.kind === 'room_locked');
    assert.equal(lockedSnap.locked, true);

    const q3 = await connect('', { mode: 'quick', name: '路人快配' });
    assert.equal(q3.welcome.join_mode, 'quick_created');
    assert.notEqual(q3.welcome.room, 'LOCK88');
    assert.notEqual(q3.welcome.room, q1.welcome.room);

    // 4. Friend entering the exact room code CAN join the locked room
    const friend = await connect('LOCK88', { name: '好友暗号' });
    assert.equal(friend.welcome.role, 'p2');
    assert.equal(friend.welcome.join_mode, 'direct');
    assert.equal(friend.welcome.locked, true);
    await host.wait(m => m.type === 'state' && m.both_connected === true && m.locked === true);

    // 5. Spectator in LOCK88 cannot unlock the room
    const spec = await connect('LOCK88', { name: '围观群众' });
    assert.equal(spec.welcome.role, 'spectator');
    spec.send({ type: 'set_room_lock', locked: false });
    spec.send({ type: 'ping', client_msec: 42 });
    await spec.wait(m => m.type === 'pong' && m.client_msec === 42);
    assert.equal(host.messages.some(m => m.type === 'state' && m.event?.kind === 'room_unlocked'), false);

    // 6. Friend intentionally leaves lobby (code 1000) -> seat p2 frees immediately while room stays locked
    const q3Close = once(q3.ws, 'close');
    q3.ws.close(1000, 'leave');
    await q3Close;
    const waitFriendLeft = host.waitNext(m => m.type === 'state' && m.players?.p2?.occupied === false && m.locked === true);
    const friendClose = once(friend.ws, 'close');
    friend.ws.close(1000, 'leave');
    await friendClose;
    const afterLeave = await waitFriendLeft;
    assert.equal(afterLeave.players.p2.occupied, false);
    assert.equal(afterLeave.locked, true);

    // 7. Snapshot persistence keeps LOCK88 locked across server restart
    await new Promise(r => setTimeout(r, 80));
    for (const c of clients) c.ws.terminate();
    clients.length = 0;
    srv.child.kill('SIGTERM');
    await once(srv.child, 'exit');

    srv = await startServer({ STATE_SNAPSHOT_FILE: snapFile });
    const hostBack = await connect('LOCK88', { name: '房主小甜', resume: host.welcome.resume_token });
    assert.equal(hostBack.welcome.role, 'p1');
    assert.equal(hostBack.welcome.locked, true);

    // Quick match still skips restored locked room LOCK88
    const q4 = await connect('', { mode: 'quick', name: '重启后快配' });
    assert.equal(q4.welcome.join_mode, 'quick_created');
    assert.notEqual(q4.welcome.room, 'LOCK88');
    const q4Close = once(q4.ws, 'close');
    q4.ws.close(1000, 'leave');
    await q4Close;

    // 8. Unlock LOCK88 -> next quick match pairs directly into LOCK88!
    hostBack.send({ type: 'set_room_lock', locked: false });
    await hostBack.wait(m => m.type === 'state' && m.locked === false && m.event?.kind === 'room_unlocked');

    const q5 = await connect('', { mode: 'quick', name: '解锁后快配' });
    assert.equal(q5.welcome.room, 'LOCK88');
    assert.equal(q5.welcome.role, 'p2');
    assert.equal(q5.welcome.join_mode, 'quick_matched');
    assert.equal(q5.welcome.locked, false);
  } finally {
    for (const c of clients) c.ws.terminate();
    srv.child.kill('SIGTERM');
    await once(srv.child, 'exit');
    rmSync(dir, { recursive: true, force: true });
  }
});
