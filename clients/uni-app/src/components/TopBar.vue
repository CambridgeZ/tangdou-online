<template>
  <view class="top-bar cartoon-card" :style="{ marginTop: `${safeTopPx}px` }">
    <view class="row-main">
      <view class="room-group">
        <view class="status-dot" :class="`dot-${connStatus}`" />
        <text class="room-code">房号 {{ roomCode }}</text>
        <view class="mini-btn btn-warm" @click="$emit('copy-room')">复制</view>
        <!-- #ifdef MP-WEIXIN -->
        <button class="mini-btn btn-mint share-native-btn" open-type="share">邀好友</button>
        <!-- #endif -->
        <!-- #ifndef MP-WEIXIN -->
        <view class="mini-btn btn-mint" @click="$emit('copy-invite')">邀好友</view>
        <!-- #endif -->
      </view>

      <view class="right-group">
        <view class="phase-pill cartoon-pill">{{ phaseLabel }}</view>
        <view class="mini-btn btn-warm" @click="$emit('open-settings')">设置</view>
        <view class="mini-btn btn-soft-red" @click="$emit('leave')">退房</view>
      </view>
    </view>

    <!-- 语音连麦控制条（仅 p1 / p2 玩家可见） -->
    <view v-if="isPlayer" class="row-voice">
      <template v-if="!voice || voice.status === 'idle'">
        <view
          class="voice-btn"
          :class="bothConnected ? 'btn-sky' : 'btn-warm is-disabled'"
          @click="$emit('voice-invite')"
        >
          {{ bothConnected ? '发起语音连麦' : '等待对手入座后可连麦' }}
        </view>
      </template>

      <template v-else-if="voice.status === 'ringing'">
        <template v-if="voice.caller === myRole">
          <view class="voice-pill pill-ring">
            呼叫对手连麦中 {{ Math.ceil((voice.ring_remaining_ms || 0) / 1000) }}s…
          </view>
          <view class="mini-btn btn-soft-red" @click="$emit('voice-cancel')">取消呼叫</view>
        </template>
        <template v-else>
          <view class="voice-pill pill-incoming" @click="$emit('voice-accept')">
            对手邀请连麦！点此接听
          </view>
          <view class="mini-btn btn-mint" @click="$emit('voice-accept')">接受</view>
          <view class="mini-btn btn-soft-red" @click="$emit('voice-reject')">拒绝</view>
        </template>
      </template>

      <template v-else-if="voice.status === 'active'">
        <view class="voice-pill pill-active">
          <text v-if="voice.reconnecting">
            连麦重连中 {{ Math.ceil((voice.reconnect_remaining_ms || 0) / 1000) }}s
          </text>
          <text v-else>
            {{ transportTag }} · {{ formattedCallTime }}
            <text v-if="voiceRuntime.remoteSpeaking"> · 对方说话中</text>
            <text v-else-if="peerMuted"> · 对方闭麦</text>
          </text>
        </view>

        <!-- 跨端/降级对讲模式：按住说话按钮 -->
        <view
          v-if="voiceRuntime.transport === 'voice_clip'"
          class="voice-btn ptt-btn"
          :class="voiceRuntime.recordingClip ? 'btn-coral' : 'btn-gold'"
          @touchstart.stop.prevent="$emit('ptt-start')"
          @touchend.stop.prevent="$emit('ptt-stop')"
          @touchcancel.stop.prevent="$emit('ptt-stop')"
          @mousedown.stop.prevent="$emit('ptt-start')"
          @mouseup.stop.prevent="$emit('ptt-stop')"
          @mouseleave="$emit('ptt-stop')"
        >
          {{ voiceRuntime.recordingClip ? '松开发送语音…' : '按住说话' }}
        </view>

        <!-- 全双工 WebRTC / 微信官方 VoIP 模式：开闭麦 -->
        <view
          v-else
          class="mini-btn"
          :class="voiceRuntime.localMuted ? 'btn-coral' : 'btn-gold'"
          @click="$emit('voice-toggle-mute')"
        >
          {{ voiceRuntime.localMuted ? '麦:闭' : '麦:开' }}
        </view>

        <view class="mini-btn btn-soft-red" @click="$emit('voice-hangup')">挂断</view>
      </template>

      <text v-if="roleBadge" class="role-chip">{{ roleBadge }}</text>
    </view>

    <view v-else class="row-voice">
      <view class="voice-pill pill-spec">观战席位 · 仅可旁观，终局同步揭晓</view>
    </view>
  </view>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import type { ConnectionStatus } from '../core/connection';
import type { GamePhase, PlayerRole, VoiceState } from '../core/protocol';
import { formatMs } from '../core/theme';
import type { VoiceRuntimeSnapshot } from '../core/voice';

