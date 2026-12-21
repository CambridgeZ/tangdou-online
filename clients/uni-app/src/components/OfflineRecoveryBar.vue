<template>
  <view class="recovery-wrap">
    <!-- 对手掉线恢复横幅（在线玩家可见） -->
    <view v-if="offlineRecovery" class="recovery-card cartoon-card">
      <view class="rec-header">
        <text class="rec-title">
          {{
            offlineRecovery.grace_expired
              ? '对手掉线已超过保留期（席位仍受保护，不会让陌生人顶号）'
              : `对手暂时掉线，阶段计时已自动暂停（席位保留剩余 ${formatMs(offlineRecovery.grace_remaining_ms)}）`
          }}
        </text>
      </view>

      <view v-if="offlineRecovery.takeover_code" class="takeover-box">
        <text class="takeover-label">
          一次性接管口令（剩余 {{ formatMs(offlineRecovery.takeover_remaining_ms) }}）：
        </text>
        <text class="takeover-code">{{ offlineRecovery.takeover_code }}</text>
        <view class="mini-btn btn-gold" @click="$emit('copy-takeover', offlineRecovery.takeover_code)">
          复制口令
        </view>
      </view>

      <view class="rec-actions">
        <view class="mini-btn btn-warm" @click="$emit('offline-action', 'keep_waiting')">
          继续等待（续时）
        </view>
        <view class="mini-btn btn-sky" @click="$emit('offline-action', 'issue_takeover')">
          生成 6 位接管口令
        </view>
        <view
          class="mini-btn"
          :class="offlineRecovery.can_claim_win ? 'btn-coral' : 'btn-warm is-disabled'"
          @click="offlineRecovery.can_claim_win && $emit('offline-action', 'claim_win')"
        >
          判胜结束
        </view>
      </view>
    </view>

    <!-- 观战者接管席位入口（换设备重连时使用） -->
    <view v-if="takeoverAvailable && myRole === 'spectator'" class="takeover-claim cartoon-card">
      <text class="rec-title">检测到当前房间有离线席位支持口令接管</text>
      <view class="claim-row">
        <input
          v-model="inputCode"
          class="claim-input"
          maxlength="6"
          placeholder="输入对手提供的 6 位接管口令"
        />
        <view class="mini-btn btn-mint" @click="submitTakeover">恢复席位</view>
      </view>
    </view>
  </view>
</template>

<script setup lang="ts">
import { ref } from 'vue';
import type { OfflineRecovery, PlayerRole } from '../core/protocol';
import { formatMs } from '../core/theme';

defineProps<{
  offlineRecovery: OfflineRecovery | null;
  takeoverAvailable: boolean;
  myRole: PlayerRole;
}>();

const emit = defineEmits<{
  (e: 'offline-action', action: 'keep_waiting' | 'claim_win' | 'issue_takeover'): void;
  (e: 'copy-takeover', code: string): void;
  (e: 'claim-takeover', code: string): void;
}>();

const inputCode = ref('');

function submitTakeover() {
  const clean = inputCode.value.trim().toUpperCase();
  if (clean.length !== 6) {
    uni.showToast({ title: '请输入完整 6 位接管口令', icon: 'none' });
    return;
  }
  emit('claim-takeover', clean);
}
</script>

<style scoped>
.recovery-wrap {
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.recovery-card,
.takeover-claim {
  background: #fff8db;
  border-color: #c98b00;
  padding: 10px 12px;
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.rec-title {
  font-size: 13px;
  font-weight: 800;
  color: #5c3c00;
}

.takeover-box {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px;
  background: #fffdf8;
  border: 2px dashed #c98b00;
  border-radius: 12px;
  padding: 6px 10px;
}

.takeover-label {
  font-size: 12px;
  color: #765640;
}

.takeover-code {
  font-size: 18px;
  font-weight: 900;
  letter-spacing: 2px;
  color: #3c2618;
}

.rec-actions {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
}

.mini-btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  padding: 5px 12px;
  font-size: 12px;
  font-weight: 800;
  border: 2px solid #3c2618;
  border-radius: 10px;
}

.claim-row {
  display: flex;
  gap: 8px;
  align-items: center;
}

.claim-input {
  flex: 1;
  min-width: 0;
  height: 40px;
  min-height: 40px;
  line-height: 22px;
  background: #ffffff;
  border: 2px solid #3c2618;
  border-radius: 10px;
  padding: 6px 10px;
  font-size: 14px;
  font-weight: 700;
}
</style>
