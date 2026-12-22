<template>
  <scroll-view scroll-y class="legal-page">
    <view class="legal-card cartoon-card">
      <text class="legal-title">《移糖豆大作战》用户协议与隐私保护指引</text>
      <text class="legal-meta">更新日期：2026 年 12 月 · 适用端：微信小程序 / H5 / 多端客户端</text>

      <view class="legal-section">
        <text class="sec-h">1. 我们收集的信息及用途</text>
        <text class="sec-p">
          （1）昵称与房间联机数据：您主动输入的对局昵称、房间码及排兵布阵/猜拳/攻击指令仅用于双人实时联机同步及断线重连恢复，对局结束并超时闲置后服务端将自动清理。
        </text>
        <text class="sec-p">
          （2）麦克风权限（scope.record）：仅在您主动发起或接受「双人语音连麦」时申请使用，用于向同房对手传输实时语音。我们不会在后台静默录音，也不会留存您的长期语音记录；跨端临时对讲音频片段在服务端最长保留 60 秒后自动销毁。
        </text>
        <text class="sec-p">
          （3）本地缓存：用于保存您的音量设置、昵称偏好及未结束对局的断线重连凭证（resume_token），随时可在应用设置或微信清理缓存中清除。
        </text>
      </view>

      <view class="legal-section">
        <text class="sec-h">2. 第三方服务与数据共享</text>
        <text class="sec-p">
          微信小程序端实时语音使用微信官方「多人音视频对话（wx.joinVoIPChat）」能力；浏览器端使用标准 WebRTC 点对点音频连接。我们不会向任何无关第三方出售或共享您的个人信息。
        </text>
      </view>

      <view class="legal-section">
        <text class="sec-h">3. 公平对战与文明交流</text>
        <text class="sec-p">
          本应用为休闲双人策略桌游，不包含任何虚拟充值或赌博内容。使用语音连麦功能时，请遵守法律法规并保持文明交流，您可随时点击「闭麦」或「挂断」结束通话。
        </text>
      </view>

      <view class="legal-actions">
        <view class="cartoon-btn btn-gold" @click="goBack">我已了解，返回游戏</view>
      </view>
    </view>
  </scroll-view>
</template>

<script setup lang="ts">
function goBack() {
  uni.navigateBack({
    fail: () => {
      uni.reLaunch({ url: '/pages/index/index' });
    },
  });
}
</script>

<style scoped>
.legal-page {
  min-height: 100vh;
  background: #fff3e0;
  padding: 16px;
}

.legal-card {
  max-width: 720px;
  margin: 0 auto 24px;
  padding: 20px;
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.legal-title {
  font-size: 20px;
  font-weight: 800;
  color: #3c2618;
}

.legal-meta {
  font-size: 12px;
  color: #765640;
}

.legal-section {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.sec-h {
  font-size: 15px;
  font-weight: 700;
  color: #3c2618;
}

.sec-p {
  font-size: 13px;
  line-height: 1.65;
  color: #5a3d2b;
}

.legal-actions {
  margin-top: 8px;
  display: flex;
  justify-content: center;
}
</style>
