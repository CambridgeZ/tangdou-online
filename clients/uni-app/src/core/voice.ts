import { detectClientPlatform, getWechatAppId, getWxCloudConfig } from './config';
import type { SeatSide, VoiceClipPacket, VoiceSignalPacket, VoiceState } from './protocol';
import { loadWxSessionToken, saveWxSessionToken } from './storage';

export type ActiveVoiceTransport = 'none' | 'webrtc' | 'wx_voip' | 'voice_clip';
export type RtcConnState = 'idle' | 'connecting' | 'connected' | 'reconnecting' | 'failed';

export interface VoiceRuntimeSnapshot {
  transport: ActiveVoiceTransport;
  rtcState: RtcConnState;
  localMuted: boolean;
  localSpeaking: boolean;
  remoteSpeaking: boolean;
  recordingClip: boolean;
  statusMessage: string;
}

export interface VoiceControllerDeps {
  sendWs: (payload: Record<string, unknown>) => boolean;
  getHttpOrigin: () => string;
  getIceServers: () => RTCIceServer[];
  getRoomCode: () => string;
  getMyRole: () => SeatSide | 'spectator';
  getResumeToken: () => string;
  onRuntimeChange: (snapshot: VoiceRuntimeSnapshot) => void;
  onToast: (message: string) => void;
}

/**
 * 统一三层跨端语音连麦引擎：
 * 1. H5 / Web <-> H5 / Godot Web：标准 WebRTC (RTCPeerConnection)，100% 兼容现有 Godot 网页版信令协议。
 * 2. 微信小程序 <-> 微信小程序：微信官方实时语音 wx.joinVoIPChat（支持自建服务端 /api/wx/voip-sign HMAC-SHA256 签名，亦支持云开发 cloud.getVoIPSign）。
 * 3. 跨平台（微信小程序 <-> 网页浏览器）或未开通 wx.joinVoIPChat 时的无缝降级：实时按住说话对讲（voice_clip，通过服务端安全短时中继自动播放）。
 */
export class VoiceController {
  private deps: VoiceControllerDeps;
  private platform = detectClientPlatform();
  private activeCallId = '';
  private transport: ActiveVoiceTransport = 'none';
  private rtcState: RtcConnState = 'idle';
  private localMuted = false;
  private localSpeaking = false;
  private remoteSpeaking = false;
  private recordingClip = false;
  private statusMessage = '';

  // H5 WebRTC state
  // #ifdef H5
  private pc: RTCPeerConnection | null = null;
  private localStream: MediaStream | null = null;
  private remoteStream: MediaStream | null = null;
  private audioEl: HTMLAudioElement | null = null;
  private pendingIce: RTCIceCandidateInit[] = [];
  private meterCtx: AudioContext | null = null;
  private meterTimer: ReturnType<typeof setInterval> | null = null;
  private baseDocTitle = '';
  private tabAlertActive = false;
  private h5Recorder: MediaRecorder | null = null;
  private h5RecordChunks: Blob[] = [];
  private h5RecordStartAt = 0;
  // #endif

  // WeChat VoIP & Recorder state
  private wxVoipJoined = false;
  private wxVoipBound = false;
  private wxRecorder: UniApp.RecorderManager | null = null;
  private wxRecordStartAt = 0;
  private clipQueue: VoiceClipPacket[] = [];
  private playingClip = false;

  constructor(deps: VoiceControllerDeps) {
    this.deps = deps;
  }

  getSnapshot(): VoiceRuntimeSnapshot {
    return {
      transport: this.transport,
      rtcState: this.rtcState,
      localMuted: this.localMuted,
      localSpeaking: this.localSpeaking,
      remoteSpeaking: this.remoteSpeaking,
      recordingClip: this.recordingClip,
      statusMessage: this.statusMessage,
    };
  }

  private emit() {
    this.deps.onRuntimeChange(this.getSnapshot());
  }

  setTabCallAlert(active: boolean, callerName: string): void {
    // #ifdef H5
    try {
      if (typeof document === 'undefined') return;
      if (!this.baseDocTitle) this.baseDocTitle = document.title || '移糖豆大作战';
      if (active) {
        this.tabAlertActive = true;
        document.title = `【语音来电】${callerName || '对手'} 邀请连麦 · ${this.baseDocTitle}`;
      } else if (this.tabAlertActive) {
        this.tabAlertActive = false;
        document.title = this.baseDocTitle;
      }
    } catch {}
    // #endif
  }

