export const PROTOCOL_BUILD = 'tangdou-online-v1' as const;
export const MAX_MESSAGE_BYTES = 32768;
export const COLORS = ['red', 'green', 'blue', 'yellow', 'brown'] as const;
export type BeanColor = (typeof COLORS)[number];

export const BEANS_PER_COLOR = 5;
export const QUEUE_LENGTH = 25;

export const RPS_CHOICES = ['rock', 'paper', 'scissors'] as const;
export type RpsChoice = (typeof RPS_CHOICES)[number];

export const PHASES = ['lobby', 'prep', 'rps', 'battle', 'finished'] as const;
export type GamePhase = (typeof PHASES)[number];

export const ROLES = ['p1', 'p2', 'spectator'] as const;
export type PlayerRole = (typeof ROLES)[number];
export type SeatSide = 'p1' | 'p2';

export interface GameRules {
  colors: BeanColor[];
  beans_per_color: number;
  queue_length: number;
  prep_duration_ms: number;
  rps_duration_ms: number;
  turn_duration_ms: number;
  reconnect_grace_ms: number;
  room_idle_ms: number;
}

export interface WelcomePacket {
  type: 'welcome';
  marker: typeof PROTOCOL_BUILD;
  room: string;
  role: PlayerRole;
  resume_token: string;
  locked?: boolean;
  join_mode?: 'direct' | 'quick_matched' | 'quick_created';
  rules: GameRules;
}

export interface SeatSummary {
  connected: boolean;
  occupied?: boolean;
  name: string;
  disconnected_ms: number;
  grace_remaining_ms: number;
  grace_expired: boolean;
  lobby_ready: boolean;
  arrangement_locked: boolean;
  arrangement_edits: number;
  rps_picked: boolean;
  rematch_ready: boolean;
  platform?: string;
}

export interface OfflineRecovery {
  target_side: SeatSide;
  grace_remaining_ms: number;
  grace_expired: boolean;
  can_claim_win: boolean;
  takeover_code: string;
  takeover_remaining_ms: number;
}

export interface VoiceState {
  status: 'idle' | 'ringing' | 'active';
  call_id: string;
  caller: SeatSide | '';
  callee: SeatSide | '';
  ring_remaining_ms: number;
  connected_ms: number;
  reconnecting: boolean;
  reconnect_remaining_ms: number;
  muted: { p1: boolean; p2: boolean };
  notice: { seq: number; kind: string; actor: string };
  platforms?: { p1: string; p2: string };
  recommended_transport?: 'webrtc' | 'wx_voip' | 'voice_clip';
}

export interface PrepState {
  remaining_ms: number;
  duration_ms: number;
  timer_paused: boolean;
  your_queue: BeanColor[];
  your_locked: boolean;
}

export interface RpsReveal {
  round: number;
  choices: { p1: RpsChoice | ''; p2: RpsChoice | '' };
  winner: SeatSide | 'tie';
  timed_out_sides: SeatSide[];
  remaining_ms: number;
}

export interface RpsState {
  round: number;
  your_choice: RpsChoice | '';
  remaining_ms: number;
  duration_ms: number;
  timer_paused: boolean;
  reveal: RpsReveal | null;
}

export interface YourAttackEntry {
  turn: number;
  color: BeanColor | '';
  timed_out: boolean;
}

export interface YourIncomingEntry {
  turn: number;
  attacker: SeatSide;
  timed_out: boolean;
  hit: boolean;
  hit_index: number;
  removed_count: number;
  removed_beans: BeanColor[];
  remaining_count: number;
  before_queue: BeanColor[];
}

export interface TimelineEntry {
  turn: number;
  attacker: SeatSide;
  timed_out: boolean;
}

export interface BattleState {
  first_turn: SeatSide;
  current_turn: SeatSide;
  turn_number: number;
  turn_remaining_ms: number;
  turn_duration_ms: number;
  turn_timer_paused: boolean;
  your_initial_queue: BeanColor[];
  your_queue: BeanColor[];
  your_remaining: number;
  your_attacks: YourAttackEntry[];
  your_incoming: YourIncomingEntry[];
  turn_timeline: TimelineEntry[];
}

