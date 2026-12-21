#!/usr/bin/env node
import { createServer } from 'node:http';
import { randomBytes, randomInt } from 'node:crypto';
import { stat, realpath } from 'node:fs/promises';
import { createReadStream, existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { pipeline } from 'node:stream/promises';
import { dirname, extname, join, normalize, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { WebSocketServer, WebSocket } from 'ws';

export const MARKER = 'tangdou-online-v1';
export const COLORS = ['red', 'green', 'blue', 'yellow', 'brown'];
export const BEANS_PER_COLOR = 5;
export const QUEUE_LENGTH = COLORS.length * BEANS_PER_COLOR; // 25
export const RPS_CHOICES = ['rock', 'paper', 'scissors'];

const HOST = process.env.HOST || '127.0.0.1';
const PORT = Number(process.env.PORT || 8788);
const SERVER_DIR = dirname(fileURLToPath(import.meta.url));
function resolveDefaultStaticRoot() {
  const candidates = ['../site', '../dist/standalone', '../dist'].map(rel => resolve(join(SERVER_DIR, rel)));
  for (const dir of candidates) {
    if (existsSync(join(dir, 'index.html'))) return dir;
  }
  return candidates[0];
}
const STATIC_ROOT = process.env.STATIC_ROOT ? resolve(process.env.STATIC_ROOT) : resolveDefaultStaticRoot();
const PREP_DURATION_MS = Math.max(2000, Number(process.env.PREP_DURATION_MS || 180_000)); // 3 minutes default
const RPS_DURATION_MS = Math.max(1000, Number(process.env.RPS_DURATION_MS || 10_000)); // 10 seconds per RPS round
const TURN_DURATION_MS = Math.max(1000, Number(process.env.TURN_DURATION_MS || 60_000)); // 60 seconds per battle turn
const RPS_REVEAL_MS = Math.max(200, Number(process.env.RPS_REVEAL_MS || 1800));
const RECONNECT_GRACE_MS = Math.max(1000, Number(process.env.RECONNECT_GRACE_MS || 240_000)); // 4 minutes default
const TAKEOVER_CODE_TTL_MS = Math.max(5000, Number(process.env.TAKEOVER_CODE_TTL_MS || 300_000)); // 5 minutes default
const VOICE_RING_TIMEOUT_MS = Math.max(1000, Number(process.env.VOICE_RING_TIMEOUT_MS || 30_000));
const VOICE_RECONNECT_GRACE_MS = Math.max(500, Number(process.env.VOICE_RECONNECT_GRACE_MS || 15_000)); // 15s voice short-drop grace
const ROOM_IDLE_MS = Math.max(5000, Number(process.env.ROOM_IDLE_MS || 30 * 60_000)); // 30 minutes default
const DEFAULT_SNAPSHOT_FILE = join(SERVER_DIR, 'data', 'rooms_snapshot.json');
const ALLOW_LOCAL_ORIGINS = process.env.ALLOW_LOCAL_ORIGINS !== '0';
const DEFAULT_ICE_SERVERS = [
  { urls: 'stun:stun.l.google.com:19302' },
  { urls: 'stun:stun1.l.google.com:19302' },
];
function resolveIceServers() {
  if (!process.env.VOICE_ICE_SERVERS) return DEFAULT_ICE_SERVERS;
  try {
    const parsed = JSON.parse(process.env.VOICE_ICE_SERVERS);
    if (Array.isArray(parsed) && parsed.length > 0) return parsed;
  } catch {}
  return DEFAULT_ICE_SERVERS;
}
const ICE_SERVERS = resolveIceServers();

const MIME = new Map([
  ['.html', 'text/html; charset=utf-8'],
  ['.js', 'text/javascript; charset=utf-8'],
  ['.wasm', 'application/wasm'],
  ['.pck', 'application/octet-stream'],
  ['.png', 'image/png'],
  ['.svg', 'image/svg+xml'],
  ['.ogg', 'audio/ogg'],
  ['.wav', 'audio/wav'],
  ['.mp3', 'audio/mpeg'],
  ['.json', 'application/json; charset=utf-8'],
  ['.woff2', 'font/woff2'],
]);

const rooms = new Map();
const MAX_ROOMS = 128;
const MAX_CLIENTS = 256;
const MAX_SPECTATORS = 8;
const MAX_BUFFERED_BYTES = 128 * 1024;
const allowedOrigins = new Set((process.env.ALLOWED_ORIGINS || '').split(',').map(v => v.trim()).filter(Boolean));

if (!Number.isInteger(PORT) || PORT < 0 || PORT > 65535) throw new Error('Invalid PORT');

export function cleanRoomCode(value) {
  const code = String(value || '').trim().toUpperCase();
  return /^[A-Z0-9]{4,8}$/.test(code) ? code : '';
}

export function cleanTakeoverCode(value) {
  const code = String(value || '').trim().toUpperCase();
  return /^[A-Z0-9]{6}$/.test(code) ? code : '';
}

function generateTakeoverCode() {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  let out = '';
  for (let i = 0; i < 6; i += 1) {
    out += alphabet[randomInt(alphabet.length)];
  }
  return out;
}

function generateRoomCode(existingRooms = rooms) {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  for (let attempt = 0; attempt < 64; attempt += 1) {
    let out = '';
    for (let i = 0; i < 6; i += 1) {
      out += alphabet[randomInt(alphabet.length)];
    }
    if (!existingRooms || !existingRooms.has(out)) return out;
  }
  return randomBytes(4).toString('hex').toUpperCase().slice(0, 8);
}

export function findQuickMatchRoom(roomCollection) {
  let best = null;
  let bestReady = false;
  const iter = roomCollection instanceof Map ? roomCollection.values() : roomCollection;
  for (const room of iter) {
    if (!room || room.locked || room.phase !== 'lobby') continue;
    const hasOpenSeat = !room.seats.p1.token || !room.seats.p2.token;
    if (!hasOpenSeat) continue;
    const p1Online = typeof room.connected === 'function' ? room.connected('p1') : Boolean(room.seats.p1.connected);
    const p2Online = typeof room.connected === 'function' ? room.connected('p2') : Boolean(room.seats.p2.connected);
    if (!p1Online && !p2Online) continue;
    const hasReadyPlayer = (p1Online && Boolean(room.seats.p1.lobbyReady)) || (p2Online && Boolean(room.seats.p2.lobbyReady));
    if (!best) {
      best = room;
      bestReady = hasReadyPlayer;
      continue;
    }
    if (hasReadyPlayer && !bestReady) {
      best = room;
      bestReady = true;
    } else if (hasReadyPlayer === bestReady && (room.createdAt || 0) < (best.createdAt || 0)) {
      best = room;
    }
  }
  return best;
}

export function resolveQuickMatchRoom(roomsMap, onPersist = null) {
  const matched = findQuickMatchRoom(roomsMap.values());
  if (matched) {
    return { room: matched, joinMode: 'quick_matched' };
  }
  if (roomsMap.size >= MAX_ROOMS) {
    for (const [code, candidate] of roomsMap) {
      const empty =
        candidate.phase === 'lobby' &&
        !candidate.seats.p1.token &&
        !candidate.seats.p2.token &&
        !candidate.connected('p1') &&
        !candidate.connected('p2') &&
        candidate.observers.size === 0;
      if (empty) {
        roomsMap.delete(code);
        break;
      }
    }
  }
  if (roomsMap.size >= MAX_ROOMS) {
    return null;
  }
  const code = generateRoomCode(roomsMap);
  const created = new Room(code, onPersist);
  roomsMap.set(code, created);
  return { room: created, joinMode: 'quick_created' };
}

function resolveSnapshotFile(explicitPath) {
  const raw = explicitPath !== undefined ? explicitPath : process.env.STATE_SNAPSHOT_FILE;
  if (raw === undefined) return DEFAULT_SNAPSHOT_FILE;
  const trimmed = String(raw || '').trim();
  if (!trimmed || ['none', 'off', 'false', '0'].includes(trimmed.toLowerCase())) return '';
  return resolve(trimmed);
}

export function cleanPlayerName(value, fallback) {
  const text = String(value || '').replace(/[\r\n\t\0]/g, ' ').trim();
  if (!text) return fallback;
  return Array.from(text).slice(0, 16).join('');
}

export function isValidArrangement(queue) {
  if (!Array.isArray(queue) || queue.length !== QUEUE_LENGTH) return false;
  const counts = Object.fromEntries(COLORS.map(c => [c, 0]));
  for (const item of queue) {
    if (typeof item !== 'string' || !Object.hasOwn(counts, item)) return false;
    counts[item] += 1;
  }
  return COLORS.every(c => counts[c] === BEANS_PER_COLOR);
}

export function createShuffledArrangement() {
  const list = [];
  for (const color of COLORS) {
    for (let i = 0; i < BEANS_PER_COLOR; i += 1) list.push(color);
  }
  for (let i = list.length - 1; i > 0; i -= 1) {
    const j = randomInt(i + 1);
    const tmp = list[i];
    list[i] = list[j];
    list[j] = tmp;
  }
  return list;
}

export function resolveRpsWinner(p1Choice, p2Choice) {
  if (p1Choice === p2Choice) return 'tie';
  if (
    (p1Choice === 'rock' && p2Choice === 'scissors') ||
    (p1Choice === 'scissors' && p2Choice === 'paper') ||
    (p1Choice === 'paper' && p2Choice === 'rock')
  ) {
    return 'p1';
  }
  return 'p2';
}

export function resolveRpsTimeout(p1Choice, p2Choice) {
  if (p1Choice && !p2Choice) {
    return { winner: 'p1', loser: 'p2', timedOutSides: ['p2'] };
  }
  if (!p1Choice && p2Choice) {
    return { winner: 'p2', loser: 'p1', timedOutSides: ['p1'] };
  }
  if (!p1Choice && !p2Choice) {
    return { winner: 'tie', loser: '', timedOutSides: ['p1', 'p2'] };
  }
  const winner = resolveRpsWinner(p1Choice, p2Choice);
  const loser = winner === 'p1' ? 'p2' : winner === 'p2' ? 'p1' : '';
  return { winner, loser, timedOutSides: [] };
}

export function applyKickFromBottom(queue, color) {
  const hitIndex = queue.indexOf(color);
  if (hitIndex < 0) {
    return { hit: false, hitIndex: -1, kicked: [], remaining: queue.slice() };
  }
  const kicked = queue.slice(0, hitIndex + 1);
  const remaining = queue.slice(hitIndex + 1);
  return { hit: true, hitIndex, kicked, remaining };
}

function token() {
  return randomBytes(18).toString('base64url');
}

function send(ws, payload) {
  if (ws.bufferedAmount > MAX_BUFFERED_BYTES) { ws.terminate(); return; }
  if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(payload));
}

function isLocalOrLanOrigin(origin) {
  try {
    const parsed = new URL(origin);
    if (!['http:', 'https:'].includes(parsed.protocol)) return false;
    const h = parsed.hostname;
    return (
      h === '127.0.0.1' ||
      h === 'localhost' ||
      h === '::1' ||
      h === '[::1]' ||
      /^192\.168\.\d{1,3}\.\d{1,3}$/.test(h) ||
      /^10\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(h) ||
      /^172\.(1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3}$/.test(h)
    );
  } catch {
    return false;
  }
}

function otherSeat(side) {
  return side === 'p1' ? 'p2' : 'p1';
}

function makeSeat(defaultName) {
  return {
    token: '',
    socket: null,
    name: defaultName,
    disconnectedAt: 0,
    graceDeadline: 0,
    graceExpired: false,
    takeoverCode: '',
    takeoverExpiresAt: 0,
    lobbyReady: false,
    arrangement: [],
    arrangementLocked: false,
    arrangementEdits: 0,
    rpsChoice: '',
    rematchReady: false,
  };
}

class Room {
  constructor(code, onPersist = null) {
    this.code = code;
    this.onPersist = onPersist;
    this.createdAt = Date.now();
    this.lastActivity = Date.now();
    this.seq = 0;
    this.eventSeq = 0;
    this.eventKind = '';
    this.eventActor = '';
    this.matchNumber = 0;
    this.phase = 'lobby'; // lobby | prep | rps | battle | finished
    this.finishReason = ''; // '' | 'cleared' | 'opponent_disconnect'
    this.locked = false; // true: only room-code direct join allowed; excluded from quick match
    this.seats = {
      p1: makeSeat('玩家 1'),
      p2: makeSeat('玩家 2'),
    };
    this.observers = new Set();

    // Phase-specific authoritative state
    this.prepEndsAt = 0;
    this.prepPausedRemainingMs = 0;
    this.rpsRound = 1;
    this.rpsEndsAt = 0;
    this.rpsPausedRemainingMs = 0;
    this.rpsReveal = null; // { round, choices: { p1, p2 }, winner, timedOutSides, endsAt }
    this.firstTurn = '';
    this.currentTurn = '';
    this.turnNumber = 0;
    this.turnEndsAt = 0;
    this.turnPausedRemainingMs = 0;
    this.initialQueues = { p1: [], p2: [] };
    this.liveQueues = { p1: [], p2: [] };
    this.battleLog = [];
    this.winner = '';

    // Voice call authoritative state (independent of game phase; persists across rematches)
    this.voiceNoticeSeq = 0;
    this.voice = {
      status: 'idle', // idle | ringing | active
      callId: '',
      caller: '',
      callee: '',
      startedAt: 0,
      connectedAt: 0,
      pausedSide: '',
      reconnectDeadline: 0,
      resumeSuggested: false,
      muted: { p1: false, p2: false },
      lastNotice: { seq: 0, kind: '', actor: '' },
    };
  }

  isActiveMatchPhase() {
    return this.phase === 'prep' || this.phase === 'rps' || this.phase === 'battle';
  }

  persist(immediate = true) {
    if (typeof this.onPersist === 'function') {
      this.onPersist(immediate);
    }
  }

  toJSON(now = Date.now()) {
    const serializeSeat = side => {
      const s = this.seats[side];
      return {
        token: s.token,
        name: s.name,
        wasConnected: this.connected(side),
        disconnectedAt: s.disconnectedAt,
        graceDeadline: s.graceDeadline,
        graceExpired: s.graceExpired,
        takeoverCode: s.takeoverCode,
        takeoverExpiresAt: s.takeoverExpiresAt,
        lobbyReady: s.lobbyReady,
        arrangement: s.arrangement.slice(),
        arrangementLocked: s.arrangementLocked,
        arrangementEdits: s.arrangementEdits,
        rpsChoice: s.rpsChoice,
        rematchReady: s.rematchReady,
      };
    };
    return {
      code: this.code,
      savedAt: now,
      createdAt: this.createdAt,
      lastActivity: this.lastActivity,
      seq: this.seq,
      eventSeq: this.eventSeq,
      eventKind: this.eventKind,
      eventActor: this.eventActor,
      matchNumber: this.matchNumber,
      phase: this.phase,
      finishReason: this.finishReason,
      locked: Boolean(this.locked),
      seats: {
        p1: serializeSeat('p1'),
        p2: serializeSeat('p2'),
      },
      prepEndsAt: this.prepEndsAt,
      prepPausedRemainingMs: this.prepPausedRemainingMs,
      rpsRound: this.rpsRound,
      rpsEndsAt: this.rpsEndsAt,
      rpsPausedRemainingMs: this.rpsPausedRemainingMs,
      rpsReveal: this.rpsReveal
        ? {
            round: this.rpsReveal.round,
            choices: { ...this.rpsReveal.choices },
            winner: this.rpsReveal.winner,
            timedOutSides: Array.isArray(this.rpsReveal.timedOutSides) ? this.rpsReveal.timedOutSides.slice() : [],
            endsAt: this.rpsReveal.endsAt,
          }
        : null,
      firstTurn: this.firstTurn,
      currentTurn: this.currentTurn,
      turnNumber: this.turnNumber,
      turnEndsAt: this.turnEndsAt,
      turnPausedRemainingMs: this.turnPausedRemainingMs,
      initialQueues: {
        p1: this.initialQueues.p1.slice(),
        p2: this.initialQueues.p2.slice(),
      },
      liveQueues: {
        p1: this.liveQueues.p1.slice(),
        p2: this.liveQueues.p2.slice(),
      },
      battleLog: this.battleLog.map(entry => ({
        ...entry,
        kicked_beans: Array.isArray(entry.kicked_beans) ? entry.kicked_beans.slice() : [],
        before_queue: Array.isArray(entry.before_queue) ? entry.before_queue.slice() : [],
      })),
      winner: this.winner,
      voiceNoticeSeq: this.voiceNoticeSeq,
      voiceHadActiveCall: this.voice.status === 'active' || Boolean(this.voice.resumeSuggested),
    };
  }

  static fromJSON(data, now = Date.now(), onPersist = null) {
    if (!data || typeof data !== 'object') return null;
    const code = cleanRoomCode(data.code);
    if (!code) return null;
    const lastActivity = Number(data.lastActivity) || now;
    if (now - lastActivity > ROOM_IDLE_MS) return null;
    const savedAt = Number(data.savedAt) || lastActivity;
    const room = new Room(code, onPersist);
    room.createdAt = Number(data.createdAt) || now;
    room.lastActivity = lastActivity;
    room.seq = Number(data.seq) || 0;
    room.eventSeq = Number(data.eventSeq) || 0;
    room.eventKind = String(data.eventKind || '');
    room.eventActor = String(data.eventActor || '');
    room.matchNumber = Number(data.matchNumber) || 0;
    room.phase = ['lobby', 'prep', 'rps', 'battle', 'finished'].includes(data.phase) ? data.phase : 'lobby';
    room.finishReason = ['cleared', 'opponent_disconnect'].includes(data.finishReason) ? data.finishReason : '';
    room.locked = Boolean(data.locked);

    for (const side of ['p1', 'p2']) {
      const rawSeat = data.seats?.[side];
      if (!rawSeat || typeof rawSeat !== 'object') continue;
      const seat = room.seats[side];
      seat.token = typeof rawSeat.token === 'string' ? rawSeat.token : '';
      seat.socket = null;
      seat.name = cleanPlayerName(rawSeat.name, side === 'p1' ? '玩家 1' : '玩家 2');
      seat.lobbyReady = room.phase === 'lobby' ? false : Boolean(rawSeat.lobbyReady);
      seat.arrangement = isValidArrangement(rawSeat.arrangement) ? rawSeat.arrangement.slice() : [];
      seat.arrangementLocked = Boolean(rawSeat.arrangementLocked);
      seat.arrangementEdits = Math.max(0, Number(rawSeat.arrangementEdits) || 0);
      seat.rpsChoice = RPS_CHOICES.includes(rawSeat.rpsChoice) ? rawSeat.rpsChoice : '';
      seat.rematchReady = Boolean(rawSeat.rematchReady);
      seat.takeoverCode = cleanTakeoverCode(rawSeat.takeoverCode);
      seat.takeoverExpiresAt = seat.takeoverCode ? Number(rawSeat.takeoverExpiresAt) || 0 : 0;
      if (seat.takeoverExpiresAt && now >= seat.takeoverExpiresAt) {
        seat.takeoverCode = '';
        seat.takeoverExpiresAt = 0;
      }
      if (seat.token) {
        if (rawSeat.wasConnected || !rawSeat.disconnectedAt) {
          seat.disconnectedAt = now;
          seat.graceDeadline = now + RECONNECT_GRACE_MS;
          seat.graceExpired = false;
        } else {
          seat.disconnectedAt = Number(rawSeat.disconnectedAt) || now;
          seat.graceDeadline = Number(rawSeat.graceDeadline) || (seat.disconnectedAt + RECONNECT_GRACE_MS);
          seat.graceExpired = Boolean(rawSeat.graceExpired) || now >= seat.graceDeadline;
        }
      }
    }

    const savedPrepRem = Number(data.prepPausedRemainingMs) || (Number(data.prepEndsAt) > 0 ? Math.max(1000, Number(data.prepEndsAt) - savedAt) : 0);
    room.prepEndsAt = 0;
    room.prepPausedRemainingMs = room.phase === 'prep' ? Math.max(1000, savedPrepRem || PREP_DURATION_MS) : 0;

    room.rpsRound = Math.max(1, Number(data.rpsRound) || 1);
    room.rpsReveal = data.rpsReveal && typeof data.rpsReveal === 'object'
      ? {
          round: Math.max(1, Number(data.rpsReveal.round) || room.rpsRound),
          choices: {
            p1: String(data.rpsReveal.choices?.p1 || ''),
            p2: String(data.rpsReveal.choices?.p2 || ''),
          },
          winner: String(data.rpsReveal.winner || 'tie'),
          timedOutSides: Array.isArray(data.rpsReveal.timedOutSides) ? data.rpsReveal.timedOutSides.slice() : [],
          endsAt: now + Math.max(400, Number(data.rpsReveal.endsAt) - savedAt),
        }
      : null;
    const savedRpsRem = Number(data.rpsPausedRemainingMs) || (Number(data.rpsEndsAt) > 0 ? Math.max(1000, Number(data.rpsEndsAt) - savedAt) : 0);
    room.rpsEndsAt = 0;
    room.rpsPausedRemainingMs = (room.phase === 'rps' && !room.rpsReveal) ? Math.max(1000, savedRpsRem || RPS_DURATION_MS) : 0;

    room.firstTurn = ['p1', 'p2'].includes(data.firstTurn) ? data.firstTurn : '';
    room.currentTurn = ['p1', 'p2'].includes(data.currentTurn) ? data.currentTurn : '';
    room.turnNumber = Math.max(0, Number(data.turnNumber) || 0);
    const savedTurnRem = Number(data.turnPausedRemainingMs) || (Number(data.turnEndsAt) > 0 ? Math.max(1000, Number(data.turnEndsAt) - savedAt) : 0);
    room.turnEndsAt = 0;
    room.turnPausedRemainingMs = room.phase === 'battle' ? Math.max(1000, savedTurnRem || TURN_DURATION_MS) : 0;

    room.initialQueues = {
      p1: Array.isArray(data.initialQueues?.p1) ? data.initialQueues.p1.slice() : [],
      p2: Array.isArray(data.initialQueues?.p2) ? data.initialQueues.p2.slice() : [],
    };
    room.liveQueues = {
      p1: Array.isArray(data.liveQueues?.p1) ? data.liveQueues.p1.slice() : [],
      p2: Array.isArray(data.liveQueues?.p2) ? data.liveQueues.p2.slice() : [],
    };
    room.battleLog = Array.isArray(data.battleLog)
      ? data.battleLog.map(entry => ({
          ...entry,
          kicked_beans: Array.isArray(entry.kicked_beans) ? entry.kicked_beans.slice() : [],
          before_queue: Array.isArray(entry.before_queue) ? entry.before_queue.slice() : [],
        }))
      : [];
    room.winner = ['p1', 'p2'].includes(data.winner) ? data.winner : '';
    room.voiceNoticeSeq = Math.max(0, Number(data.voiceNoticeSeq) || 0);
    room.voice.resumeSuggested = Boolean(data.voiceHadActiveCall);
    return room;
  }

  resetVoice(noticeKind = '', actor = '') {
    if (noticeKind) {
      this.voiceNoticeSeq += 1;
      this.voice.lastNotice = { seq: this.voiceNoticeSeq, kind: noticeKind, actor };
    }
    this.voice.status = 'idle';
    this.voice.callId = '';
    this.voice.caller = '';
    this.voice.callee = '';
    this.voice.startedAt = 0;
    this.voice.connectedAt = 0;
    this.voice.pausedSide = '';
    this.voice.reconnectDeadline = 0;
    this.voice.muted = { p1: false, p2: false };
  }

  connected(side) {
    return this.seats[side].socket?.readyState === WebSocket.OPEN;
  }

  bothConnected() {
    return this.connected('p1') && this.connected('p2');
  }

  emitEvent(kind, actor = '') {
    this.eventSeq += 1;
    this.eventKind = kind;
    this.eventActor = actor;
  }

  buildWelcome(role, joinMode = 'direct') {
    const resume = role === 'spectator' ? '' : this.seats[role].token;
    return {
      type: 'welcome',
      marker: MARKER,
      room: this.code,
      role,
      resume_token: resume,
      locked: Boolean(this.locked),
      join_mode: joinMode,
      rules: {
        colors: COLORS,
        beans_per_color: BEANS_PER_COLOR,
        queue_length: QUEUE_LENGTH,
        prep_duration_ms: PREP_DURATION_MS,
        rps_duration_ms: RPS_DURATION_MS,
        turn_duration_ms: TURN_DURATION_MS,
        reconnect_grace_ms: RECONNECT_GRACE_MS,
        room_idle_ms: ROOM_IDLE_MS,
      },
    };
  }

  resumePausedTimers(now) {
    if (!this.bothConnected()) return;
    if (this.phase === 'prep' && this.prepPausedRemainingMs > 0) {
      this.prepEndsAt = now + this.prepPausedRemainingMs;
      this.prepPausedRemainingMs = 0;
    }
    if (this.phase === 'rps' && !this.rpsReveal && this.rpsPausedRemainingMs > 0) {
      this.rpsEndsAt = now + this.rpsPausedRemainingMs;
      this.rpsPausedRemainingMs = 0;
    }
    if (this.phase === 'battle' && this.turnPausedRemainingMs > 0) {
      this.turnEndsAt = now + this.turnPausedRemainingMs;
      this.turnPausedRemainingMs = 0;
    }
  }

  handleVoiceOnReconnect(role) {
    if (role !== 'p1' && role !== 'p2') return;
    if (!this.bothConnected()) return;
    if (this.voice.status === 'active' && this.voice.pausedSide) {
      this.voice.pausedSide = '';
      this.voice.reconnectDeadline = 0;
      this.voice.callId = randomBytes(8).toString('hex');
      this.voiceNoticeSeq += 1;
      this.voice.lastNotice = { seq: this.voiceNoticeSeq, kind: 'reconnected', actor: role };
      this.emitEvent('voice_reconnected', role);
    } else if (this.voice.status === 'idle' && this.voice.resumeSuggested) {
      this.voice.resumeSuggested = false;
      this.voiceNoticeSeq += 1;
      this.voice.lastNotice = { seq: this.voiceNoticeSeq, kind: 'resume_hint', actor: role };
    }
  }

  claim(ws, resumeToken, requestedName, takeoverCode = '', joinMode = 'direct') {
    const now = Date.now();
    this.lastActivity = now;
    let role = 'spectator';
    let eventKind = 'player_joined';

    // 1. Try resuming an existing seat by private resume_token
    for (const side of ['p1', 'p2']) {
      const seat = this.seats[side];
      const withinNonActiveGrace = !seat.disconnectedAt || now <= (seat.graceDeadline || seat.disconnectedAt + RECONNECT_GRACE_MS);
      if (resumeToken && seat.token === resumeToken && (this.isActiveMatchPhase() || withinNonActiveGrace)) {
        if (seat.socket && seat.socket !== ws && seat.socket.readyState === WebSocket.OPEN) {
          seat.socket.close(4001, 'seat resumed elsewhere');
        }
        role = side;
        seat.socket = ws;
        seat.disconnectedAt = 0;
        seat.graceDeadline = 0;
        seat.graceExpired = false;
        seat.takeoverCode = '';
        seat.takeoverExpiresAt = 0;
        if (requestedName) seat.name = cleanPlayerName(requestedName, seat.name);
        eventKind = 'player_reconnected';
        break;
      }
    }

    // 1.5 Try claiming an offline seat via explicit one-time takeover code
    const cleanCode = cleanTakeoverCode(takeoverCode);
    if (role === 'spectator' && cleanCode) {
      for (const side of ['p1', 'p2']) {
        const seat = this.seats[side];
        if (!this.connected(side) && seat.token && seat.takeoverCode && seat.takeoverCode === cleanCode && now <= seat.takeoverExpiresAt) {
          role = side;
          seat.token = token();
          seat.socket = ws;
          seat.disconnectedAt = 0;
          seat.graceDeadline = 0;
          seat.graceExpired = false;
          seat.takeoverCode = '';
          seat.takeoverExpiresAt = 0;
          if (requestedName) seat.name = cleanPlayerName(requestedName, seat.name);
          eventKind = 'seat_taken_over';
          break;
        }
      }
    }

    // 2. Otherwise claim first open seat (active match seats stay protected by token)
    if (role === 'spectator') {
      for (const side of ['p1', 'p2']) {
        const seat = this.seats[side];
        if (!seat.token) {
          role = side;
          seat.token = token();
          seat.socket = ws;
          seat.disconnectedAt = 0;
          seat.graceDeadline = 0;
          seat.graceExpired = false;
          seat.takeoverCode = '';
          seat.takeoverExpiresAt = 0;
          seat.name = cleanPlayerName(requestedName, side === 'p1' ? '玩家 1' : '玩家 2');
          seat.lobbyReady = false;
          seat.rematchReady = false;
          break;
        }
      }
    }

    // 3. Otherwise become spectator
    if (role === 'spectator') {
      if (this.observers.size >= MAX_SPECTATORS) {
        ws.close(1013, 'room full');
        return;
      }
      this.observers.add(ws);
    }

    ws.room = this;
    ws.role = role;
    this.resumePausedTimers(now);
    send(ws, this.buildWelcome(role, joinMode));
    this.emitEvent(eventKind, role);
    this.handleVoiceOnReconnect(role);
    if (role !== 'spectator') this.persist(true);
    this.broadcast();
  }

  release(ws, options = {}) {
    const now = Date.now();
    this.lastActivity = now;
    const intentionalLeave = Boolean(options.intentionalLeave);
    if (ws.role === 'p1' || ws.role === 'p2') {
      const seat = this.seats[ws.role];
      if (seat.socket === ws) {
        seat.socket = null;
        seat.disconnectedAt = now;
        seat.graceDeadline = now + RECONNECT_GRACE_MS;
        seat.graceExpired = false;
        if (this.phase === 'prep' && this.prepEndsAt > 0 && this.prepPausedRemainingMs === 0) {
          this.prepPausedRemainingMs = Math.max(1000, this.prepEndsAt - now);
        }
        if (this.phase === 'rps' && !this.rpsReveal && this.rpsEndsAt > 0 && this.rpsPausedRemainingMs === 0) {
          this.rpsPausedRemainingMs = Math.max(1000, this.rpsEndsAt - now);
        }
        if (this.phase === 'battle' && this.turnEndsAt > 0 && this.turnPausedRemainingMs === 0) {
          this.turnPausedRemainingMs = Math.max(1000, this.turnEndsAt - now);
        }
        if (this.phase === 'lobby') {
          seat.lobbyReady = false;
          if (intentionalLeave) {
            seat.token = '';
            seat.disconnectedAt = 0;
            seat.graceDeadline = 0;
            seat.graceExpired = false;
            seat.takeoverCode = '';
            seat.takeoverExpiresAt = 0;
            seat.rematchReady = false;
            seat.name = ws.role === 'p1' ? '玩家 1' : '玩家 2';
            if (!this.seats.p1.token && !this.seats.p2.token) {
              this.locked = false;
            }
          }
        }
        if (this.voice.status === 'ringing') {
          this.resetVoice('peer_offline', ws.role);
        } else if (this.voice.status === 'active') {
          if (intentionalLeave) {
            this.resetVoice('peer_offline', ws.role);
            this.voice.resumeSuggested = true;
          } else if (!this.voice.pausedSide) {
            this.voice.pausedSide = ws.role;
            this.voice.reconnectDeadline = now + VOICE_RECONNECT_GRACE_MS;
            this.emitEvent('voice_reconnecting', ws.role);
          } else if (this.voice.pausedSide !== ws.role) {
            this.voice.pausedSide = 'both';
            this.voice.reconnectDeadline = Math.min(this.voice.reconnectDeadline || (now + VOICE_RECONNECT_GRACE_MS), now + VOICE_RECONNECT_GRACE_MS);
          }
        }
        this.emitEvent('player_left', ws.role);
        this.persist(true);
      }
    } else {
      this.observers.delete(ws);
    }
    this.broadcast();
  }

  handleMessage(ws, message) {
    if (!message || typeof message !== 'object' || typeof message.type !== 'string') {
      send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_message' });
      return;
    }
    const role = ws.role;
    if (message.type === 'ping') {
      send(ws, { type: 'pong', marker: MARKER, room: this.code, client_msec: Number(message.client_msec) || 0, server_time: Date.now() });
      return;
    }
    if (message.type === 'claim_takeover') {
      if (role !== 'spectator') return;
      const code = cleanTakeoverCode(message.code);
      if (!code) {
        send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_takeover_code' });
        return;
      }
      const now = Date.now();
      let matchedSide = '';
      for (const side of ['p1', 'p2']) {
        const s = this.seats[side];
        if (!this.connected(side) && s.token && s.takeoverCode && s.takeoverCode === code && now <= s.takeoverExpiresAt) {
          matchedSide = side;
          break;
        }
      }
      if (!matchedSide) {
        send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_takeover_code' });
        return;
      }
      this.observers.delete(ws);
      const targetSeat = this.seats[matchedSide];
      targetSeat.token = token();
      targetSeat.socket = ws;
      targetSeat.disconnectedAt = 0;
      targetSeat.graceDeadline = 0;
      targetSeat.graceExpired = false;
      targetSeat.takeoverCode = '';
      targetSeat.takeoverExpiresAt = 0;
      if (message.name) targetSeat.name = cleanPlayerName(message.name, targetSeat.name);
      ws.role = matchedSide;
      this.lastActivity = now;
      this.resumePausedTimers(now);
      send(ws, this.buildWelcome(matchedSide));
      this.emitEvent('seat_taken_over', matchedSide);
      this.handleVoiceOnReconnect(matchedSide);
      this.persist(true);
      this.broadcast();
      return;
    }
    if (role !== 'p1' && role !== 'p2') return;
    if (this.seats[role].socket !== ws) return;

    const now = Date.now();
    this.lastActivity = now;
    const seat = this.seats[role];

    switch (message.type) {
      case 'set_name': {
        const nextName = cleanPlayerName(message.name, seat.name);
        if (nextName !== seat.name) {
          seat.name = nextName;
          this.persist(false);
          this.broadcast();
        }
        break;
      }

      case 'set_lobby_ready': {
        if (this.phase !== 'lobby') return;
        if (typeof message.ready !== 'boolean') {
          send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_message' });
          return;
        }
        seat.lobbyReady = message.ready;
        this.emitEvent(message.ready ? 'lobby_ready' : 'lobby_unready', role);
        if (this.bothConnected() && this.seats.p1.lobbyReady && this.seats.p2.lobbyReady) {
          this.startPrep(now);
          this.persist(true);
        } else {
          this.persist(false);
        }
        this.broadcast();
        break;
      }

      case 'set_room_lock': {
        if (typeof message.locked !== 'boolean') {
          send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_message' });
          return;
        }
        if (this.locked !== message.locked) {
          this.locked = message.locked;
          this.emitEvent(this.locked ? 'room_locked' : 'room_unlocked', role);
          this.persist(true);
          this.broadcast();
        }
        break;
      }

      case 'update_arrangement': {
        if (this.phase !== 'prep' || seat.arrangementLocked) return;
        if (!isValidArrangement(message.queue)) {
          send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_arrangement' });
          return;
        }
        seat.arrangement = message.queue.slice();
        seat.arrangementEdits += 1;
        this.persist(false);
        this.broadcast();
        break;
      }

      case 'lock_arrangement': {
        if (this.phase !== 'prep' || seat.arrangementLocked) return;
        if (message.queue !== undefined) {
          if (!isValidArrangement(message.queue)) {
            send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_arrangement' });
            return;
          }
          seat.arrangement = message.queue.slice();
        }
        if (!isValidArrangement(seat.arrangement)) {
          seat.arrangement = createShuffledArrangement();
        }
        seat.arrangementLocked = true;
        this.emitEvent('arrangement_locked', role);
        if (this.seats.p1.arrangementLocked && this.seats.p2.arrangementLocked) {
          this.startRps(now);
        }
        this.persist(true);
        this.broadcast();
        break;
      }

      case 'unlock_arrangement': {
        if (this.phase !== 'prep' || !seat.arrangementLocked) return;
        if (this.seats.p1.arrangementLocked && this.seats.p2.arrangementLocked) return;
        seat.arrangementLocked = false;
        this.emitEvent('arrangement_unlocked', role);
        this.persist(true);
        this.broadcast();
        break;
      }

      case 'rps_pick': {
        if (this.phase !== 'rps' || this.rpsReveal || !this.bothConnected()) return;
        const choice = String(message.choice || '');
        if (!RPS_CHOICES.includes(choice)) {
          send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_message' });
          return;
        }
        if (seat.rpsChoice) return;
        seat.rpsChoice = choice;
        this.emitEvent('rps_locked', role);
        if (this.seats.p1.rpsChoice && this.seats.p2.rpsChoice) {
          const winner = resolveRpsWinner(this.seats.p1.rpsChoice, this.seats.p2.rpsChoice);
          this.rpsEndsAt = 0;
          this.rpsPausedRemainingMs = 0;
          this.rpsReveal = {
            round: this.rpsRound,
            choices: { p1: this.seats.p1.rpsChoice, p2: this.seats.p2.rpsChoice },
            winner,
            timedOutSides: [],
            endsAt: now + RPS_REVEAL_MS,
          };
          this.emitEvent(winner === 'tie' ? 'rps_tie' : 'rps_decided', winner === 'tie' ? '' : winner);
        }
        this.persist(true);
        this.broadcast();
        break;
      }

      case 'attack_pick': {
        if (this.phase !== 'battle' || !this.bothConnected()) return;
        if (this.currentTurn !== role) return;
        const color = String(message.color || '');
        if (!COLORS.includes(color)) {
          send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_message' });
          return;
        }
        const target = otherSeat(role);
        const beforeQueue = this.liveQueues[target].slice();
        const result = applyKickFromBottom(beforeQueue, color);
        this.liveQueues[target] = result.remaining;
        this.battleLog.push({
          turn: this.turnNumber,
          attacker: role,
          target,
          color,
          timed_out: false,
          hit: result.hit,
          hit_index: result.hitIndex,
          kicked_count: result.kicked.length,
          kicked_beans: result.kicked,
          target_remaining: result.remaining.length,
          before_queue: beforeQueue,
        });
        if (result.remaining.length === 0) {
          this.winner = role;
          this.finishReason = 'cleared';
          this.phase = 'finished';
          this.turnEndsAt = 0;
          this.turnPausedRemainingMs = 0;
          this.seats.p1.rematchReady = false;
          this.seats.p2.rematchReady = false;
          this.emitEvent('match_finished', role);
        } else {
          this.turnNumber += 1;
          this.currentTurn = target;
          this.turnEndsAt = now + TURN_DURATION_MS;
          this.turnPausedRemainingMs = 0;
          this.emitEvent('attack_submitted', role);
        }
        this.persist(true);
        this.broadcast();
        break;
      }

      case 'rematch_ready': {
        if (this.phase !== 'finished') return;
        if (typeof message.ready !== 'boolean') {
          send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_message' });
          return;
        }
        seat.rematchReady = message.ready;
        this.emitEvent(message.ready ? 'rematch_ready' : 'rematch_unready', role);
        if (this.bothConnected() && this.seats.p1.rematchReady && this.seats.p2.rematchReady) {
          this.startPrep(now);
        }
        this.persist(true);
        this.broadcast();
        break;
      }

      case 'offline_action': {
        if (!this.isActiveMatchPhase()) return;
        const oppSide = otherSeat(role);
        const oppSeat = this.seats[oppSide];
        if (this.connected(oppSide) || !oppSeat.token) return;
        const action = String(message.action || '');
        if (action === 'keep_waiting') {
          oppSeat.graceDeadline = now + RECONNECT_GRACE_MS;
          oppSeat.graceExpired = false;
          this.emitEvent('offline_keep_waiting', role);
          this.persist(true);
          this.broadcast();
        } else if (action === 'claim_win') {
          const deadline = oppSeat.graceDeadline || (oppSeat.disconnectedAt + RECONNECT_GRACE_MS);
          if (!oppSeat.graceExpired && now < deadline) {
            send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'grace_not_expired' });
            return;
          }
          for (const side of ['p1', 'p2']) {
            if (!isValidArrangement(this.initialQueues[side])) {
              const arr = isValidArrangement(this.seats[side].arrangement)
                ? this.seats[side].arrangement.slice()
                : createShuffledArrangement();
              this.seats[side].arrangement = arr.slice();
              this.seats[side].arrangementLocked = true;
              this.initialQueues[side] = arr.slice();
              this.liveQueues[side] = arr.slice();
            }
            this.seats[side].rematchReady = false;
            this.seats[side].takeoverCode = '';
            this.seats[side].takeoverExpiresAt = 0;
          }
          this.winner = role;
          this.finishReason = 'opponent_disconnect';
          this.phase = 'finished';
          this.prepEndsAt = 0;
          this.prepPausedRemainingMs = 0;
          this.rpsEndsAt = 0;
          this.rpsPausedRemainingMs = 0;
          this.rpsReveal = null;
          this.turnEndsAt = 0;
          this.turnPausedRemainingMs = 0;
          this.emitEvent('match_finished_disconnect', role);
          this.persist(true);
          this.broadcast();
        } else if (action === 'issue_takeover') {
          oppSeat.takeoverCode = generateTakeoverCode();
          oppSeat.takeoverExpiresAt = now + TAKEOVER_CODE_TTL_MS;
          this.emitEvent('takeover_issued', role);
          this.persist(true);
          this.broadcast();
        } else {
          send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_message' });
        }
        break;
      }

      case 'voice_invite': {
        if (!this.bothConnected()) {
          send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'voice_peer_offline' });
          return;
        }
        if (this.voice.status === 'active') return;
        this.voice.resumeSuggested = false;
        if (this.voice.status === 'ringing') {
          // Both players invited at the same time -> accept immediately
          if (this.voice.callee === role) {
            this.voice.status = 'active';
            this.voice.connectedAt = now;
            this.voice.muted = { p1: false, p2: false };
            this.emitEvent('voice_accepted', role);
            this.broadcast();
          }
          return;
        }
        this.voice.status = 'ringing';
        this.voice.callId = randomBytes(8).toString('hex');
        this.voice.caller = role;
        this.voice.callee = otherSeat(role);
        this.voice.startedAt = now;
        this.voice.connectedAt = 0;
        this.voice.pausedSide = '';
        this.voice.reconnectDeadline = 0;
        this.voice.muted = { p1: false, p2: false };
        this.emitEvent('voice_invited', role);
        this.broadcast();
        break;
      }

      case 'voice_cancel': {
        if (this.voice.status !== 'ringing' || this.voice.caller !== role) return;
        if (message.call_id && String(message.call_id) !== this.voice.callId) return;
        this.resetVoice('cancelled', role);
        this.emitEvent('voice_cancelled', role);
        this.broadcast();
        break;
      }

      case 'voice_accept': {
        if (this.voice.status !== 'ringing' || this.voice.callee !== role) return;
        if (message.call_id && String(message.call_id) !== this.voice.callId) return;
        if (!this.bothConnected()) {
          this.resetVoice('peer_offline', otherSeat(role));
          this.broadcast();
          return;
        }
        this.voice.status = 'active';
        this.voice.connectedAt = now;
        this.voice.muted = { p1: false, p2: false };
        this.emitEvent('voice_accepted', role);
        this.broadcast();
        break;
      }

      case 'voice_reject': {
        if (this.voice.status !== 'ringing' || this.voice.callee !== role) return;
        if (message.call_id && String(message.call_id) !== this.voice.callId) return;
        this.resetVoice('rejected', role);
        this.emitEvent('voice_rejected', role);
        this.broadcast();
        break;
      }

      case 'voice_hangup': {
        if (this.voice.status === 'idle') return;
        if (message.call_id && String(message.call_id) !== this.voice.callId) return;
        const kind = this.voice.status === 'ringing'
          ? (this.voice.caller === role ? 'cancelled' : 'rejected')
          : 'ended';
        this.voice.resumeSuggested = false;
        this.resetVoice(kind, role);
        this.emitEvent(kind === 'ended' ? 'voice_ended' : `voice_${kind}`, role);
        this.broadcast();
        break;
      }

      case 'voice_mute': {
        if (this.voice.status !== 'active') return;
        if (typeof message.muted !== 'boolean') {
          send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_message' });
          return;
        }
        if (this.voice.muted[role] !== message.muted) {
          this.voice.muted[role] = message.muted;
          this.broadcast();
        }
        break;
      }

      case 'voice_signal': {
        if (this.voice.status !== 'active' || !this.bothConnected()) return;
        const callId = String(message.call_id || '');
        if (!callId || callId !== this.voice.callId) return;
        const signalType = String(message.signal_type || '');
        if (!['offer', 'answer', 'ice'].includes(signalType)) {
          send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_message' });
          return;
        }
        const peerSide = otherSeat(role);
        const peerSocket = this.seats[peerSide].socket;
        if (!peerSocket || peerSocket.readyState !== WebSocket.OPEN) return;

        if (signalType === 'offer' || signalType === 'answer') {
          const sdp = typeof message.sdp === 'string' ? message.sdp : '';
          if (!sdp || sdp.length > 24576) {
            send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_message' });
            return;
          }
          send(peerSocket, {
            type: 'voice_signal',
            marker: MARKER,
            room: this.code,
            call_id: callId,
            from: role,
            signal_type: signalType,
            sdp,
          });
        } else {
          const cand = message.candidate;
          if (cand !== null && cand !== undefined) {
            if (typeof cand !== 'object' || Array.isArray(cand) || typeof cand.candidate !== 'string' || cand.candidate.length > 2048) {
              send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_message' });
              return;
            }
          }
          send(peerSocket, {
            type: 'voice_signal',
            marker: MARKER,
            room: this.code,
            call_id: callId,
            from: role,
            signal_type: 'ice',
            candidate: cand ?? null,
          });
        }
        break;
      }

      default:
        send(ws, { type: 'error', marker: MARKER, room: this.code, code: 'invalid_message' });
    }
  }

  startPrep(now) {
    this.matchNumber += 1;
    this.phase = 'prep';
    this.finishReason = '';
    if (this.bothConnected()) {
      this.prepEndsAt = now + PREP_DURATION_MS;
      this.prepPausedRemainingMs = 0;
    } else {
      this.prepEndsAt = 0;
      this.prepPausedRemainingMs = PREP_DURATION_MS;
    }
    this.rpsRound = 1;
    this.rpsEndsAt = 0;
    this.rpsPausedRemainingMs = 0;
    this.rpsReveal = null;
    this.firstTurn = '';
    this.currentTurn = '';
    this.turnNumber = 0;
    this.turnEndsAt = 0;
    this.turnPausedRemainingMs = 0;
    this.initialQueues = { p1: [], p2: [] };
    this.liveQueues = { p1: [], p2: [] };
    this.battleLog = [];
    this.winner = '';
    for (const side of ['p1', 'p2']) {
      const seat = this.seats[side];
      seat.lobbyReady = false;
      seat.rematchReady = false;
      seat.arrangement = createShuffledArrangement();
      seat.arrangementLocked = false;
      seat.arrangementEdits = 0;
      seat.rpsChoice = '';
    }
    this.emitEvent('prep_started', '');
  }

  startRpsRoundTimer(now = Date.now()) {
    if (this.bothConnected()) {
      this.rpsEndsAt = now + RPS_DURATION_MS;
      this.rpsPausedRemainingMs = 0;
    } else {
      this.rpsEndsAt = 0;
      this.rpsPausedRemainingMs = RPS_DURATION_MS;
    }
  }

  startRps(now = Date.now()) {
    for (const side of ['p1', 'p2']) {
      if (!isValidArrangement(this.seats[side].arrangement)) {
        this.seats[side].arrangement = createShuffledArrangement();
      }
      this.seats[side].arrangementLocked = true;
      this.seats[side].rpsChoice = '';
      this.initialQueues[side] = this.seats[side].arrangement.slice();
      this.liveQueues[side] = this.seats[side].arrangement.slice();
    }
    this.phase = 'rps';
    this.prepEndsAt = 0;
    this.prepPausedRemainingMs = 0;
    this.rpsRound = 1;
    this.rpsReveal = null;
    this.startRpsRoundTimer(now);
    this.emitEvent('rps_started', '');
  }

  startBattle(firstSide, now = Date.now()) {
    this.phase = 'battle';
    this.rpsEndsAt = 0;
    this.rpsPausedRemainingMs = 0;
    this.rpsReveal = null;
    this.seats.p1.rpsChoice = '';
    this.seats.p2.rpsChoice = '';
    this.firstTurn = firstSide;
    this.currentTurn = firstSide;
    this.turnNumber = 1;
    this.turnEndsAt = now + TURN_DURATION_MS;
    this.turnPausedRemainingMs = 0;
    this.battleLog = [];
    this.emitEvent('battle_started', firstSide);
  }

  tick(now) {
    let changed = false;
    let shouldPersist = false;
    for (const side of ['p1', 'p2']) {
      const seat = this.seats[side];
      if (seat.takeoverCode && seat.takeoverExpiresAt > 0 && now >= seat.takeoverExpiresAt) {
        seat.takeoverCode = '';
        seat.takeoverExpiresAt = 0;
        changed = true;
        shouldPersist = true;
      }
      if (seat.token && !this.connected(side) && seat.disconnectedAt) {
        const deadline = seat.graceDeadline || (seat.disconnectedAt + RECONNECT_GRACE_MS);
        if (now >= deadline) {
          if (this.isActiveMatchPhase()) {
            if (!seat.graceExpired) {
              seat.graceExpired = true;
              this.emitEvent('seat_grace_expired', side);
              changed = true;
              shouldPersist = true;
            }
          } else {
            seat.token = '';
            seat.disconnectedAt = 0;
            seat.graceDeadline = 0;
            seat.graceExpired = false;
            seat.takeoverCode = '';
            seat.takeoverExpiresAt = 0;
            seat.lobbyReady = false;
            seat.rematchReady = false;
            seat.name = side === 'p1' ? '玩家 1' : '玩家 2';
            changed = true;
            shouldPersist = true;
          }
        }
      }
    }

    if (this.phase === 'prep' && this.bothConnected() && this.prepEndsAt > 0 && now >= this.prepEndsAt) {
      this.startRps(now);
      changed = true;
      shouldPersist = true;
    }

    if (this.phase === 'rps' && !this.rpsReveal && this.bothConnected() && this.rpsEndsAt > 0 && now >= this.rpsEndsAt) {
      const outcome = resolveRpsTimeout(this.seats.p1.rpsChoice, this.seats.p2.rpsChoice);
      this.rpsEndsAt = 0;
      this.rpsPausedRemainingMs = 0;
      this.rpsReveal = {
        round: this.rpsRound,
        choices: { p1: this.seats.p1.rpsChoice, p2: this.seats.p2.rpsChoice },
        winner: outcome.winner,
        timedOutSides: outcome.timedOutSides,
        endsAt: now + RPS_REVEAL_MS,
      };
      this.emitEvent(outcome.winner === 'tie' ? 'rps_timeout_tie' : 'rps_timeout_forfeit', outcome.loser);
      changed = true;
      shouldPersist = true;
    } else if (this.phase === 'rps' && this.rpsReveal && now >= this.rpsReveal.endsAt) {
      if (this.rpsReveal.winner === 'tie') {
        this.rpsRound += 1;
        this.seats.p1.rpsChoice = '';
        this.seats.p2.rpsChoice = '';
        this.rpsReveal = null;
        this.startRpsRoundTimer(now);
        this.emitEvent('rps_rematch', '');
      } else {
        this.startBattle(this.rpsReveal.winner, now);
      }
      changed = true;
      shouldPersist = true;
    }

    if (this.phase === 'battle' && this.bothConnected() && this.turnEndsAt > 0 && now >= this.turnEndsAt) {
      const skippedActor = this.currentTurn;
      const target = otherSeat(skippedActor);
      const beforeQueue = this.liveQueues[target].slice();
      this.battleLog.push({
        turn: this.turnNumber,
        attacker: skippedActor,
        target,
        color: '',
        timed_out: true,
        hit: false,
        hit_index: -1,
        kicked_count: 0,
        kicked_beans: [],
        target_remaining: beforeQueue.length,
        before_queue: beforeQueue,
      });
      this.turnNumber += 1;
      this.currentTurn = target;
      this.turnEndsAt = now + TURN_DURATION_MS;
      this.turnPausedRemainingMs = 0;
      this.emitEvent('turn_timeout', skippedActor);
      changed = true;
      shouldPersist = true;
    }

    if (this.voice.status === 'ringing' && now - this.voice.startedAt >= VOICE_RING_TIMEOUT_MS) {
      const caller = this.voice.caller;
      this.resetVoice('timeout', caller);
      this.emitEvent('voice_timeout', caller);
      changed = true;
    }

    if (this.voice.status === 'active' && this.voice.pausedSide && this.voice.reconnectDeadline > 0 && now >= this.voice.reconnectDeadline) {
      const dropped = this.voice.pausedSide === 'both' ? 'p1' : this.voice.pausedSide;
      this.resetVoice('peer_offline', dropped);
      this.voice.resumeSuggested = true;
      this.emitEvent('voice_ended', dropped);
      changed = true;
      shouldPersist = true;
    }

    if (shouldPersist) this.persist(true);
    return changed;
  }

  computeStats() {
    const initSide = side => ({
      attacks: 0,
      hits: 0,
      misses: 0,
      timeouts: 0,
      total_kicked: 0,
      max_kick: 0,
      remaining: this.liveQueues[side].length,
    });
    const stats = {
      total_turns: this.battleLog.length,
      p1: initSide('p1'),
      p2: initSide('p2'),
    };
    for (const entry of this.battleLog) {
      const s = stats[entry.attacker];
      if (entry.timed_out) {
        s.timeouts += 1;
        continue;
      }
      s.attacks += 1;
      if (entry.hit) {
        s.hits += 1;
        s.total_kicked += entry.kicked_count;
        if (entry.kicked_count > s.max_kick) s.max_kick = entry.kicked_count;
      } else {
        s.misses += 1;
      }
    }
    return stats;
  }

  // Personalized snapshot: strictly enforces fog-of-war before phase === 'finished'.
  snapshotFor(recipientRole, now = Date.now()) {
    const isPlayer = recipientRole === 'p1' || recipientRole === 'p2';
    const seatSummary = side => {
      const seat = this.seats[side];
      const isOnline = this.connected(side);
      const deadline = seat.graceDeadline || (seat.disconnectedAt ? seat.disconnectedAt + RECONNECT_GRACE_MS : 0);
      return {
        connected: isOnline,
        occupied: Boolean(seat.token),
        name: seat.name,
        disconnected_ms: (!isOnline && seat.disconnectedAt) ? Math.max(0, now - seat.disconnectedAt) : 0,
        grace_remaining_ms: (!isOnline && seat.token && deadline) ? Math.max(0, deadline - now) : 0,
        grace_expired: Boolean(!isOnline && seat.token && seat.graceExpired),
        lobby_ready: seat.lobbyReady,
        arrangement_locked: seat.arrangementLocked,
        arrangement_edits: seat.arrangementEdits,
        rps_picked: Boolean(seat.rpsChoice),
        rematch_ready: seat.rematchReady,
      };
    };
    let offlineRecovery = null;
    if (isPlayer && this.isActiveMatchPhase()) {
      const oppSide = otherSeat(recipientRole);
      const oppSeat = this.seats[oppSide];
      if (!this.connected(oppSide) && oppSeat.token) {
        const deadline = oppSeat.graceDeadline || (oppSeat.disconnectedAt ? oppSeat.disconnectedAt + RECONNECT_GRACE_MS : now + RECONNECT_GRACE_MS);
        const hasValidTakeover = Boolean(oppSeat.takeoverCode && oppSeat.takeoverExpiresAt > now);
        offlineRecovery = {
          target_side: oppSide,
          grace_remaining_ms: Math.max(0, deadline - now),
          grace_expired: Boolean(oppSeat.graceExpired || now >= deadline),
          can_claim_win: Boolean(oppSeat.graceExpired || now >= deadline),
          takeover_code: hasValidTakeover ? oppSeat.takeoverCode : '',
          takeover_remaining_ms: hasValidTakeover ? Math.max(0, oppSeat.takeoverExpiresAt - now) : 0,
        };
      }
    }
    const takeoverAvailable = !isPlayer && ['p1', 'p2'].some(side => {
      const s = this.seats[side];
      return !this.connected(side) && Boolean(s.token) && Boolean(s.takeoverCode) && s.takeoverExpiresAt > now;
    });
    const base = {
      type: 'state',
      marker: MARKER,
      room: this.code,
      seq: this.seq,
      match_number: this.matchNumber,
      phase: this.phase,
      both_connected: this.bothConnected(),
      locked: Boolean(this.locked),
      players: {
        p1: seatSummary('p1'),
        p2: seatSummary('p2'),
      },
      spectators: this.observers.size,
      event: { seq: this.eventSeq, kind: this.eventKind, actor: this.eventActor },
      server_time: now,
      offline_recovery: offlineRecovery,
      takeover_available: takeoverAvailable,
      voice: {
        status: this.voice.status,
        call_id: this.voice.callId,
        caller: this.voice.caller,
        callee: this.voice.callee,
        ring_remaining_ms: this.voice.status === 'ringing' ? Math.max(0, VOICE_RING_TIMEOUT_MS - (now - this.voice.startedAt)) : 0,
        connected_ms: this.voice.status === 'active' ? Math.max(0, now - this.voice.connectedAt) : 0,
        reconnecting: this.voice.status === 'active' && Boolean(this.voice.pausedSide),
        reconnect_remaining_ms: (this.voice.status === 'active' && this.voice.pausedSide && this.voice.reconnectDeadline > 0)
          ? Math.max(0, this.voice.reconnectDeadline - now)
          : 0,
        muted: { p1: this.voice.muted.p1, p2: this.voice.muted.p2 },
        notice: { ...this.voice.lastNotice },
      },
    };

    if (this.phase === 'prep') {
      base.prep = {
        remaining_ms: this.bothConnected()
          ? Math.max(0, this.prepEndsAt - now)
          : Math.max(0, this.prepPausedRemainingMs || (this.prepEndsAt - now)),
        duration_ms: PREP_DURATION_MS,
        timer_paused: !this.bothConnected(),
        your_queue: isPlayer ? this.seats[recipientRole].arrangement.slice() : [],
        your_locked: isPlayer ? this.seats[recipientRole].arrangementLocked : false,
      };
    } else if (this.phase === 'rps') {
      base.rps = {
        round: this.rpsRound,
        your_choice: isPlayer ? this.seats[recipientRole].rpsChoice : '',
        remaining_ms: this.rpsReveal
          ? 0
          : this.bothConnected()
            ? Math.max(0, this.rpsEndsAt - now)
            : Math.max(0, this.rpsPausedRemainingMs || (this.rpsEndsAt - now)),
        duration_ms: RPS_DURATION_MS,
        timer_paused: !this.bothConnected() && !this.rpsReveal,
        reveal: this.rpsReveal
          ? {
              round: this.rpsReveal.round,
              choices: { ...this.rpsReveal.choices },
              winner: this.rpsReveal.winner,
              timed_out_sides: Array.isArray(this.rpsReveal.timedOutSides) ? this.rpsReveal.timedOutSides.slice() : [],
              remaining_ms: Math.max(0, this.rpsReveal.endsAt - now),
            }
          : null,
      };
    } else if (this.phase === 'battle') {
      // ASYMMETRIC FOG-OF-WAR:
      // - Attackers NEVER learn their own attack's hit/miss/kicked count or opponent's queue/remaining before phase === 'finished'.
      // - Defenders IMMEDIATELY see their own updated live queue and which of their own beans were just removed.
      // - Spectators see neither side's queue nor attack outcomes until phase === 'finished'.
      base.battle = {
        first_turn: this.firstTurn,
        current_turn: this.currentTurn,
        turn_number: this.turnNumber,
        turn_remaining_ms: this.bothConnected()
          ? Math.max(0, this.turnEndsAt - now)
          : Math.max(0, this.turnPausedRemainingMs || (this.turnEndsAt - now)),
        turn_duration_ms: TURN_DURATION_MS,
        turn_timer_paused: !this.bothConnected(),
        your_initial_queue: isPlayer ? this.initialQueues[recipientRole].slice() : [],
        your_queue: isPlayer ? this.liveQueues[recipientRole].slice() : [],
        your_remaining: isPlayer ? this.liveQueues[recipientRole].length : 0,
        your_attacks: isPlayer
          ? this.battleLog
              .filter(entry => entry.attacker === recipientRole)
              .map(entry => ({ turn: entry.turn, color: entry.color, timed_out: Boolean(entry.timed_out) }))
          : [],
        your_incoming: isPlayer
          ? this.battleLog
              .filter(entry => entry.target === recipientRole)
              .map(entry => ({
                turn: entry.turn,
                attacker: entry.attacker,
                timed_out: Boolean(entry.timed_out),
                hit: entry.hit,
                hit_index: entry.hit_index,
                removed_count: entry.kicked_count,
                removed_beans: entry.kicked_beans.slice(),
                remaining_count: entry.target_remaining,
                before_queue: entry.before_queue.slice(),
              }))
          : [],
        turn_timeline: this.battleLog.map(entry => ({
          turn: entry.turn,
          attacker: entry.attacker,
          timed_out: Boolean(entry.timed_out),
        })),
      };
    } else if (this.phase === 'finished') {
      // GRAND REVEAL: Full initial lineups, full round-by-round kick & shift log, final queues and statistics.
      base.reveal = {
        winner: this.winner,
        finish_reason: this.finishReason || 'cleared',
        first_turn: this.firstTurn,
        initial_queues: {
          p1: this.initialQueues.p1.slice(),
          p2: this.initialQueues.p2.slice(),
        },
        final_queues: {
          p1: this.liveQueues.p1.slice(),
          p2: this.liveQueues.p2.slice(),
        },
        battle_log: this.battleLog.map(entry => ({
          turn: entry.turn,
          attacker: entry.attacker,
          target: entry.target,
          color: entry.color,
          timed_out: Boolean(entry.timed_out),
          hit: entry.hit,
          hit_index: entry.hit_index,
          kicked_count: entry.kicked_count,
          kicked_beans: entry.kicked_beans.slice(),
          target_remaining: entry.target_remaining,
        })),
        stats: this.computeStats(),
      };
    }

    return base;
  }

  broadcast() {
    this.seq += 1;
    const now = Date.now();
    for (const side of ['p1', 'p2']) {
      const socket = this.seats[side].socket;
      if (socket?.readyState === WebSocket.OPEN) {
        send(socket, this.snapshotFor(side, now));
      }
    }
    if (this.observers.size > 0) {
      const spectatorPayload = JSON.stringify(this.snapshotFor('spectator', now));
      for (const socket of this.observers) {
        if (socket.bufferedAmount > MAX_BUFFERED_BYTES) socket.terminate();
        else if (socket.readyState === WebSocket.OPEN) socket.send(spectatorPayload);
        else this.observers.delete(socket);
      }
    }
  }
}