  /**
   * 同步服务端推送的 voice 状态，自动启动/切换/销毁本地语音传输。
   */
  syncServerVoice(voice: VoiceState | undefined, myRole: SeatSide | 'spectator', peerName: string): void {
    if (!voice || myRole === 'spectator') {
      this.stop();
      return;
    }

    // Ringing tab alert
    if (voice.status === 'ringing' && voice.callee === myRole) {
      this.setTabCallAlert(true, peerName);
    } else {
      this.setTabCallAlert(false, '');
    }

    if (voice.status !== 'active' || !voice.call_id) {
      if (this.activeCallId) this.stop();
      return;
    }

    if (voice.reconnecting) {
      if (this.rtcState !== 'reconnecting') {
        this.rtcState = 'reconnecting';
        this.statusMessage = '对手网络闪断，正在等待语音自动恢复…';
        this.emit();
      }
      return;
    }

    // Same active call already running
    if (this.activeCallId === voice.call_id && this.transport !== 'none') {
      return;
    }

    // Start or re-establish call for new call_id
    const peerSide: SeatSide = myRole === 'p1' ? 'p2' : 'p1';
    const peerPlatform = voice.platforms?.[peerSide] || 'web';
    const isInitiator = voice.caller === myRole;
    void this.startCall(voice.call_id, isInitiator, peerPlatform, voice.recommended_transport);
  }

  private chooseTransport(
    peerPlatform: string,
    recommended?: 'webrtc' | 'wx_voip' | 'voice_clip',
  ): ActiveVoiceTransport {
    if (this.platform === 'uni-h5') {
      const peerIsWeb = peerPlatform === 'uni-h5' || peerPlatform === 'godot-web' || peerPlatform === 'web';
      if (peerIsWeb && this.isBrowserWebRtcSupported()) {
        return 'webrtc';
      }
      return 'voice_clip';
    }
    if (this.platform === 'mp-weixin') {
      if (peerPlatform === 'mp-weixin' && recommended !== 'voice_clip') {
        return 'wx_voip';
      }
      return 'voice_clip';
    }
    return 'voice_clip';
  }

  private isBrowserWebRtcSupported(): boolean {
    // #ifdef H5
    return Boolean(
      typeof window !== 'undefined' &&
        window.RTCPeerConnection &&
        window.isSecureContext &&
        navigator.mediaDevices &&
        typeof navigator.mediaDevices.getUserMedia === 'function',
    );
    // #endif
    // eslint-disable-next-line no-unreachable
    return false;
  }

  private async startCall(
    callId: string,
    isInitiator: boolean,
    peerPlatform: string,
    recommended?: 'webrtc' | 'wx_voip' | 'voice_clip',
  ): Promise<void> {
    this.stop();
    this.activeCallId = callId;
    this.localMuted = false;

    const chosen = this.chooseTransport(peerPlatform, recommended);
    if (chosen === 'webrtc') {
      await this.startWebRtc(callId, isInitiator);
    } else if (chosen === 'wx_voip') {
      await this.startWechatVoip(callId);
    } else {
      this.enterVoiceClipMode(
        peerPlatform !== this.platform
          ? '已开启跨端实时对讲（按住底部语音键即可实时对话）'
          : '已切换为按住说话语音模式',
      );
    }
  }

  private enterVoiceClipMode(reason: string): void {
    this.transport = 'voice_clip';
    this.rtcState = 'connected';
    this.statusMessage = reason;
    this.emit();
    this.deps.onToast(reason);
  }

