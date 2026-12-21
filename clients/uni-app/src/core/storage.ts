import { normalizeWsUrl } from './config';

const KEYS = {
  NICKNAME: 'tangdou_nickname_v1',
  CUSTOM_SERVER: 'tangdou_custom_server_v1',
  SETTINGS: 'tangdou_settings_v1',
  TOKENS: 'tangdou_resume_tokens_v1',
  RECENT_MATCH: 'tangdou_recent_match_v1',
  PRIVACY_ACCEPTED: 'tangdou_privacy_accepted_v1',
  WX_SESSION_TOKEN: 'tangdou_wx_session_token_v1',
} as const;

export interface UserSettings {
  muted: boolean;
  bgmMuted: boolean;
  reducedMotion: boolean;
  replaySpeed: number;
}

export interface ResumeRecord {
  room: string;
  server: string;
  token: string;
  role: string;
  nickname: string;
  phase: string;
  savedAt: number;
  expiresAt: number;
}

const DEFAULT_SETTINGS: UserSettings = {
  muted: false,
  bgmMuted: false,
  reducedMotion: false,
  replaySpeed: 1,
};

function readRaw<T>(key: string, fallback: T): T {
  try {
    const val = uni.getStorageSync(key);
    if (val === '' || val === null || val === undefined) return fallback;
    if (typeof val === 'string') {
      try {
        return JSON.parse(val) as T;
      } catch {
        return val as unknown as T;
      }
    }
    return val as T;
  } catch {
    return fallback;
  }
}

function writeRaw(key: string, value: unknown): void {
  try {
    uni.setStorageSync(key, typeof value === 'string' ? value : JSON.stringify(value));
  } catch {}
}

export function loadNickname(): string {
  const val = readRaw<string>(KEYS.NICKNAME, '');
  return typeof val === 'string' ? val.trim().slice(0, 16) : '';
}

export function saveNickname(name: string): void {
  writeRaw(KEYS.NICKNAME, String(name || '').trim().slice(0, 16));
}

export function loadCustomServer(): string {
  const val = readRaw<string>(KEYS.CUSTOM_SERVER, '');
  return typeof val === 'string' ? normalizeWsUrl(val) : '';
}

export function saveCustomServer(url: string): void {
  const normalized = url.trim() ? normalizeWsUrl(url) : '';
  writeRaw(KEYS.CUSTOM_SERVER, normalized);
}

export function loadSettings(): UserSettings {
  const raw = readRaw<Partial<UserSettings>>(KEYS.SETTINGS, {});
  return {
    muted: Boolean(raw.muted),
    bgmMuted: Boolean(raw.bgmMuted),
    reducedMotion: Boolean(raw.reducedMotion),
    replaySpeed: [0.75, 1, 1.5, 2].includes(Number(raw.replaySpeed)) ? Number(raw.replaySpeed) : 1,
  };
}

export function saveSettings(settings: UserSettings): void {
  writeRaw(KEYS.SETTINGS, settings);
}

export function loadPrivacyAccepted(): boolean {
  return Boolean(readRaw<boolean>(KEYS.PRIVACY_ACCEPTED, false));
}

export function savePrivacyAccepted(accepted: boolean): void {
  writeRaw(KEYS.PRIVACY_ACCEPTED, Boolean(accepted));
}

export function loadWxSessionToken(): string {
  const val = readRaw<string>(KEYS.WX_SESSION_TOKEN, '');
  return typeof val === 'string' ? val : '';
}

export function saveWxSessionToken(token: string): void {
  writeRaw(KEYS.WX_SESSION_TOKEN, token);
}

function tokenMapKey(server: string, room: string): string {
  return `${normalizeWsUrl(server)}::${room.toUpperCase()}`;
}

export function loadResumeToken(server: string, room: string): string {
  const map = readRaw<Record<string, ResumeRecord>>(KEYS.TOKENS, {});
  const now = Date.now();
  const key = tokenMapKey(server, room);
  const rec = map[key];
  if (!rec) return '';
  if (rec.expiresAt && now > rec.expiresAt) {
    delete map[key];
    writeRaw(KEYS.TOKENS, map);
    return '';
  }
  return rec.token || '';
}

export function saveResumeRecord(record: Omit<ResumeRecord, 'savedAt' | 'expiresAt'>, ttlMs = 30 * 60_000): void {
  const now = Date.now();
  const normalizedServer = normalizeWsUrl(record.server);
  const full: ResumeRecord = {
    ...record,
    room: record.room.toUpperCase(),
    server: normalizedServer,
    savedAt: now,
    expiresAt: now + Math.max(60_000, ttlMs),
  };
  const map = readRaw<Record<string, ResumeRecord>>(KEYS.TOKENS, {});
  // Prune expired entries
  for (const k of Object.keys(map)) {
    if (map[k]?.expiresAt && now > map[k].expiresAt) delete map[k];
  }
  map[tokenMapKey(normalizedServer, full.room)] = full;
  writeRaw(KEYS.TOKENS, map);
  if (full.phase !== 'finished') {
    writeRaw(KEYS.RECENT_MATCH, full);
  }
}

export function clearResumeRecord(server: string, room: string): void {
  const normalizedServer = normalizeWsUrl(server);
  const map = readRaw<Record<string, ResumeRecord>>(KEYS.TOKENS, {});
  delete map[tokenMapKey(normalizedServer, room)];
  writeRaw(KEYS.TOKENS, map);
  const recent = loadRecentMatch();
  if (recent && recent.room === room.toUpperCase() && recent.server === normalizedServer) {
    clearRecentMatch();
  }
}

export function loadRecentMatch(): ResumeRecord | null {
  const rec = readRaw<ResumeRecord | null>(KEYS.RECENT_MATCH, null);
  if (!rec || !rec.room || !rec.token) return null;
  if (rec.expiresAt && Date.now() > rec.expiresAt) {
    clearRecentMatch();
    return null;
  }
  return rec;
}

export function clearRecentMatch(): void {
  try {
    uni.removeStorageSync(KEYS.RECENT_MATCH);
  } catch {}
}