function roomFor(code, onPersist = null) {
  if (!rooms.has(code)) rooms.set(code, new Room(code, onPersist));
  return rooms.get(code);
}

export function startAuthoritativeServer(options = {}) {
  const host = options.host ?? HOST;
  const port = options.port ?? PORT;
  const staticRoot = resolve(options.staticRoot ?? STATIC_ROOT);
  const snapshotFile = resolveSnapshotFile(options.snapshotFile);
  let persistTimer = null;

  function persistRoomsNow() {
    if (!snapshotFile) return;
    if (persistTimer) {
      clearTimeout(persistTimer);
      persistTimer = null;
    }
    try {
      const now = Date.now();
      const serialized = [];
      for (const room of rooms.values()) {
        const hasSeats = Boolean(room.seats.p1.token || room.seats.p2.token);
        if (hasSeats && now - room.lastActivity <= ROOM_IDLE_MS) {
          serialized.push(room.toJSON(now));
        }
      }
      mkdirSync(dirname(snapshotFile), { recursive: true });
      const payload = JSON.stringify({ version: 1, marker: MARKER, saved_at: now, rooms: serialized }, null, 2);
      const tmpFile = `${snapshotFile}.tmp.${process.pid}.${now}`;
      writeFileSync(tmpFile, payload, 'utf8');
      renameSync(tmpFile, snapshotFile);
    } catch (error) {
      console.error(JSON.stringify({ marker: MARKER, status: 'persist_error', error: String(error) }));
    }
  }

  function schedulePersist(immediate = true) {
    if (!snapshotFile) return;
    if (immediate) {
      persistRoomsNow();
      return;
    }
    if (!persistTimer) {
      persistTimer = setTimeout(() => {
        persistTimer = null;
        persistRoomsNow();
      }, 250).unref();
    }
  }

  let restoredRoomCount = 0;
  if (snapshotFile && existsSync(snapshotFile)) {
    try {
      const raw = JSON.parse(readFileSync(snapshotFile, 'utf8'));
      const now = Date.now();
      if (raw && raw.version === 1 && raw.marker === MARKER && Array.isArray(raw.rooms)) {
        for (const item of raw.rooms) {
          if (rooms.size >= MAX_ROOMS) break;
          const restored = Room.fromJSON(item, now, schedulePersist);
          if (restored && !rooms.has(restored.code)) {
            rooms.set(restored.code, restored);
            restoredRoomCount += 1;
          }
        }
      }
    } catch (error) {
      console.error(JSON.stringify({ marker: MARKER, status: 'restore_error', error: String(error) }));
    }
  }

  const httpServer = createServer(async (request, response) => {
    try {
      const reqHost = request.headers.host || 'localhost';
      const url = new URL(request.url || '/', `http://${reqHost}`);
      if (url.pathname === '/healthz') {
        let waitingPublicRooms = 0;
        for (const r of rooms.values()) {
          if (!r.locked && r.phase === 'lobby' && (!r.seats.p1.token || !r.seats.p2.token) && (r.connected('p1') || r.connected('p2'))) {
            waitingPublicRooms += 1;
          }
        }
        response.writeHead(200, {
          'content-type': 'application/json; charset=utf-8',
          'cache-control': 'no-store',
          'access-control-allow-origin': '*',
        });
        response.end(JSON.stringify({
          ok: true,
          marker: MARKER,
          rooms: rooms.size,
          waiting_public_rooms: waitingPublicRooms,
          clients: websocketServer.clients.size,
          uptime: process.uptime(),
          snapshot_enabled: Boolean(snapshotFile),
          restored_rooms: restoredRoomCount,
        }));
        return;
      }
      if (url.pathname === '/multiplayer/bootstrap.json') {
        const proto = request.headers['x-forwarded-proto'] === 'https' ? 'wss' : 'ws';
        response.writeHead(200, {
          'content-type': 'application/json; charset=utf-8',
          'cache-control': 'no-store',
        });
        response.end(JSON.stringify({
          version: 1,
          build: MARKER,
          signalingUrl: `${proto}://${reqHost}/ws`,
          iceTransportPolicy: 'all',
          iceServers: ICE_SERVERS,
        }));
        return;
      }
      let pathname = decodeURIComponent(url.pathname);
      if (pathname === '/') pathname = '/index.html';
      const relative = normalize(pathname).replace(/^([/\\])+/, '');
      const filePath = resolve(staticRoot, relative);
      if (!filePath.startsWith(staticRoot + '/') && filePath !== staticRoot) throw new Error('invalid path');
      const info = await stat(filePath);
      if (!info.isFile()) throw new Error('not a file');
      const physicalRoot = await realpath(staticRoot);
      const physicalFile = await realpath(filePath);
      if (!physicalFile.startsWith(physicalRoot + '/') || relative.split('/').some(part => part.startsWith('.'))) {
        throw new Error('invalid path');
      }
      if (!['GET', 'HEAD'].includes(request.method)) {
        response.writeHead(405);
        response.end();
        return;
      }
      response.writeHead(200, {
        'content-type': MIME.get(extname(filePath).toLowerCase()) || 'application/octet-stream',
        'cache-control': filePath.endsWith('index.html') ? 'no-store' : 'public, max-age=3600',
        'x-content-type-options': 'nosniff',
        'content-length': info.size,
      });
      if (request.method === 'HEAD') response.end();
      else await pipeline(createReadStream(physicalFile), response);
    } catch {
      if (response.headersSent) { response.destroy(); return; }
      response.writeHead(404, { 'content-type': 'text/plain; charset=utf-8' });
      response.end('Not found');
    }
  });

  const websocketServer = new WebSocketServer({ noServer: true, maxPayload: 32768 });

  httpServer.on('upgrade', (request, socket, head) => {
    let url;
    try { url = new URL(request.url || '/', `http://${request.headers.host || 'localhost'}`); }
    catch { socket.destroy(); return; }
    const origin = request.headers.origin;
    let sameOrigin = false;
    try {
      sameOrigin = Boolean(origin) && ['http:', 'https:'].includes(new URL(origin).protocol) && new URL(origin).host === request.headers.host;
    } catch {}
    const originAllowed = !origin || sameOrigin || allowedOrigins.has(origin) || (ALLOW_LOCAL_ORIGINS && isLocalOrLanOrigin(origin));
    if (websocketServer.clients.size >= MAX_CLIENTS || !originAllowed) {
      socket.destroy();
      return;
    }
    if (url.pathname !== '/ws') {
      socket.destroy();
      return;
    }
    const mode = url.searchParams.get('mode') === 'quick' ? 'quick' : 'direct';
    const roomCode = mode === 'quick' ? '' : cleanRoomCode(url.searchParams.get('room'));
    if (mode === 'direct' && (!roomCode || (!rooms.has(roomCode) && rooms.size >= MAX_ROOMS))) {
      socket.destroy();
      return;
    }
    const resumeToken = url.searchParams.get('resume') || '';
    const requestedName = url.searchParams.get('name') || '';
    const takeoverCode = url.searchParams.get('takeover') || '';
    websocketServer.handleUpgrade(request, socket, head, ws => {
      websocketServer.emit('connection', ws, request, mode, roomCode, resumeToken, requestedName, takeoverCode);
    });
  });

  websocketServer.on('connection', (ws, _request, mode, roomCode, resumeToken, requestedName, takeoverCode) => {
    let room = null;
    let joinMode = 'direct';
    if (mode === 'quick') {
      const resolved = resolveQuickMatchRoom(rooms, schedulePersist);
      if (!resolved) {
        ws.close(1013, 'server full');
        return;
      }
      room = resolved.room;
      joinMode = resolved.joinMode;
    } else {
      room = roomFor(roomCode, schedulePersist);
    }
    ws.alive = true;
    ws.on('pong', () => { ws.alive = true; });
    let msgWindow = Date.now();
    let msgCount = 0;
    room.claim(ws, mode === 'quick' ? '' : resumeToken, requestedName, mode === 'quick' ? '' : takeoverCode, joinMode);
    ws.on('message', data => {
      try {
        const now = Date.now();
        if (now - msgWindow >= 1000) { msgWindow = now; msgCount = 0; }
        if (++msgCount > 80) { ws.close(1008, 'rate exceeded'); return; }
        const message = JSON.parse(data.toString());
        room.handleMessage(ws, message);
      } catch {
        send(ws, { type: 'error', marker: MARKER, room: room.code, code: 'invalid_message' });
      }
    });
    ws.on('close', (code, reasonBuf) => {
      const reason = Buffer.isBuffer(reasonBuf) ? reasonBuf.toString('utf8') : String(reasonBuf || '');
      const intentionalLeave = (code === 1000 && reason !== 'reconnect') || code === 1001;
      room.release(ws, { intentionalLeave });
    });
    ws.on('error', () => room.release(ws));
  });

  const pingInterval = setInterval(() => {
    for (const ws of websocketServer.clients) {
      if (!ws.alive) { ws.terminate(); continue; }
      ws.alive = false;
      ws.ping();
    }
  }, 15_000).unref();

  let lastHeartbeat = 0;
  let lastPrepSync = 0;
  const tickInterval = setInterval(() => {
    const now = Date.now();
    const prepDue = now - lastPrepSync >= 500;
    const heartbeatDue = now - lastHeartbeat >= 2000;
    if (prepDue) lastPrepSync = now;
    if (heartbeatDue) lastHeartbeat = now;

    for (const [code, room] of rooms) {
      const changed = room.tick(now);
      const hasSockets = room.connected('p1') || room.connected('p2') || room.observers.size > 0;
      if (hasSockets && (changed || (prepDue && (room.phase === 'prep' || room.phase === 'rps' || room.phase === 'battle' || room.voice.status === 'ringing' || Boolean(room.voice.pausedSide))) || heartbeatDue)) {
        room.broadcast();
      }
      if (!hasSockets && now - room.lastActivity > ROOM_IDLE_MS) {
        rooms.delete(code);
        schedulePersist(true);
      }
    }
  }, 100).unref();

  httpServer.listen(port, host, () => {
    const actualPort = httpServer.address().port;
    console.log(JSON.stringify({
      marker: MARKER,
      status: 'listening',
      host,
      port: actualPort,
      staticRoot,
      prepDurationMs: PREP_DURATION_MS,
      rpsDurationMs: RPS_DURATION_MS,
      turnDurationMs: TURN_DURATION_MS,
      reconnectGraceMs: RECONNECT_GRACE_MS,
      voiceReconnectGraceMs: VOICE_RECONNECT_GRACE_MS,
      snapshotFile: snapshotFile || null,
      restoredRooms: restoredRoomCount,
    }));
  });

  const shutdown = () => {
    clearInterval(pingInterval);
    clearInterval(tickInterval);
    persistRoomsNow();
    for (const room of rooms.values()) {
      for (const side of ['p1', 'p2']) room.seats[side].socket?.close(1012, 'server restart');
      for (const observer of room.observers) observer.close(1012, 'server restart');
    }
    httpServer.close(() => process.exit(0));
    setTimeout(() => process.exit(1), 3000).unref();
  };

  for (const signal of ['SIGINT', 'SIGTERM']) {
    process.on(signal, shutdown);
  }

  return { httpServer, websocketServer, shutdown };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  startAuthoritativeServer();
}