  // ==================== Layer 1: H5 WebRTC (100% compatible with Godot Web) ====================
  private async startWebRtc(callId: string, isInitiator: boolean): Promise<void> {
    // #ifdef H5
    this.transport = 'webrtc';
    this.rtcState = 'connecting';
    this.statusMessage = '正在建立 WebRTC 实时语音通道…';
    this.emit();

    try {
      const stream = await navigator.mediaDevices.getUserMedia({
        audio: {
          echoCancellation: true,
          noiseSuppression: true,
          autoGainControl: true,
        },
        video: false,
      });
      if (this.activeCallId !== callId) {
        stream.getTracks().forEach(t => t.stop());
        return;
      }
      this.localStream = stream;
      this.applyWebRtcMute();

      const conn = new RTCPeerConnection({ iceServers: this.deps.getIceServers() });
      this.pc = conn;
      for (const track of stream.getAudioTracks()) {
        conn.addTrack(track, stream);
      }

      conn.onicecandidate = ev => {
        if (this.pc !== conn || this.activeCallId !== callId) return;
        if (ev.candidate) {
          this.deps.sendWs({
            type: 'voice_signal',
            call_id: callId,
            signal_type: 'ice',
            candidate: ev.candidate.toJSON
              ? ev.candidate.toJSON()
              : {
                  candidate: ev.candidate.candidate,
                  sdpMid: ev.candidate.sdpMid,
                  sdpMLineIndex: ev.candidate.sdpMLineIndex,
                },
          });
        }
      };

      conn.ontrack = ev => {
        if (this.pc !== conn || this.activeCallId !== callId) return;
        const rStream = (ev.streams && ev.streams[0]) || new MediaStream([ev.track]);
        this.remoteStream = rStream;
        if (!this.audioEl) {
          const el = document.createElement('audio');
          el.autoplay = true;
          el.setAttribute('playsinline', 'true');
          el.style.display = 'none';
          document.body.appendChild(el);
          this.audioEl = el;
        }
        this.audioEl.srcObject = rStream;
        this.audioEl.play().catch(() => {});
        this.startWebRtcMeters();
      };

      const syncConnState = () => {
        if (this.pc !== conn || this.activeCallId !== callId) return;
        const cs: string = conn.connectionState || conn.iceConnectionState || 'connecting';
        if (cs === 'connected' || cs === 'completed') {
          this.rtcState = 'connected';
          this.statusMessage = 'WebRTC 实时语音连麦中';
          this.audioEl?.play().catch(() => {});
        } else if (cs === 'disconnected') {
          this.rtcState = 'reconnecting';
          this.statusMessage = '语音连接波动，正在重连…';
        } else if (cs === 'failed') {
          this.rtcState = 'failed';
          this.statusMessage = 'WebRTC 连接失败，已自动切换为按住说话对讲';
          this.closeWebRtcOnly();
          this.enterVoiceClipMode('实时通道受限，已自动切换为按住说话对讲');
          return;
        }
        this.emit();
      };
      conn.onconnectionstatechange = syncConnState;
      conn.oniceconnectionstatechange = syncConnState;

      if (isInitiator) {
        const offer = await conn.createOffer({ offerToReceiveAudio: true });
        if (this.pc !== conn || this.activeCallId !== callId) return;
        await conn.setLocalDescription(offer);
        this.deps.sendWs({
          type: 'voice_signal',
          call_id: callId,
          signal_type: 'offer',
          sdp: offer.sdp || '',
        });
      }
      this.startWebRtcMeters();
    } catch (err) {
      if (this.activeCallId !== callId) return;
      const msg = this.classifyH5MicError(err);
      this.deps.onToast(msg);
      this.enterVoiceClipMode('麦克风直连受限，可尝试按住说话或检查 HTTPS/麦克风权限');
    }
    // #endif
  }

  private classifyH5MicError(err: unknown): string {
    const e = err as { name?: string; message?: string };
    const name = String(e?.name || '');
    // #ifdef H5
    if (typeof window !== 'undefined' && !window.isSecureContext) {
      return '浏览器限制：实时麦克风需使用 HTTPS 或 localhost / 127.0.0.1 访问。';
    }
    // #endif
    if (name === 'NotAllowedError' || name === 'PermissionDeniedError') {
      return '未获得麦克风权限，请在浏览器地址栏允许访问麦克风。';
    }
    if (name === 'NotFoundError') {
      return '未检测到可用麦克风设备。';
    }
    return `无法启动麦克风：${e?.message || '请检查音频设备权限'}`;
  }

