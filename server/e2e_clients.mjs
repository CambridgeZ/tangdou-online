#!/usr/bin/env node
import assert from 'node:assert/strict';
import { WebSocket } from 'ws';

const base = process.argv[2] || process.env.TANGDOU_WS_URL || 'ws://127.0.0.1:8788/ws';
const room = (process.env.TANGDOU_TEST_ROOM || `TD${Date.now().toString(36)}`).toUpperCase().replace(/[^A-Z0-9]/g, '').slice(-8).padStart(4, 'T');
const httpOrigin = base.replace(/^ws/, 'http').replace(/\/ws(?:\?.*)?$/, '');
const healthUrl = `${httpOrigin}/healthz`;
const bootstrapUrl = `${httpOrigin}/multiplayer/bootstrap.json`;

class Client {
  constructor(name, resume = '') {
    this.name = name;
    this.messages = [];
    this.waiters = [];
    const sep = base.includes('?') ? '&' : '?';
    const url = `${base}${sep}room=${room}&name=${encodeURIComponent(name)}${resume ? `&resume=${encodeURIComponent(resume)}` : ''}`;
    this.ws = new WebSocket(url);
    this.ws.on('message', data => {
      const message = JSON.parse(data.toString());
      this.messages.push(message);
      if (this.messages.length > 200) this.messages.shift();
      for (const waiter of [...this.waiters]) {
        if (waiter.predicate(message)) {
          clearTimeout(waiter.timer);
          this.waiters.splice(this.waiters.indexOf(waiter), 1);
          waiter.resolve(message);
        }
      }
    });
  }

  waitFor(predicate, timeout = 12_000) {
    const existing = [...this.messages].reverse().find(predicate);
    if (existing) return Promise.resolve(existing);
    return new Promise((resolve, reject) => {
      const waiter = { predicate, resolve, timer: null };
      waiter.timer = setTimeout(() => {
        this.waiters = this.waiters.filter(v => v !== waiter);
        reject(new Error(`${this.name} timed out waiting for expected server state`));
      }, timeout);
      this.waiters.push(waiter);
    });
  }

  send(payload) {
    this.ws.send(JSON.stringify(payload));
  }

  async close() {
    if (this.ws.readyState === WebSocket.CLOSED) return;
    await new Promise(resolve => {
      const timer = setTimeout(resolve, 1000);
      this.ws.once('close', () => { clearTimeout(timer); resolve(); });
      this.ws.close(1000, 'e2e done');
    });
  }
}

function makeGroupedQueue(order) {
  const queue = [];
  for (const color of order) {
    for (let i = 0; i < 5; i += 1) queue.push(color);
  }
  return queue;
}

