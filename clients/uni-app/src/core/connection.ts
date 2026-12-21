import { detectClientPlatform, normalizeWsUrl, wsToHttpOrigin } from './config';
import {
  decodeServerPacket,
  type ErrorPacket,
  type ServerPacket,
  type StatePacket,
  type VoiceClipPacket,
  type VoiceSignalPacket,
  type WelcomePacket,
} from './protocol';

export type ConnectionStatus = 'idle' | 'connecting' | 'connected' | 'reconnecting' | 'offline';

export interface ConnectOptions {
  serverUrl: string;
  mode: 'direct' | 'quick';
  roomCode?: string;
  nickname: string;
  resumeToken?: string;
  takeoverCode?: string;
}

export interface ConnectionHandlers {
  onStatus: (status: ConnectionStatus, detail?: string) => void;
  onWelcome: (packet: WelcomePacket) => void;
  onState: (packet: StatePacket) => void;
  onVoiceSignal: (packet: VoiceSignalPacket) => void;
  onVoiceClip: (packet: VoiceClipPacket) => void;
  onErrorPacket: (packet: ErrorPacket) => void;
  onResumedElsewhere: () => void;
}

const DEFAULT_ICE_SERVERS: RTCIceServer[] = [
  { urls: 'stun:stun.l.google.com:19302' },
  { urls: 'stun:stun1.l.google.com:19302' },
];

export class GameConnection {
  private socket: UniApp.SocketTask | null = null;
  private handlers: ConnectionHandlers;
  private opts: ConnectOptions | null = null;
  private currentRoom = '';
  private currentResumeToken = '';
  private lastSeq = 0;
  private intentionalClose = false;
  private reconnectTimer: ReturnType<typeof setTimeout> | null = null;
  private heartbeatTimer: ReturnType<typeof setInterval> | null = null;
  private reconnectAttempt = 0;
  private status: ConnectionStatus = 'idle';
  private iceServers: RTCIceServer[] = DEFAULT_ICE_SERVERS;
  private platform = detectClientPlatform();

  constructor(handlers: ConnectionHandlers) {
    this.handlers = handlers;
  }

  getIceServers(): RTCIceServer[] {
    return this.iceServers;
  }

  getServerUrl(): string {
    return this.opts?.serverUrl || '';
  }

  getHttpOrigin(): string {
    return wsToHttpOrigin(this.opts?.serverUrl || '');
  }

  getStatus(): ConnectionStatus {
    return this.status;
  }

  private setStatus(next: ConnectionStatus, detail?: string) {
    this.status = next;
    this.handlers.onStatus(next, detail);
  }

  async fetchBootstrap(serverUrl: string): Promise<void> {
    const origin = wsToHttpOrigin(serverUrl);
    if (!origin) return;
    try {
      await new Promise<void>(resolve => {
        uni.request({
          url: `${origin}/multiplayer/bootstrap.json`,
          method: 'GET',
          timeout: 4000,
          success: res => {
            const data = res.data as Record<string, unknown> | undefined;
            if (data && Array.isArray(data.iceServers) && data.iceServers.length > 0) {
              this.iceServers = data.iceServers as RTCIceServer[];
            }
            resolve();
          },
          fail: () => resolve(),
        });
      });
    } catch {}
  }

  connect(options: ConnectOptions): void {
    this.disconnect(false);
    const normalized = normalizeWsUrl(options.serverUrl);
    this.opts = {
      ...options,
      serverUrl: normalized,
    };
    this.currentRoom = options.mode === 'direct' ? String(options.roomCode || '').toUpperCase() : '';
    this.currentResumeToken = options.resumeToken || '';
    this.lastSeq = 0;
    this.intentionalClose = false;
    this.reconnectAttempt = 0;
    void this.fetchBootstrap(normalized);
    this.openSocket(false);
  }

  disconnect(intentional = true): void {
    this.intentionalClose = intentional;
    this.clearTimers();
    const sock = this.socket;
    this.socket = null;
    if (sock) {
      try {
        sock.close({
          code: 1000,
          reason: intentional ? 'leave' : 'reset',
        });
      } catch {}
    }
    if (intentional) {
      this.opts = null;
      this.currentRoom = '';
      this.currentResumeToken = '';
      this.lastSeq = 0;
      this.setStatus('idle');
    }
  }

  send(payload: Record<string, unknown>): boolean {
    if (!this.socket || this.status !== 'connected') return false;
    try {
      this.socket.send({
        data: JSON.stringify(payload),
      });
      return true;
    } catch {
      return false;
    }
  }