  async handleSignal(packet: VoiceSignalPacket): Promise<void> {
    // #ifdef H5
    if (this.transport !== 'webrtc' || !packet.call_id || packet.call_id !== this.activeCallId) {
      return;
    }
    let waits = 0;
    while (!this.pc && this.activeCallId === packet.call_id && waits < 60) {
      await new Promise(r => setTimeout(r, 50));
      waits += 1;
    }
    const conn = this.pc;
    if (!conn || this.activeCallId !== packet.call_id) return;

    try {
      if (packet.signal_type === 'offer' && packet.sdp) {
        await conn.setRemoteDescription({ type: 'offer', sdp: packet.sdp });
        await this.flushPendingIce(conn);
        const answer = await conn.createAnswer();
        if (this.pc !== conn || this.activeCallId !== packet.call_id) return;
        await conn.setLocalDescription(answer);
        this.deps.sendWs({
          type: 'voice_signal',
          call_id: packet.call_id,
          signal_type: 'answer',
          sdp: answer.sdp || '',
        });
      } else if (packet.signal_type === 'answer' && packet.sdp) {
        await conn.setRemoteDescription({ type: 'answer', sdp: packet.sdp });
        await this.flushPendingIce(conn);
      } else if (packet.signal_type === 'ice' && packet.candidate) {
        if (conn.remoteDescription) {
          await conn.addIceCandidate(packet.candidate);
        } else {
          this.pendingIce.push(packet.candidate);
          if (this.pendingIce.length > 64) this.pendingIce.shift();
        }
      }
    } catch {}
    // #endif
  }

  // #ifdef H5
  private async flushPendingIce(conn: RTCPeerConnection): Promise<void> {
    if (!conn.remoteDescription) return;
    const list = this.pendingIce.splice(0, this.pendingIce.length);
    for (const c of list) {
      try {
        await conn.addIceCandidate(c);
      } catch {}
    }
  }

  private applyWebRtcMute(): void {
    if (!this.localStream) return;
    for (const track of this.localStream.getAudioTracks()) {
      track.enabled = !this.localMuted;
    }
  }

