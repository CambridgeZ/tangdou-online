extends RefCounted

# 浏览器端 WebRTC 实时语音连麦后端（通过 JavaScriptBridge 注入到 globalThis.__tangdouVoice）
# 支持麦克风权限申请（含回声消除/降噪/自动增益）、SDP/ICE 信令、远程音轨播放、闭麦切换与说话活动检测。
const SOURCE := """
(() => {
  if (globalThis.__tangdouVoice) return;

  const DEFAULT_ICE_SERVERS = [
    { urls: 'stun:stun.l.google.com:19302' },
    { urls: 'stun:stun1.l.google.com:19302' },
  ];

  const queue = [];
  let localStream = null;
  let micPromise = null;
  let remoteStream = null;
  let pc = null;
  let audioEl = null;
  let activeCallId = '';
  let localMuted = false;
  let remoteVolume = 1.0;
  let rtcState = 'idle';
  let pendingIce = [];
  let audioCtx = null;
  let localAnalyser = null;
  let remoteAnalyser = null;
  let localBuf = null;
  let remoteBuf = null;
  let localSpeaking = false;
  let remoteSpeaking = false;
  let meterTimer = null;
  let unlockBound = false;
  let baseDocTitle = '';
  let tabAlertActive = false;

  function push(event) {
    queue.push(event);
    if (queue.length > 256) queue.shift();
  }

  function parseIceServers(raw) {
    try {
      const parsed = typeof raw === 'string' ? JSON.parse(raw) : raw;
      if (Array.isArray(parsed) && parsed.length > 0) return parsed;
    } catch (_) {}
    return DEFAULT_ICE_SERVERS;
  }

  function classifyMicError(err) {
    const name = String(err && err.name || '');
    const msg = String(err && err.message || '');
    if (!globalThis.isSecureContext) {
      return {
        code: 'insecure_context',
        message: '浏览器安全策略限制：请使用本机 127.0.0.1 / localhost 或 HTTPS 地址打开后再开启语音连麦。',
      };
    }
    if (name === 'NotAllowedError' || name === 'PermissionDeniedError' || name === 'SecurityError') {
      return {
        code: 'permission_denied',
        message: '未能获取麦克风权限，请在浏览器地址栏允许麦克风访问后重试。',
      };
    }
    if (name === 'NotFoundError' || name === 'DevicesNotFoundError') {
      return {
        code: 'no_microphone',
        message: '未检测到可用麦克风设备，请接入麦克风后再试。',
      };
    }
    if (name === 'NotReadableError' || name === 'TrackStartError') {
      return {
        code: 'mic_busy',
        message: '麦克风当前正被其他程序占用，请释放后重试。',
      };
    }
    return {
      code: 'mic_failed',
      message: msg ? ('无法启动麦克风：' + msg) : '无法启动麦克风，请检查浏览器音频设置。',
    };
  }

  function ensureAudioElement() {
    if (audioEl && audioEl.isConnected) return audioEl;
    try {
      if (audioEl) audioEl.remove();
    } catch (_) {}
    const el = document.createElement('audio');
    el.autoplay = true;
    el.playsInline = true;
    el.volume = remoteVolume;
    el.style.display = 'none';
    el.setAttribute('data-tangdou-voice', '1');
    (document.body || document.documentElement).appendChild(el);
    audioEl = el;
    return el;
  }

  function resumeRemoteAudio() {
    if (audioEl && audioEl.srcObject) {
      try {
        const p = audioEl.play();
        if (p && typeof p.catch === 'function') p.catch(() => {});
      } catch (_) {}
    }
    if (audioCtx && audioCtx.state === 'suspended') {
      try { audioCtx.resume().catch(() => {}); } catch (_) {}
    }
  }

  function bindUnlockListeners() {
    if (unlockBound) return;
    unlockBound = true;
    for (const ev of ['pointerdown', 'touchend', 'keydown']) {
      globalThis.addEventListener(ev, resumeRemoteAudio, true);
    }
    globalThis.addEventListener('pagehide', () => api.stop('pagehide'));
    globalThis.addEventListener('beforeunload', () => api.stop('unload'));
  }

  function startMeters() {
    stopMeters();
    try {
      const Ctor = globalThis.AudioContext || globalThis.webkitAudioContext;
      if (!Ctor) return;
      audioCtx = new Ctor();
      if (localStream && localStream.getAudioTracks().length > 0) {
        const src = audioCtx.createMediaStreamSource(localStream);
        localAnalyser = audioCtx.createAnalyser();
        localAnalyser.fftSize = 256;
        src.connect(localAnalyser);
        localBuf = new Uint8Array(localAnalyser.frequencyBinCount);
      }
      if (remoteStream && remoteStream.getAudioTracks().length > 0) {
        const rsrc = audioCtx.createMediaStreamSource(remoteStream);
        remoteAnalyser = audioCtx.createAnalyser();
        remoteAnalyser.fftSize = 256;
        rsrc.connect(remoteAnalyser);
        remoteBuf = new Uint8Array(remoteAnalyser.frequencyBinCount);
      }
      const levelOf = (analyser, buf) => {
        if (!analyser || !buf) return 0;
        analyser.getByteTimeDomainData(buf);
        let sum = 0;
        for (let i = 0; i < buf.length; i += 1) {
          const v = (buf[i] - 128) / 128;
          sum += v * v;
        }
        return Math.sqrt(sum / buf.length);
      };
      meterTimer = setInterval(() => {
        const nextLocal = !localMuted && levelOf(localAnalyser, localBuf) > 0.035;
        const nextRemote = levelOf(remoteAnalyser, remoteBuf) > 0.03;
        if (nextLocal !== localSpeaking || nextRemote !== remoteSpeaking) {
          localSpeaking = nextLocal;
          remoteSpeaking = nextRemote;
          push({ kind: 'speaking', local: localSpeaking, remote: remoteSpeaking });
        }
      }, 180);
    } catch (_) {
      stopMeters();
    }
  }

  function stopMeters() {
    if (meterTimer) { clearInterval(meterTimer); meterTimer = null; }
    localAnalyser = null;
    remoteAnalyser = null;
    localBuf = null;
    remoteBuf = null;
    if (localSpeaking || remoteSpeaking) {
      localSpeaking = false;
      remoteSpeaking = false;
      push({ kind: 'speaking', local: false, remote: false });
    }
    const oldCtx = audioCtx;
    audioCtx = null;
    if (oldCtx) {
      try { oldCtx.close().catch(() => {}); } catch (_) {}
    }
  }

  function closePeerOnly() {
    pendingIce = [];
    if (pc) {
      try {
        pc.onicecandidate = null;
        pc.ontrack = null;
        pc.onconnectionstatechange = null;
        pc.oniceconnectionstatechange = null;
        pc.close();
      } catch (_) {}
      pc = null;
    }
    remoteStream = null;
    if (audioEl) {
      try {
        audioEl.pause();
        audioEl.srcObject = null;
        audioEl.remove();
      } catch (_) {}
      audioEl = null;
    }
    stopMeters();
  }

  function releaseMic() {
    micPromise = null;
    if (localStream) {
      for (const track of localStream.getTracks()) {
        try { track.stop(); } catch (_) {}
      }
      localStream = null;
    }
  }

  function applyLocalMute() {
    if (!localStream) return;
    for (const track of localStream.getAudioTracks()) {
      track.enabled = !localMuted;
    }
  }

  async function ensureMicStream() {
    if (localStream && localStream.getAudioTracks().some(t => t.readyState === 'live')) {
      applyLocalMute();
      return localStream;
    }
    if (micPromise) {
      return micPromise;
    }
    if (!globalThis.isSecureContext) {
      throw Object.assign(new Error('insecure context'), { name: 'SecurityError' });
    }
    if (!navigator.mediaDevices || typeof navigator.mediaDevices.getUserMedia !== 'function') {
      throw Object.assign(new Error('getUserMedia unavailable'), { name: 'NotSupportedError' });
    }
    const req = navigator.mediaDevices.getUserMedia({
      audio: {
        echoCancellation: true,
        noiseSuppression: true,
        autoGainControl: true,
      },
      video: false,
    }).then(stream => {
      localStream = stream;
      applyLocalMute();
      return stream;
    }).finally(() => {
      if (micPromise === req) micPromise = null;
    });
    micPromise = req;
    return req;
  }

  function setRtcState(callId, nextState) {
    if (rtcState === nextState) return;
    rtcState = nextState;
    push({ kind: 'rtc_state', call_id: callId, state: nextState });
  }

  async function flushPendingIce(targetPc) {
    if (!targetPc || !targetPc.remoteDescription) return;
    const items = pendingIce.splice(0, pendingIce.length);
    for (const cand of items) {
      try {
        await targetPc.addIceCandidate(cand);
      } catch (_) {}
    }
  }

  const api = {
    isSupported() {
      return Boolean(
        globalThis.RTCPeerConnection &&
        globalThis.isSecureContext &&
        navigator.mediaDevices &&
        typeof navigator.mediaDevices.getUserMedia === 'function'
      );
    },

    getPreflightError() {
      if (!globalThis.RTCPeerConnection) {
        return '当前浏览器不支持 WebRTC 语音连麦。';
      }
      if (!globalThis.isSecureContext) {
        return '浏览器安全策略限制：请使用本机 127.0.0.1 / localhost 或 HTTPS 地址打开后再开启语音连麦。';
      }
      if (!navigator.mediaDevices || typeof navigator.mediaDevices.getUserMedia !== 'function') {
        return '当前页面环境未开放麦克风权限，请在新浏览器标签页打开后再试。';
      }
      return '';
    },

    setTabCallAlert(active, callerName) {
      try {
        if (typeof document === 'undefined') return;
        if (!baseDocTitle) baseDocTitle = document.title || '移糖豆大作战';
        const want = Boolean(active);
        if (want) {
          tabAlertActive = true;
          const who = String(callerName || '对手').trim() || '对手';
          document.title = '【语音来电】' + who + ' 邀请连麦 · ' + baseDocTitle;
        } else if (tabAlertActive) {
          tabAlertActive = false;
          document.title = baseDocTitle;
        }
      } catch (_) {}
    },

    prepareMic(token) {
      bindUnlockListeners();
      ensureAudioElement();
      const tk = String(token || '');
      if (!globalThis.RTCPeerConnection) {
        push({ kind: 'mic_error', token: tk, code: 'unsupported', message: '当前浏览器不支持 WebRTC 语音连麦。' });
        return;
      }
      ensureMicStream().then(() => {
        push({ kind: 'mic_ready', token: tk });
      }).catch(err => {
        const info = classifyMicError(err);
        push({ kind: 'mic_error', token: tk, code: info.code, message: info.message });
      });
    },

    startPeer(callId, isInitiator, iceServersRaw) {
      bindUnlockListeners();
      const cid = String(callId || '');
      if (!cid) return;
      closePeerOnly();
      activeCallId = cid;
      localMuted = false;
      setRtcState(cid, 'connecting');

      if (!globalThis.RTCPeerConnection) {
        setRtcState(cid, 'failed');
        push({ kind: 'mic_error', token: cid, code: 'unsupported', message: '当前浏览器不支持 WebRTC 语音连麦。' });
        return;
      }

      const iceServers = parseIceServers(iceServersRaw);
      ensureMicStream().then(async stream => {
        if (activeCallId !== cid) return;
        const conn = new RTCPeerConnection({ iceServers });
        pc = conn;

        for (const track of stream.getAudioTracks()) {
          conn.addTrack(track, stream);
        }

        conn.onicecandidate = ev => {
          if (pc !== conn || activeCallId !== cid) return;
          if (ev.candidate) {
            push({
              kind: 'signal',
              call_id: cid,
              signal_type: 'ice',
              sdp: '',
              candidate: ev.candidate.toJSON ? ev.candidate.toJSON() : {
                candidate: ev.candidate.candidate,
                sdpMid: ev.candidate.sdpMid,
                sdpMLineIndex: ev.candidate.sdpMLineIndex,
              },
            });
          }
        };

        conn.ontrack = ev => {
          if (pc !== conn || activeCallId !== cid) return;
          const rStream = (ev.streams && ev.streams[0]) || new MediaStream([ev.track]);
          remoteStream = rStream;
          const el = ensureAudioElement();
          el.srcObject = rStream;
          el.volume = remoteVolume;
          resumeRemoteAudio();
          startMeters();
        };

        const syncState = () => {
          if (pc !== conn || activeCallId !== cid) return;
          const cs = conn.connectionState || conn.iceConnectionState || 'connecting';
          if (cs === 'connected' || cs === 'completed') {
            setRtcState(cid, 'connected');
            resumeRemoteAudio();
          } else if (cs === 'failed') {
            setRtcState(cid, 'failed');
          } else if (cs === 'disconnected') {
            setRtcState(cid, 'reconnecting');
          } else if (cs === 'closed') {
            setRtcState(cid, 'closed');
          } else {
            setRtcState(cid, 'connecting');
          }
        };
        conn.onconnectionstatechange = syncState;
        conn.oniceconnectionstatechange = syncState;

        if (Boolean(isInitiator)) {
          const offer = await conn.createOffer({ offerToReceiveAudio: true });
          if (pc !== conn || activeCallId !== cid) return;
          await conn.setLocalDescription(offer);
          push({
            kind: 'signal',
            call_id: cid,
            signal_type: 'offer',
            sdp: String(offer.sdp || ''),
            candidate: null,
          });
        }
        startMeters();
      }).catch(err => {
        if (activeCallId !== cid) return;
        const info = classifyMicError(err);
        setRtcState(cid, 'failed');
        push({ kind: 'mic_error', token: cid, code: info.code, message: info.message });
      });
    },

    handleSignal(callId, signalType, sdp, candidateRaw) {
      const cid = String(callId || '');
      const stype = String(signalType || '');
      if (!cid || cid !== activeCallId) return;

      const apply = async () => {
        // 等待 peer 创建完成（最多 3 秒，防止 answer 侧先收到 offer）
        let waits = 0;
        while (!pc && activeCallId === cid && waits < 60) {
          await new Promise(r => setTimeout(r, 50));
          waits += 1;
        }
        const conn = pc;
        if (!conn || activeCallId !== cid) return;

        if (stype === 'offer') {
          await conn.setRemoteDescription({ type: 'offer', sdp: String(sdp || '') });
          await flushPendingIce(conn);
          const answer = await conn.createAnswer();
          if (pc !== conn || activeCallId !== cid) return;
          await conn.setLocalDescription(answer);
          push({
            kind: 'signal',
            call_id: cid,
            signal_type: 'answer',
            sdp: String(answer.sdp || ''),
            candidate: null,
          });
        } else if (stype === 'answer') {
          await conn.setRemoteDescription({ type: 'answer', sdp: String(sdp || '') });
          await flushPendingIce(conn);
        } else if (stype === 'ice') {
          let cand = null;
          try {
            cand = typeof candidateRaw === 'string' && candidateRaw ? JSON.parse(candidateRaw) : candidateRaw;
          } catch (_) {
            cand = null;
          }
          if (!cand || typeof cand !== 'object') return;
          if (conn.remoteDescription) {
            await conn.addIceCandidate(cand);
          } else {
            pendingIce.push(cand);
            if (pendingIce.length > 64) pendingIce.shift();
          }
        }
      };

      apply().catch(() => {});
    },

    setMuted(muted) {
      localMuted = Boolean(muted);
      applyLocalMute();
    },

    setRemoteVolume(vol) {
      const v = Number(vol);
      remoteVolume = Number.isFinite(v) ? Math.min(1, Math.max(0, v)) : 1.0;
      if (audioEl) audioEl.volume = remoteVolume;
    },

    stop(_reason) {
      activeCallId = '';
      localMuted = false;
      rtcState = 'idle';
      api.setTabCallAlert(false, '');
      closePeerOnly();
      releaseMic();
    },

    drainEvents() {
      if (queue.length === 0) return '[]';
      const batch = queue.splice(0, queue.length);
      return JSON.stringify(batch);
    },

    getStatus() {
      return JSON.stringify({
        supported: api.isSupported(),
        secureContext: Boolean(globalThis.isSecureContext),
        rtcState,
        localMuted,
        localSpeaking,
        remoteSpeaking,
        callId: activeCallId,
      });
    },
  };

  globalThis.__tangdouVoice = api;
})();
"""