const props = defineProps<{
  safeTopPx: number;
  roomCode: string;
  connStatus: ConnectionStatus;
  phase: GamePhase;
  myRole: PlayerRole;
  bothConnected: boolean;
  voice?: VoiceState;
  voiceRuntime: VoiceRuntimeSnapshot;
  callElapsedMs: number;
}>();

defineEmits<{
  (e: 'copy-room'): void;
  (e: 'copy-invite'): void;
  (e: 'open-settings'): void;
  (e: 'leave'): void;
  (e: 'voice-invite'): void;
  (e: 'voice-cancel'): void;
  (e: 'voice-accept'): void;
  (e: 'voice-reject'): void;
  (e: 'voice-hangup'): void;
  (e: 'voice-toggle-mute'): void;
  (e: 'ptt-start'): void;
  (e: 'ptt-stop'): void;
}>();

const isPlayer = computed(() => props.myRole === 'p1' || props.myRole === 'p2');

const phaseLabel = computed(() => {
  switch (props.phase) {
    case 'lobby':
      return '房间集合';
    case 'prep':
      return '秘密布阵';
    case 'rps':
      return '猜拳定先手';
    case 'battle':
      return '攻击阶段';
    case 'finished':
      return '终局揭晓';
    default:
      return '联机中';
  }
});

const roleBadge = computed(() => {
  if (props.myRole === 'p1') return '你是 玩家1';
  if (props.myRole === 'p2') return '你是 玩家2';
  return '';
});

const peerMuted = computed(() => {
  if (!props.voice || !isPlayer.value) return false;
  return props.myRole === 'p1' ? Boolean(props.voice.muted?.p2) : Boolean(props.voice.muted?.p1);
});

const transportTag = computed(() => {
  switch (props.voiceRuntime.transport) {
    case 'webrtc':
      return '实时连麦';
    case 'wx_voip':
      return '微信语音';
    case 'voice_clip':
      return '跨端对讲';
    default:
      return '连麦中';
  }
});

const formattedCallTime = computed(() => formatMs(props.callElapsedMs));
</script>

<style scoped>
.top-bar {
  padding: 10px 12px;
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.row-main,
.row-voice {
  display: flex;
  align-items: center;
  justify-content: space-between;
  flex-wrap: wrap;
  gap: 6px;
}

.room-group,
.right-group {
  display: flex;
  align-items: center;
  gap: 6px;
  flex-wrap: wrap;
}

.status-dot {
  width: 10px;
  height: 10px;
  border-radius: 999px;
  border: 2px solid #3c2618;
}

.dot-connected {
  background: #34c769;
}

.dot-connecting,
.dot-reconnecting {
  background: #ffc928;
}

.dot-offline,
.dot-idle {
  background: #ff6b57;
}

.room-code {
  font-size: 14px;
  font-weight: 800;
  color: #3c2618;
  letter-spacing: 0.5px;
}

.phase-pill {
  padding: 3px 10px;
  font-size: 12px;
  font-weight: 800;
  background: #fff8db;
  color: #3c2618;
}

.mini-btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  padding: 4px 10px;
  font-size: 12px;
  font-weight: 800;
  border: 2px solid #3c2618;
  border-radius: 10px;
  box-shadow: 0 2px 0 rgba(60, 38, 24, 0.18);
  line-height: 1.2;
}

.share-native-btn {
  margin: 0;
  height: auto;
}

.voice-btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  padding: 5px 12px;
  font-size: 12px;
  font-weight: 800;
  border: 2px solid #3c2618;
  border-radius: 999px;
  box-shadow: 0 2px 0 rgba(60, 38, 24, 0.18);
}

.ptt-btn {
  user-select: none;
  padding: 6px 16px;
}

.voice-pill {
  padding: 4px 10px;
  font-size: 12px;
  font-weight: 700;
  border-radius: 999px;
  border: 2px solid #3c2618;
}

.pill-ring {
  background: #fff8db;
  color: #855800;
}

.pill-incoming {
  background: #ffe0db;
  color: #a61c1c;
  border-color: #ff5252;
  animation: pulse-ring 1.1s ease infinite;
}

.pill-active {
  background: #e3f9ef;
  color: #146c43;
  border-color: #34c769;
}

.pill-spec {
  background: #f3ecff;
  color: #4b2c85;
  border-color: #9b72f2;
}

.role-chip {
  font-size: 11px;
  font-weight: 700;
  color: #765640;
  margin-left: auto;
}

@keyframes pulse-ring {
  0%,
  100% {
    transform: scale(1);
  }
  50% {
    transform: scale(1.03);
  }
}
</style>