  updateResumeToken(room: string, token: string): void {
    this.currentRoom = room;
    this.currentResumeToken = token;
  }

  private buildSocketUrl(isReconnect: boolean): string {
    if (!this.opts) return '';
    const params: string[] = [];
    const useDirect = this.opts.mode === 'direct' || (isReconnect && Boolean(this.currentRoom));
    if (useDirect && this.currentRoom) {
      params.push(`room=${encodeURIComponent(this.currentRoom)}`);
      if (this.currentResumeToken) {
        params.push(`resume=${encodeURIComponent(this.currentResumeToken)}`);
      }
      if (!isReconnect && this.opts.takeoverCode) {
        params.push(`takeover=${encodeURIComponent(this.opts.takeoverCode)}`);
      }
    } else {
      params.push('mode=quick');
    }
    if (this.opts.nickname) {
      params.push(`name=${encodeURIComponent(this.opts.nickname)}`);
    }
    params.push(`client=${encodeURIComponent(this.platform)}`);
    params.push('caps=voice_clip');
    const sep = this.opts.serverUrl.includes('?') ? '&' : '?';
    return `${this.opts.serverUrl}${sep}${params.join('&')}`;
  }

  private openSocket(isReconnect: boolean): void {
    if (!this.opts) return;
    this.clearTimers();
    this.setStatus(isReconnect ? 'reconnecting' : 'connecting');

    const url = this.buildSocketUrl(isReconnect);
    const task = uni.connectSocket({
      url,
      complete: () => {},
    });
    this.socket = task;

    task.onOpen(() => {
      if (this.socket !== task) return;
      this.reconnectAttempt = 0;
      this.setStatus('connected');
      this.startHeartbeat();
    });

    task.onMessage(res => {
      if (this.socket !== task) return;
      const text = typeof res.data === 'string' ? res.data : '';
      if (!text) return;
      const packet: ServerPacket | null = decodeServerPacket(text, this.currentRoom, this.lastSeq);
      if (!packet) return;
      switch (packet.type) {
        case 'welcome':
          this.currentRoom = packet.room;
          if (packet.resume_token) {
            this.currentResumeToken = packet.resume_token;
          }
          this.lastSeq = 0;
          this.handlers.onWelcome(packet);
          break;
        case 'state':
          this.lastSeq = packet.seq;
          this.handlers.onState(packet);
          break;
        case 'voice_signal':
          this.handlers.onVoiceSignal(packet);
          break;
        case 'voice_clip':
          this.handlers.onVoiceClip(packet);
          break;
        case 'error':
          this.handlers.onErrorPacket(packet);
          break;
        case 'pong':
          break;
      }
    });

    task.onError(() => {
      if (this.socket !== task) return;
      // onClose will trigger reconnect scheduling
    });

    task.onClose(ev => {
      if (this.socket !== task) return;
      this.socket = null;
      this.clearTimers();
      if (this.intentionalClose) return;

      const code = Number(ev?.code || 0);
      if (code === 4001) {
        this.setStatus('offline', '你的席位已在其他窗口或设备恢复，当前窗口已断开连接。');
        this.handlers.onResumedElsewhere();
        return;
      }
      if (code === 1012) {
        this.setStatus('reconnecting', '服务器正在重启，正在自动重连并恢复进度…');
        this.scheduleReconnect(1200);
        return;
      }
      if (code === 1013) {
        this.setStatus('offline', '房间观战席位已满或服务器人数达到上限。');
        return;
      }
      this.setStatus('reconnecting', '连接中断，正在自动重连…');
      this.scheduleReconnect();
    });
  }

  private startHeartbeat(): void {
    this.clearHeartbeat();
    this.heartbeatTimer = setInterval(() => {
      this.send({ type: 'ping', client_msec: Date.now() });
    }, 12_000);
  }

  private scheduleReconnect(explicitDelay?: number): void {
    if (this.intentionalClose || !this.opts) return;
    if (this.reconnectTimer) clearTimeout(this.reconnectTimer);
    this.reconnectAttempt += 1;
    const delays = [1000, 2000, 3000, 4500, 5000];
    const delay = explicitDelay ?? delays[Math.min(this.reconnectAttempt - 1, delays.length - 1)];
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = null;
      if (!this.intentionalClose && this.opts) {
        this.openSocket(true);
      }
    }, delay);
  }

  private clearHeartbeat(): void {
    if (this.heartbeatTimer) {
      clearInterval(this.heartbeatTimer);
      this.heartbeatTimer = null;
    }
  }

  private clearTimers(): void {
    this.clearHeartbeat();
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }
  }
}