  private startWebRtcMeters(): void {
    this.stopWebRtcMeters();
    try {
      const Ctor =
        window.AudioContext ||
        (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
      if (!Ctor) return;
      const ctx = new Ctor();
      this.meterCtx = ctx;
      let localAnalyser: AnalyserNode | null = null;
      let remoteAnalyser: AnalyserNode | null = null;
      if (this.localStream && this.localStream.getAudioTracks().length > 0) {
        localAnalyser = ctx.createAnalyser();
        localAnalyser.fftSize = 256;
        ctx.createMediaStreamSource(this.localStream).connect(localAnalyser);
      }
      if (this.remoteStream && this.remoteStream.getAudioTracks().length > 0) {
        remoteAnalyser = ctx.createAnalyser();
        remoteAnalyser.fftSize = 256;
        ctx.createMediaStreamSource(this.remoteStream).connect(remoteAnalyser);
      }
      const lBuf = localAnalyser ? new Uint8Array(localAnalyser.frequencyBinCount) : null;
      const rBuf = remoteAnalyser ? new Uint8Array(remoteAnalyser.frequencyBinCount) : null;
      const level = (an: AnalyserNode | null, buf: Uint8Array | null) => {
        if (!an || !buf) return 0;
        an.getByteTimeDomainData(buf);
        let sum = 0;
        for (let i = 0; i < buf.length; i += 1) {
          const v = (buf[i] - 128) / 128;
          sum += v * v;
        }
        return Math.sqrt(sum / buf.length);
      };
      this.meterTimer = setInterval(() => {
        const nl = !this.localMuted && level(localAnalyser, lBuf) > 0.035;
        const nr = level(remoteAnalyser, rBuf) > 0.03;
        if (nl !== this.localSpeaking || nr !== this.remoteSpeaking) {
          this.localSpeaking = nl;
          this.remoteSpeaking = nr;
          this.emit();
        }
      }, 200);
    } catch {
      this.stopWebRtcMeters();
    }
  }

  private stopWebRtcMeters(): void {
    if (this.meterTimer) {
      clearInterval(this.meterTimer);
      this.meterTimer = null;
    }
    if (this.meterCtx) {
      this.meterCtx.close().catch(() => {});
      this.meterCtx = null;
    }
  }

  private closeWebRtcOnly(): void {
    this.pendingIce = [];
    this.stopWebRtcMeters();
    if (this.pc) {
      try {
        this.pc.onicecandidate = null;
        this.pc.ontrack = null;
        this.pc.onconnectionstatechange = null;
        this.pc.oniceconnectionstatechange = null;
        this.pc.close();
      } catch {}
      this.pc = null;
    }
    if (this.localStream) {
      this.localStream.getTracks().forEach(t => {
        try {
          t.stop();
        } catch {}
      });
      this.localStream = null;
    }
    this.remoteStream = null;
    if (this.audioEl) {
      try {
        this.audioEl.pause();
        this.audioEl.srcObject = null;
        this.audioEl.remove();
      } catch {}
      this.audioEl = null;
    }
  }
  // #endif

  // ==================== Layer 2: WeChat Mini Program Native wx.joinVoIPChat ====================
  private async ensureWechatRecordPermission(): Promise<boolean> {
    // #ifdef MP-WEIXIN
    return new Promise(resolve => {
      uni.authorize({
        scope: 'scope.record',
        success: () => resolve(true),
        fail: () => {
          uni.showModal({
            title: '需要麦克风权限',
            content: '双人语音连麦需要使用您的麦克风，请在设置中开启「录音功能」权限。',
            confirmText: '去设置',
            success: res => {
              if (!res.confirm) {
                resolve(false);
                return;
              }
              uni.openSetting({
                success: setRes => resolve(Boolean(setRes.authSetting?.['scope.record'])),
                fail: () => resolve(false),
              });
            },
            fail: () => resolve(false),
          });
        },
      });
    });
    // #endif
    // eslint-disable-next-line no-unreachable
    return false;
  }

  private async fetchWechatVoipSign(
    groupId: string,
  ): Promise<{ signature: string; nonceStr: string; timeStamp: number; groupId: string } | null> {
    // #ifdef MP-WEIXIN
    // Path A: Optional WeChat CloudBase cloud.getVoIPSign
    const cloudCfg = getWxCloudConfig();
    if (cloudCfg.env && typeof wx !== 'undefined' && wx.cloud) {
      try {
        const res = await new Promise<{ result?: Record<string, unknown> }>((resolve, reject) => {
          wx.cloud.callFunction({
            name: cloudCfg.fnName,
            data: { groupId },
            success: r => resolve(r as { result?: Record<string, unknown> }),
            fail: reject,
          });
        });
        const r = res?.result;
        if (r && typeof r.signature === 'string' && typeof r.nonceStr === 'string' && r.timeStamp) {
          return {
            signature: r.signature,
            nonceStr: r.nonceStr,
            timeStamp: Number(r.timeStamp),
            groupId,
          };
        }
      } catch {}
    }

    // Path B: Authoritative Node.js server POST /api/wx/voip-sign
    const origin = this.deps.getHttpOrigin();
    if (!origin) return null;

    const requestSign = (payload: Record<string, unknown>) =>
      new Promise<{ statusCode: number; data: Record<string, unknown> }>((resolve, reject) => {
        uni.request({
          url: `${origin}/api/wx/voip-sign`,
          method: 'POST',
          header: { 'content-type': 'application/json' },
          data: payload,
          timeout: 8000,
          success: res =>
            resolve({
              statusCode: Number(res.statusCode || 0),
              data: (res.data || {}) as Record<string, unknown>,
            }),
          fail: reject,
        });
      });

    const cachedSession = loadWxSessionToken();
    const appId = getWechatAppId();
    if (cachedSession) {
      try {
        const res = await requestSign({ groupId, sessionToken: cachedSession, appId });
        if (res.statusCode === 200 && typeof res.data.signature === 'string') {
          return {
            signature: res.data.signature,
            nonceStr: String(res.data.nonceStr || ''),
            timeStamp: Number(res.data.timeStamp || 0),
            groupId: String(res.data.groupId || groupId),
          };
        }
        if (res.data.code === 'wechat_not_configured') return null;
      } catch {}
    }

    const code = await new Promise<string>(resolve => {
      uni.login({
        provider: 'weixin',
        success: r => resolve(String(r.code || '')),
        fail: () => resolve(''),
      });
    });
    if (!code) return null;

    try {
      const res = await requestSign({ code, groupId, appId });
      if (res.statusCode === 200 && typeof res.data.signature === 'string') {
        if (typeof res.data.sessionToken === 'string' && res.data.sessionToken) {
          saveWxSessionToken(res.data.sessionToken);
        }
        return {
          signature: res.data.signature,
          nonceStr: String(res.data.nonceStr || ''),
          timeStamp: Number(res.data.timeStamp || 0),
          groupId: String(res.data.groupId || groupId),
        };
      }
    } catch {}
    // #endif
    return null;
  }

  private async startWechatVoip(callId: string): Promise<void> {
    // #ifdef MP-WEIXIN
    this.transport = 'wx_voip';
    this.rtcState = 'connecting';
    this.statusMessage = '正在接入微信官方实时语音…';
    this.emit();

    const granted = await this.ensureWechatRecordPermission();
    if (!granted || this.activeCallId !== callId) {
      this.enterVoiceClipMode('未授予麦克风权限，已切换为对讲语音模式');
      return;
    }

    if (typeof wx === 'undefined' || typeof wx.joinVoIPChat !== 'function') {
      this.enterVoiceClipMode('当前微信基础库版本过低，已切换为按住说话对讲');
      return;
    }

    const groupId = `tangdou_${this.deps.getRoomCode()}_${callId}`.slice(0, 64);
    const sign = await this.fetchWechatVoipSign(groupId);
    if (this.activeCallId !== callId) return;

    if (!sign) {
      this.enterVoiceClipMode(
        '服务端尚未配置微信 AppSecret 实时语音签名，已自动切换为按住说话对讲',
      );
      return;
    }

    this.bindWechatVoipListeners();
    try {
      await new Promise<void>((resolve, reject) => {
        wx.joinVoIPChat({
          roomType: 'voice',
          groupId: sign.groupId,
          signature: sign.signature,
          nonceStr: sign.nonceStr,
          timeStamp: sign.timeStamp,
          muteConfig: {
            muteMicrophone: this.localMuted,
            muteEarphone: false,
          },
          success: () => {
            this.wxVoipJoined = true;
            this.rtcState = 'connected';
            this.statusMessage = '微信官方实时语音连麦中';
            this.emit();
            resolve();
          },
          fail: err => reject(err),
        });
      });
    } catch {
      if (this.activeCallId !== callId) return;
      this.enterVoiceClipMode('微信实时语音接口未开通或初始化失败，已自动切换为按住说话对讲');
    }
    // #endif
  }

  private bindWechatVoipListeners(): void {
    // #ifdef MP-WEIXIN
    if (this.wxVoipBound || typeof wx === 'undefined') return;
    this.wxVoipBound = true;
    try {
      wx.onVoIPChatSpeakersChanged?.(res => {
        const list = Array.isArray(res?.openIdList) ? res.openIdList : [];
        this.remoteSpeaking = list.length > 0;
        this.emit();
      });
      wx.onVoIPChatInterrupted?.(() => {
        if (this.transport === 'wx_voip' && this.activeCallId) {
          this.wxVoipJoined = false;
          this.rtcState = 'reconnecting';
          this.statusMessage = '通话被系统中断，返回小程序后可重新连麦';
          this.emit();
        }
      });
    } catch {}
    // #endif
  }

  private exitWechatVoip(): void {
    // #ifdef MP-WEIXIN
    if (this.wxVoipJoined && typeof wx !== 'undefined' && typeof wx.exitVoIPChat === 'function') {
      this.wxVoipJoined = false;
      try {
        wx.exitVoIPChat({ complete: () => {} });
      } catch {}
    }
    // #endif
  }

  // ==================== Layer 3: Cross-Platform Push-to-Talk Voice Clip Relay ====================
  async startHoldToTalk(): Promise<void> {
    if (!this.activeCallId || this.recordingClip) return;

    // #ifdef H5
    if (
      typeof window !== 'undefined' &&
      typeof MediaRecorder !== 'undefined' &&
      navigator.mediaDevices?.getUserMedia
    ) {
      try {
        const stream =
          this.localStream ||
          (await navigator.mediaDevices.getUserMedia({
            audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true },
            video: false,
          }));
        this.h5RecordChunks = [];
        const mime = MediaRecorder.isTypeSupported('audio/webm;codecs=opus')
          ? 'audio/webm;codecs=opus'
          : MediaRecorder.isTypeSupported('audio/mp4')
            ? 'audio/mp4'
            : '';
        const recorder = mime ? new MediaRecorder(stream, { mimeType: mime }) : new MediaRecorder(stream);
        this.h5Recorder = recorder;
        this.h5RecordStartAt = Date.now();
        recorder.ondataavailable = ev => {
          if (ev.data && ev.data.size > 0) this.h5RecordChunks.push(ev.data);
        };
        recorder.onstop = async () => {
          const durationMs = Math.max(300, Date.now() - this.h5RecordStartAt);
          if (!this.localStream) {
            stream.getTracks().forEach(t => t.stop());
          }
          const blob = new Blob(this.h5RecordChunks, { type: recorder.mimeType || 'audio/webm' });
          this.h5RecordChunks = [];
          if (blob.size < 256 || durationMs < 250) return;
          const b64 = await this.blobToBase64(blob);
          await this.uploadVoiceClip(b64, recorder.mimeType || 'audio/webm', durationMs);
        };
        recorder.start();
        this.recordingClip = true;
        this.localSpeaking = true;
        this.emit();
      } catch (err) {
        this.deps.onToast(this.classifyH5MicError(err));
      }
      return;
    }
    // #endif

    // Mini Program / App RecorderManager
    // #ifdef MP-WEIXIN
    const ok = await this.ensureWechatRecordPermission();
    if (!ok) return;
    // #endif
    if (typeof uni.getRecorderManager !== 'function') {
      this.deps.onToast('当前客户端暂不支持录音对讲');
      return;
    }
    if (!this.wxRecorder) {
      const mgr = uni.getRecorderManager();
      mgr.onStop(res => {
        this.recordingClip = false;
        this.localSpeaking = false;
        this.emit();
        const durationMs = Number(res.duration || Date.now() - this.wxRecordStartAt);
        if (!res.tempFilePath || durationMs < 250) return;
        this.readMiniProgramFileAndUpload(res.tempFilePath, 'audio/mpeg', durationMs);
      });
      mgr.onError(() => {
        this.recordingClip = false;
        this.localSpeaking = false;
        this.emit();
        this.deps.onToast('录音失败，请检查麦克风权限');
      });
      this.wxRecorder = mgr;
    }
    this.wxRecordStartAt = Date.now();
    this.recordingClip = true;
    this.localSpeaking = true;
    this.emit();
    try {
      this.wxRecorder.start({
        duration: 15_000,
        sampleRate: 16000,
        numberOfChannels: 1,
        encodeBitRate: 32000,
        format: 'mp3',
      });
    } catch {
      this.recordingClip = false;
      this.localSpeaking = false;
      this.emit();
    }
  }