export interface BattleLogEntry {
  turn: number;
  attacker: SeatSide;
  target: SeatSide;
  color: BeanColor | '';
  timed_out: boolean;
  hit: boolean;
  hit_index: number;
  kicked_count: number;
  kicked_beans: BeanColor[];
  target_remaining: number;
}

export interface SideStats {
  attacks: number;
  hits: number;
  misses: number;
  timeouts: number;
  total_kicked: number;
  max_kick: number;
  remaining: number;
}

export interface RevealState {
  winner: SeatSide;
  finish_reason: 'cleared' | 'opponent_disconnect';
  first_turn: SeatSide;
  initial_queues: { p1: BeanColor[]; p2: BeanColor[] };
  final_queues: { p1: BeanColor[]; p2: BeanColor[] };
  battle_log: BattleLogEntry[];
  stats: {
    total_turns: number;
    p1: SideStats;
    p2: SideStats;
  };
}

export interface StatePacket {
  type: 'state';
  marker: typeof PROTOCOL_BUILD;
  room: string;
  seq: number;
  match_number: number;
  phase: GamePhase;
  both_connected: boolean;
  locked: boolean;
  players: { p1: SeatSummary; p2: SeatSummary };
  spectators: number;
  event: { seq: number; kind: string; actor: string };
  server_time: number;
  offline_recovery: OfflineRecovery | null;
  takeover_available: boolean;
  voice: VoiceState;
  prep?: PrepState;
  rps?: RpsState;
  battle?: BattleState;
  reveal?: RevealState;
}

export interface VoiceSignalPacket {
  type: 'voice_signal';
  marker: typeof PROTOCOL_BUILD;
  room: string;
  call_id: string;
  from: SeatSide;
  signal_type: 'offer' | 'answer' | 'ice';
  sdp?: string;
  candidate?: RTCIceCandidateInit | null;
}

export interface VoiceClipPacket {
  type: 'voice_clip';
  marker: typeof PROTOCOL_BUILD;
  room: string;
  call_id: string;
  from: SeatSide;
  clip_id: string;
  duration_ms: number;
  mime: string;
}

export interface ErrorPacket {
  type: 'error';
  marker: typeof PROTOCOL_BUILD;
  room: string;
  code: string;
}

export interface PongPacket {
  type: 'pong';
  marker: typeof PROTOCOL_BUILD;
  room: string;
  client_msec: number;
  server_time: number;
}

export type ServerPacket =
  | WelcomePacket
  | StatePacket
  | VoiceSignalPacket
  | VoiceClipPacket
  | ErrorPacket
  | PongPacket;

export function sanitizeRoomCode(raw: string): string {
  const input = String(raw || '').trim();
  const match = input.match(/[?&]room=([A-Za-z0-9]{4,8})/i);
  const candidate = match ? match[1] : input.replace(/[^A-Za-z0-9]/g, '');
  return candidate.toUpperCase().slice(0, 8);
}

export function isValidRoomCode(code: string): boolean {
  return /^[A-Z0-9]{4,8}$/.test(code);
}

export function generateRandomRoomCode(): string {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  let out = '';
  for (let i = 0; i < 6; i += 1) {
    out += alphabet[Math.floor(Math.random() * alphabet.length)];
  }
  return out;
}

export function isValidColor(value: unknown): value is BeanColor {
  return typeof value === 'string' && (COLORS as readonly string[]).includes(value);
}

export function isValidArrangement(queue: unknown): queue is BeanColor[] {
  if (!Array.isArray(queue) || queue.length !== QUEUE_LENGTH) return false;
  const counts: Record<BeanColor, number> = {
    red: 0,
    green: 0,
    blue: 0,
    yellow: 0,
    brown: 0,
  };
  for (const item of queue) {
    if (!isValidColor(item)) return false;
    counts[item] += 1;
  }
  return COLORS.every(c => counts[c] === BEANS_PER_COLOR);
}