async function main() {
  const health = await fetch(healthUrl).then(r => r.json());
  assert.equal(health.ok, true);
  assert.equal(health.marker, 'tangdou-online-v1');

  const bootstrap = await fetch(bootstrapUrl).then(r => r.json());
  assert.equal(bootstrap.version, 1);
  assert.equal(bootstrap.build, 'tangdou-online-v1');
  assert.match(bootstrap.signalingUrl, /^wss?:\/\/.+\/ws$/);

  const c1 = new Client('小红豆');
  const w1 = await c1.waitFor(m => m.type === 'welcome');
  const c2 = new Client('小绿豆');
  const w2 = await c2.waitFor(m => m.type === 'welcome');
  assert.deepEqual(new Set([w1.role, w2.role]), new Set(['p1', 'p2']));

  const p1 = w1.role === 'p1' ? c1 : c2;
  const p2 = w1.role === 'p2' ? c1 : c2;
  const p1Welcome = w1.role === 'p1' ? w1 : w2;

  // Lobby ready -> prep
  p1.send({ type: 'set_lobby_ready', ready: true });
  p2.send({ type: 'set_lobby_ready', ready: true });
  const [prep1, prep2] = await Promise.all([
    p1.waitFor(m => m.type === 'state' && m.phase === 'prep'),
    p2.waitFor(m => m.type === 'state' && m.phase === 'prep'),
  ]);
  assert.equal(prep1.prep.your_queue.length, 25);
  assert.equal(prep2.prep.your_queue.length, 25);

  const q1 = makeGroupedQueue(['red', 'green', 'blue', 'yellow', 'brown']);
  const q2 = makeGroupedQueue(['brown', 'yellow', 'blue', 'green', 'red']);
  p1.send({ type: 'update_arrangement', queue: q1 });
  p2.send({ type: 'update_arrangement', queue: q2 });
  p1.send({ type: 'lock_arrangement', queue: q1 });
  p2.send({ type: 'lock_arrangement', queue: q2 });

  await Promise.all([
    p1.waitFor(m => m.type === 'state' && m.phase === 'rps'),
    p2.waitFor(m => m.type === 'state' && m.phase === 'rps'),
  ]);

  // RPS: tie first, then p1 wins
  p1.send({ type: 'rps_pick', choice: 'rock' });
  p2.send({ type: 'rps_pick', choice: 'rock' });
  await Promise.all([
    p1.waitFor(m => m.type === 'state' && m.phase === 'rps' && m.rps.round === 2 && m.rps.reveal === null),
    p2.waitFor(m => m.type === 'state' && m.phase === 'rps' && m.rps.round === 2 && m.rps.reveal === null),
  ]);
  p1.send({ type: 'rps_pick', choice: 'paper' });
  p2.send({ type: 'rps_pick', choice: 'rock' });

  const [b1, b2] = await Promise.all([
    p1.waitFor(m => m.type === 'state' && m.phase === 'battle'),
    p2.waitFor(m => m.type === 'state' && m.phase === 'battle'),
  ]);
  assert.equal(b1.battle.first_turn, 'p1');
  assert.equal(b2.battle.current_turn, 'p1');

  // Asymmetric fog-of-war check during battle: attacker blind, defender immediately sees lost beans
  p1.send({ type: 'attack_pick', color: 'red' }); // hits index 20 of q2 (brown*5,yellow*5,blue*5,green*5,red*5) -> kicks 21!
  const [after1P1, after1P2] = await Promise.all([
    p1.waitFor(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === 2),
    p2.waitFor(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === 2),
  ]);
  assert.equal(after1P1.reveal, undefined);
  assert.deepEqual(after1P1.battle.your_attacks, [{ turn: 1, color: 'red', timed_out: false }]);
  assert.deepEqual(after1P2.battle.your_attacks, []);
  assert.equal('hit' in after1P1.battle.your_attacks[0], false);
  assert.equal('kicked_count' in after1P1.battle.your_attacks[0], false);
  assert.equal(after1P1.battle.your_remaining, 25);
  assert.deepEqual(after1P1.battle.your_incoming, []);
  assert.equal(after1P2.battle.your_remaining, 4);
  assert.deepEqual(after1P2.battle.your_queue, ['red', 'red', 'red', 'red']);
  assert.equal(after1P2.battle.your_incoming.length, 1);
  assert.equal(after1P2.battle.your_incoming[0].removed_count, 21);
  assert.deepEqual(after1P2.battle.your_incoming[0].removed_beans, q2.slice(0, 21));

  // Live voice chat check mid-battle: invite -> reject, then invite -> accept -> SDP/ICE relay -> mute -> hangup
  p1.send({ type: 'voice_invite' });
  const vRing1 = await p2.waitFor(m => m.type === 'state' && m.voice?.status === 'ringing' && m.voice?.caller === 'p1');
  p2.send({ type: 'voice_reject', call_id: vRing1.voice.call_id });
  await p1.waitFor(m => m.type === 'state' && m.voice?.status === 'idle' && m.voice?.notice?.kind === 'rejected');

  p2.send({ type: 'voice_invite' });
  const vRing2 = await p1.waitFor(m => m.type === 'state' && m.voice?.status === 'ringing' && m.voice?.caller === 'p2');
  p1.send({ type: 'voice_accept', call_id: vRing2.voice.call_id });
  await Promise.all([
    p1.waitFor(m => m.type === 'state' && m.voice?.status === 'active' && m.voice?.call_id === vRing2.voice.call_id),
    p2.waitFor(m => m.type === 'state' && m.voice?.status === 'active' && m.voice?.call_id === vRing2.voice.call_id),
  ]);
  p2.send({ type: 'voice_signal', call_id: vRing2.voice.call_id, signal_type: 'offer', sdp: 'v=0\r\no=- 1 1 IN IP4 127.0.0.1\r\n' });
  const vOffer = await p1.waitFor(m => m.type === 'voice_signal' && m.signal_type === 'offer');
  assert.equal(vOffer.from, 'p2');
  p1.send({ type: 'voice_signal', call_id: vRing2.voice.call_id, signal_type: 'answer', sdp: 'v=0\r\no=- 2 2 IN IP4 127.0.0.1\r\n' });
  const vAnswer = await p2.waitFor(m => m.type === 'voice_signal' && m.signal_type === 'answer');
  assert.equal(vAnswer.from, 'p1');
  p1.send({ type: 'voice_mute', muted: true });
  await p2.waitFor(m => m.type === 'state' && m.voice?.status === 'active' && m.voice?.muted?.p1 === true);
  p1.send({ type: 'voice_hangup', call_id: vRing2.voice.call_id });
  await p2.waitFor(m => m.type === 'state' && m.voice?.status === 'idle' && m.voice?.notice?.kind === 'ended');

  // Reconnect p1 mid-battle and resume seat seamlessly
  await p1.close();
  await p2.waitFor(m => m.type === 'state' && m.players.p1.connected === false);
  const p1Resumed = new Client('小红豆', p1Welcome.resume_token);
  const resumedWelcome = await p1Resumed.waitFor(m => m.type === 'welcome');
  assert.equal(resumedWelcome.role, 'p1');
  await Promise.all([
    p1Resumed.waitFor(m => m.type === 'state' && m.phase === 'battle' && m.both_connected === true),
    p2.waitFor(m => m.type === 'state' && m.phase === 'battle' && m.both_connected === true),
  ]);

  // Finish remaining 4 red beans of p2 (4 more red attacks by p1)
  for (let round = 0; round < 4; round += 1) {
    const turnBeforeP2 = 2 + round * 2;
    p2.send({ type: 'attack_pick', color: 'red' });
    await p1Resumed.waitFor(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === turnBeforeP2 + 1);
    p1Resumed.send({ type: 'attack_pick', color: 'red' });
    if (round < 3) {
      await p2.waitFor(m => m.type === 'state' && m.phase === 'battle' && m.battle.turn_number === turnBeforeP2 + 2);
    }
  }

  const [fin1, fin2] = await Promise.all([
    p1Resumed.waitFor(m => m.type === 'state' && m.phase === 'finished'),
    p2.waitFor(m => m.type === 'state' && m.phase === 'finished'),
  ]);
  assert.equal(fin1.reveal.winner, 'p1');
  assert.equal(fin2.reveal.winner, 'p1');
  assert.equal(fin1.reveal.final_queues.p2.length, 0);
  assert.equal(fin1.reveal.battle_log[0].kicked_count, 21);

  // Rematch -> new prep
  p1Resumed.send({ type: 'rematch_ready', ready: true });
  p2.send({ type: 'rematch_ready', ready: true });
  await Promise.all([
    p1Resumed.waitFor(m => m.type === 'state' && m.phase === 'prep' && m.match_number === 2),
    p2.waitFor(m => m.type === 'state' && m.phase === 'prep' && m.match_number === 2),
  ]);

  await p1Resumed.close();
  await p2.close();
  console.log(JSON.stringify({
    marker: 'tangdou-online-v1',
    result: 'PASS',
    room,
    checks: ['healthz', 'bootstrap', 'lobby', 'secret-prep', 'rps-tie-and-win', 'blind-battle-fog-of-war', 'voice-call-and-webrtc-relay', 'reconnect', 'grand-reveal', 'rematch'],
  }));
}

main().catch(error => {
  console.error(JSON.stringify({ marker: 'tangdou-online-v1', result: 'FAIL', error: error.stack || String(error) }));
  process.exitCode = 1;
});