  stopHoldToTalk(): void {
    if (!this.recordingClip) return;
    // #ifdef H5
    if (this.h5Recorder && this.h5Recorder.state !== 'inactive') {
      try {
        this.h5Recorder.stop();
      } catch {}
    }
    this.recordingClip = false;
    this.localSpeaking = false;
    this.emit();
    return;
    // #endif

    try {
      this.wxRecorder?.stop();
    } catch {}
    this.recordingClip = false;
    this.localSpeaking = false;
    this.emit();
  }

  // #ifdef H5
  private blobToBase64(blob: Blob): Promise<string> {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onloadend = () => {
        const result = String(reader.result || '');
        const comma = result.indexOf(',');
        resolve(comma >= 0 ? result.slice(comma + 1) : result);
      };
      reader.onerror = reject;
      reader.readAsDataURL(blob);
    });
  }
  // #endif

  private readMiniProgramFileAndUpload(tempFilePath: string, mime: string, durationMs: number): void {
    // #ifdef MP-WEIXIN
    try {
      const fs = wx.getFileSystemManager();
      fs.readFile({
        filePath: tempFilePath,
        encoding: 'base64',
        success: r => {
          if (typeof r.data === 'string' && r.data) {
            void this.uploadVoiceClip(r.data, mime, durationMs);
          }
        },
        fail: () => this.deps.onToast('读取语音文件失败'),
      });
      return;
    } catch {}
    // #endif
    this.deps.onToast('当前端暂不支持语音文件编码');
  }

  private async uploadVoiceClip(audioBase64: string, mime: string, durationMs: number): Promise<void> {
    const origin = this.deps.getHttpOrigin();
    const room = this.deps.getRoomCode();
    const token = this.deps.getResumeToken();
    if (!origin || !room || !token || !this.activeCallId) return;
    await new Promise<void>(resolve => {
      uni.request({
        url: `${origin}/api/voice-clip`,
        method: 'POST',
        header: { 'content-type': 'application/json' },
        data: {
          room,
          call_id: this.activeCallId,
          resume_token: token,
          mime,
          duration_ms: Math.round(durationMs),
          audio_base64: audioBase64,
        },
        timeout: 10_000,
        success: res => {
          if (res.statusCode !== 200) {
            this.deps.onToast('语音发送失败，请稍后重试');
          }
          resolve();
        },
        fail: () => {
          this.deps.onToast('网络异常，语音发送失败');
          resolve();
        },
      });
    });
  }

  handleIncomingClip(packet: VoiceClipPacket): void {
    if (!this.activeCallId || packet.call_id !== this.activeCallId) return;
    this.clipQueue.push(packet);
    if (!this.playingClip) {
      this.playNextClip();
    }
  }

  private playNextClip(): void {
    const next = this.clipQueue.shift();
    if (!next) {
      this.playingClip = false;
      this.remoteSpeaking = false;
      this.emit();
      return;
    }
    const origin = this.deps.getHttpOrigin();
    const token = this.deps.getResumeToken();
    if (!origin || !token) {
      this.playNextClip();
      return;
    }
    const url = `${origin}/api/voice-clip/${encodeURIComponent(next.clip_id)}?room=${encodeURIComponent(next.room)}&token=${encodeURIComponent(token)}`;
    this.playingClip = true;
    this.remoteSpeaking = true;
    this.emit();

    // #ifdef H5
    try {
      const el = new Audio(url);
      el.onended = () => this.playNextClip();
      el.onerror = () => this.playNextClip();
      el.play().catch(() => this.playNextClip());
      return;
    } catch {
      this.playNextClip();
      return;
    }
    // #endif

    try {
      const ctx = uni.createInnerAudioContext();
      ctx.src = url;
      const done = () => {
        try {
          ctx.destroy();
        } catch {}
        this.playNextClip();
      };
      ctx.onEnded(done);
      ctx.onError(done);
      ctx.play();
    } catch {
      this.playNextClip();
    }
  }

  // ==================== Common Controls ====================
  setMuted(muted: boolean): void {
    this.localMuted = Boolean(muted);
    // #ifdef H5
    this.applyWebRtcMute();
    // #endif
    // #ifdef MP-WEIXIN
    if (this.wxVoipJoined && typeof wx !== 'undefined' && typeof wx.updateVoIPChatMuteConfig === 'function') {
      try {
        wx.updateVoIPChatMuteConfig({
          muteConfig: {
            muteMicrophone: this.localMuted,
            muteEarphone: false,
          },
        });
      } catch {}
    }
    // #endif
    this.deps.sendWs({ type: 'voice_mute', muted: this.localMuted });
    this.emit();
  }

  stop(): void {
    this.activeCallId = '';
    this.transport = 'none';
    this.rtcState = 'idle';
    this.localMuted = false;
    this.localSpeaking = false;
    this.remoteSpeaking = false;
    this.recordingClip = false;
    this.statusMessage = '';
    this.clipQueue = [];
    this.playingClip = false;
    this.setTabCallAlert(false, '');
    // #ifdef H5
    if (this.h5Recorder && this.h5Recorder.state !== 'inactive') {
      try {
        this.h5Recorder.stop();
      } catch {}
    }
    this.h5Recorder = null;
    this.closeWebRtcOnly();
    // #endif
    this.exitWechatVoip();
    this.emit();
  }
}