export function makePresetArrangement(kind: 'shuffle' | 'rainbow' | 'grouped'): BeanColor[] {
  const result: BeanColor[] = [];
  if (kind === 'rainbow') {
    for (let i = 0; i < BEANS_PER_COLOR; i += 1) {
      for (const c of COLORS) result.push(c);
    }
    return result;
  }
  if (kind === 'grouped') {
    for (const c of COLORS) {
      for (let i = 0; i < BEANS_PER_COLOR; i += 1) result.push(c);
    }
    return result;
  }
  for (const c of COLORS) {
    for (let i = 0; i < BEANS_PER_COLOR; i += 1) result.push(c);
  }
  for (let i = result.length - 1; i > 0; i -= 1) {
    const j = Math.floor(Math.random() * (i + 1));
    const tmp = result[i];
    result[i] = result[j];
    result[j] = tmp;
  }
  return result;
}

export function moveBeanInsert(queue: BeanColor[], fromIdx: number, toIdx: number): BeanColor[] {
  if (
    fromIdx === toIdx ||
    fromIdx < 0 ||
    toIdx < 0 ||
    fromIdx >= queue.length ||
    toIdx >= queue.length
  ) {
    return queue.slice();
  }
  const next = queue.slice();
  const [moved] = next.splice(fromIdx, 1);
  next.splice(toIdx, 0, moved);
  return next;
}

export function applyKickFromBottom(queue: BeanColor[], color: BeanColor) {
  const hitIndex = queue.indexOf(color);
  if (hitIndex < 0) {
    return {
      hit: false,
      hitIndex: -1,
      kickedCount: 0,
      kicked: [] as BeanColor[],
      remaining: queue.slice(),
    };
  }
  const kicked = queue.slice(0, hitIndex + 1);
  const remaining = queue.slice(hitIndex + 1);
  return {
    hit: true,
    hitIndex,
    kickedCount: kicked.length,
    kicked,
    remaining,
  };
}

export function otherSeat(side: SeatSide): SeatSide {
  return side === 'p1' ? 'p2' : 'p1';
}

export function decodeServerPacket(
  text: string,
  expectedRoom: string,
  lastSeq: number,
): ServerPacket | null {
  if (!text || text.length > MAX_MESSAGE_BYTES * 2) return null;
  let raw: Record<string, unknown>;
  try {
    const parsed = JSON.parse(text);
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return null;
    raw = parsed as Record<string, unknown>;
  } catch {
    return null;
  }
  if (raw.marker !== PROTOCOL_BUILD) return null;
  const msgType = String(raw.type || '');
  if (msgType === 'welcome') {
    const room = String(raw.room || '');
    const role = String(raw.role || '');
    if (!isValidRoomCode(room) || !(ROLES as readonly string[]).includes(role)) return null;
    if (expectedRoom && room !== expectedRoom) return null;
    return raw as unknown as WelcomePacket;
  }
  if (expectedRoom && String(raw.room || '') !== expectedRoom) return null;
  if (msgType === 'pong' || msgType === 'error' || msgType === 'voice_signal' || msgType === 'voice_clip') {
    return raw as unknown as ServerPacket;
  }
  if (msgType === 'state') {
    const seq = Number(raw.seq);
    if (!Number.isInteger(seq) || seq <= lastSeq) return null;
    if (!(PHASES as readonly string[]).includes(String(raw.phase || ''))) return null;
    return raw as unknown as StatePacket;
  }
  return null;
}

export function describeErrorCode(code: string): string {
  switch (code) {
    case 'invalid_arrangement':
      return '糖豆队列校验未通过（须 5 色各 5 颗共 25 颗）。';
    case 'voice_peer_offline':
      return '对手暂时离线，无法发起语音连麦。';
    case 'voice_busy':
      return '当前语音通话忙碌中，请稍后再试。';
    case 'invalid_takeover_code':
      return '接管口令无效或已过期，请向在线对手重新获取 6 位口令。';
    case 'grace_not_expired':
      return '对手仍处于席位保留宽限期内，暂不能判胜结束。';
    default:
      return '联机请求未通过服务器校验，请稍后重试。';
  }
}
