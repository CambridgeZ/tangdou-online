<template>
  <view v-if="visible" class="modal-mask" @click.self="$emit('close')">
    <view class="modal-card cartoon-card">
      <view class="modal-head">
        <text class="modal-title">声音与联机设置</text>
        <view class="close-btn" @click="$emit('close')">关闭</view>
      </view>

      <view class="setting-row">
        <text class="row-label">全部静音</text>
        <switch :checked="settings.muted" color="#34c769" @change="onToggle('muted', $event)" />
      </view>

      <view class="setting-row">
        <text class="row-label">关闭背景音乐（BGM）</text>
        <switch :checked="settings.bgmMuted" color="#34c769" @change="onToggle('bgmMuted', $event)" />
      </view>

      <view class="setting-row">
        <text class="row-label">减少动态效果</text>
        <switch :checked="settings.reducedMotion" color="#34c769" @change="onToggle('reducedMotion', $event)" />
      </view>

      <view class="setting-col">
        <text class="row-label">终局复盘播放速度</text>
        <view class="speed-row">
          <view
            v-for="sp in [0.75, 1, 1.5, 2]"
            :key="sp"
            class="speed-pill"
            :class="settings.replaySpeed === sp ? 'btn-gold' : 'btn-warm'"
            @click="update({ replaySpeed: sp })"
          >
            {{ sp }}x
          </view>
        </view>
      </view>

      <view class="divider" />

      <view class="setting-col">
        <text class="row-label">联机服务器 IP / 域名</text>
        <text class="row-hint">
          支持直接输入局域网 IP:端口（如 192.168.1.10:8788）或域名（如 game.example.com），保存时会自动补全 ws:// / wss:// 与 /ws。
        </text>
        <input
          v-model="draftServer"
          class="server-input"
          placeholder="例如 192.168.1.10:8788 或 game.example.com"
        />
        <view class="server-actions">
          <view class="mini-btn btn-sky" @click="testServer">连通性检测</view>
          <view class="mini-btn btn-gold" @click="applyServer">保存地址</view>
          <view class="mini-btn btn-warm" @click="resetServer">恢复默认</view>
        </view>
        <text v-if="healthMsg" class="health-msg">{{ healthMsg }}</text>
      </view>

      <view class="divider" />

      <view class="legal-row" @click="openLegal">
        <text class="legal-link">查看《用户协议与隐私保护指引》 →</text>
      </view>
    </view>
  </view>
</template>

<script setup lang="ts">
import { ref, watch } from 'vue';
import { getDefaultWsUrl, normalizeWsUrl, wsToHttpOrigin } from '../core/config';
import type { UserSettings } from '../core/storage';

const props = defineProps<{
  visible: boolean;
  settings: UserSettings;
  serverUrl: string;
}>();

const emit = defineEmits<{
  (e: 'close'): void;
  (e: 'update-settings', next: UserSettings): void;
  (e: 'update-server', url: string): void;
}>();

const draftServer = ref(props.serverUrl);
const healthMsg = ref('');

watch(
  () => props.visible,
  open => {
    if (open) {
      draftServer.value = props.serverUrl;
      healthMsg.value = '';
    }
  },
);

function update(patch: Partial<UserSettings>) {
  emit('update-settings', { ...props.settings, ...patch });
}

function onToggle(key: 'muted' | 'bgmMuted' | 'reducedMotion', ev: unknown) {
  const detail = (ev as { detail?: { value?: boolean } } | null)?.detail;
  update({ [key]: Boolean(detail?.value) });
}

function applyServer() {
  const clean = normalizeWsUrl(draftServer.value);
  if (!clean) {
    uni.showToast({ title: '请输入有效的服务器地址', icon: 'none' });
    return;
  }
  draftServer.value = clean;
  emit('update-server', clean);
  uni.showToast({ title: '服务器地址已保存', icon: 'success' });
}

function resetServer() {
  const def = getDefaultWsUrl();
  draftServer.value = def;
  emit('update-server', '');
  uni.showToast({ title: '已恢复默认地址', icon: 'none' });
}

function testServer() {
  const clean = normalizeWsUrl(draftServer.value || props.serverUrl);
  const origin = wsToHttpOrigin(clean);
  if (!origin) {
    healthMsg.value = '地址格式无效';
    return;
  }
  healthMsg.value = '正在检测 /healthz …';
  uni.request({
    url: `${origin}/healthz`,
    method: 'GET',
    timeout: 5000,
    success: res => {
      const data = res.data as Record<string, unknown> | undefined;
      if (res.statusCode === 200 && data?.ok) {
        healthMsg.value = `连接成功！当前在线 ${data.clients ?? 0} 人，活跃房间 ${data.rooms ?? 0} 个`;
      } else {
        healthMsg.value = `服务端响应异常（HTTP ${res.statusCode}）`;
      }
    },
    fail: () => {
      healthMsg.value = '连接失败：请检查服务端是否运行，或在微信开发者工具勾选「不校验合法域名」';
    },
  });
}

function openLegal() {
  uni.navigateTo({ url: '/pages/legal/index' });
}
</script>

<style scoped>
.modal-mask {
  position: fixed;
  inset: 0;
  background: rgba(60, 38, 24, 0.52);
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 18px;
  z-index: 950;
}

.modal-card {
  width: 100%;
  max-width: 440px;
  max-height: 86vh;
  overflow-y: auto;
  padding: 18px;
  display: flex;
  flex-direction: column;
  gap: 12px;
}

.modal-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
}

.modal-title {
  font-size: 18px;
  font-weight: 800;
}

.close-btn {
  padding: 4px 12px;
  font-size: 12px;
  font-weight: 800;
  border: 2px solid #3c2618;
  border-radius: 10px;
  background: #ffe9e9;
}

.setting-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
}

.setting-col {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.row-label {
  font-size: 14px;
  font-weight: 700;
}

.row-hint {
  font-size: 11px;
  color: #765640;
  line-height: 1.45;
}

.speed-row {
  display: flex;
  gap: 8px;
}

.speed-pill {
  flex: 1;
  text-align: center;
  padding: 6px 0;
  font-size: 13px;
  font-weight: 800;
  border: 2px solid #3c2618;
  border-radius: 10px;
}

.server-input {
  width: 100%;
  height: 42px;
  min-height: 42px;
  line-height: 22px;
  background: #ffffff;
  border: 2px solid #3c2618;
  border-radius: 10px;
  padding: 8px 10px;
  font-size: 13px;
}

.server-actions {
  display: flex;
  gap: 8px;
  flex-wrap: wrap;
}

.mini-btn {
  padding: 6px 12px;
  font-size: 12px;
  font-weight: 800;
  border: 2px solid #3c2618;
  border-radius: 10px;
}

.health-msg {
  font-size: 12px;
  font-weight: 700;
  color: #146c43;
}

.divider {
  height: 1px;
  background: #e6c8a8;
}

.legal-row {
  text-align: center;
  padding: 4px 0;
}

.legal-link {
  font-size: 13px;
  font-weight: 700;
  color: #0d4d8f;
}
</style>
