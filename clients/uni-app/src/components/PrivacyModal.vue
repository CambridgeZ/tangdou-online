<template>
  <view v-if="visible" class="modal-mask">
    <view class="modal-card cartoon-card">
      <text class="modal-title">隐私保护提示</text>
      <text class="modal-body">
        欢迎体验《移糖豆大作战》！在您使用双人联机、剪贴板复制房号及语音连麦等功能前，请先阅读并同意
        <text class="link-text" @click="openLegal">《用户协议与隐私保护指引》</text>
        。我们仅在您主动开启语音连麦时申请麦克风权限，不会在后台收集无关信息。
      </text>
      <view class="modal-actions">
        <view class="cartoon-btn btn-warm btn-half" @click="handleDisagree">暂不同意</view>
        <!-- #ifdef MP-WEIXIN -->
        <button
          class="cartoon-btn btn-mint btn-half wx-agree-btn"
          open-type="agreePrivacyAuthorization"
          @agreeprivacyauthorization="handleAgree"
        >
          同意并继续
        </button>
        <!-- #endif -->
        <!-- #ifndef MP-WEIXIN -->
        <view class="cartoon-btn btn-mint btn-half" @click="handleAgree">同意并继续</view>
        <!-- #endif -->
      </view>
    </view>
  </view>
</template>

<script setup lang="ts">
defineProps<{
  visible: boolean;
}>();

const emit = defineEmits<{
  (e: 'agree'): void;
  (e: 'disagree'): void;
}>();

function openLegal() {
  uni.navigateTo({ url: '/pages/legal/index' });
}

function handleAgree() {
  emit('agree');
}

function handleDisagree() {
  emit('disagree');
}
</script>

<style scoped>
.modal-mask {
  position: fixed;
  inset: 0;
  background: rgba(60, 38, 24, 0.56);
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 20px;
  z-index: 999;
}

.modal-card {
  width: 100%;
  max-width: 380px;
  padding: 20px;
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.modal-title {
  font-size: 18px;
  font-weight: 800;
  color: #3c2618;
  text-align: center;
}

.modal-body {
  font-size: 13px;
  line-height: 1.65;
  color: #5a3d2b;
}

.link-text {
  color: #0d4d8f;
  font-weight: 800;
  text-decoration: underline;
}

.modal-actions {
  display: flex;
  gap: 10px;
}

.btn-half {
  flex: 1;
  font-size: 14px;
  padding: 10px 12px;
}

.wx-agree-btn {
  margin: 0;
  height: auto;
}
</style>
