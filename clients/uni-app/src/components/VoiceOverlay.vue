<template>
  <view class="voice-overlay-wrap">
    <view v-if="showIncoming" class="incoming-card cartoon-card">
      <view class="incoming-info">
        <text class="incoming-title">语音连麦邀请</text>
        <text class="incoming-sub">
          {{ callerName }} 邀请你边连麦边玩（剩余 {{ Math.ceil((voice?.ring_remaining_ms || 0) / 1000) }}s）
        </text>
      </view>
      <view class="incoming-actions">
        <view class="cartoon-btn btn-mint btn-sm" @click="$emit('accept')">接受连麦</view>
        <view class="cartoon-btn btn-soft-red btn-sm" @click="$emit('reject')">拒绝</view>
      </view>
    </view>

    <view v-if="voiceHint" class="hint-banner">
      <text class="hint-text">{{ voiceHint }}</text>
    </view>
  </view>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import type { PlayerRole, VoiceState } from '../core/protocol';

const props = defineProps<{
  voice?: VoiceState;
  myRole: PlayerRole;
  callerName: string;
  voiceHint: string;
}>();

defineEmits<{
  (e: 'accept'): void;
  (e: 'reject'): void;
}>();

const showIncoming = computed(
  () =>
    Boolean(props.voice) &&
    props.voice?.status === 'ringing' &&
    props.voice?.callee === props.myRole,
);
</script>

<style scoped>
.voice-overlay-wrap {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.incoming-card {
  background: #fff5f3;
  border-color: #ff5252;
  padding: 12px 14px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  flex-wrap: wrap;
  gap: 10px;
  animation: border-pulse 1.2s ease infinite;
}

@keyframes border-pulse {
  0%,
  100% {
    box-shadow: 0 4px 0 rgba(255, 82, 82, 0.25);
  }
  50% {
    box-shadow: 0 4px 14px rgba(255, 82, 82, 0.45);
  }
}

.incoming-info {
  display: flex;
  flex-direction: column;
  gap: 2px;
}

.incoming-title {
  font-size: 15px;
  font-weight: 800;
  color: #a61c1c;
}

.incoming-sub {
  font-size: 12px;
  color: #5a3d2b;
}

.incoming-actions {
  display: flex;
  gap: 8px;
}

.btn-sm {
  padding: 6px 14px;
  font-size: 13px;
}

.hint-banner {
  background: #e6f3ff;
  border: 2px solid #3399ff;
  border-radius: 12px;
  padding: 7px 12px;
}

.hint-text {
  font-size: 12px;
  font-weight: 700;
  color: #0d4d8f;
}
</style>
