<script setup lang="ts">
import { onHide, onLaunch, onShow } from '@dcloudio/uni-app';
import { getWxCloudConfig } from './core/config';

onLaunch(() => {
  // #ifdef MP-WEIXIN
  const cloudCfg = getWxCloudConfig();
  if (cloudCfg.env && typeof wx !== 'undefined' && wx.cloud) {
    try {
      wx.cloud.init({ env: cloudCfg.env, traceUser: false });
    } catch {}
  }
  // #endif
});

onShow(() => {});
onHide(() => {});
</script>

<style>
page,
html,
body {
  background-color: #fff3e0;
  color: #3c2618;
  font-family: -apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', sans-serif;
  box-sizing: border-box;
  margin: 0;
  padding: 0;
  -webkit-tap-highlight-color: transparent;
}

view,
text,
button,
input,
scroll-view {
  box-sizing: border-box;
}

button::after {
  border: none;
}

.cartoon-card {
  background: #fffdf8;
  border: 3px solid #3c2618;
  border-radius: 18px;
  box-shadow: 0 5px 0 rgba(60, 38, 24, 0.22);
}

.cartoon-pill {
  border: 2px solid #3c2618;
  border-radius: 999px;
}

.cartoon-btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  font-weight: 700;
  color: #3c2618;
  border: 3px solid #3c2618;
  border-radius: 14px;
  box-shadow: 0 4px 0 rgba(60, 38, 24, 0.22);
  transition: transform 0.08s ease, box-shadow 0.08s ease, opacity 0.15s ease;
  padding: 10px 16px;
  line-height: 1.2;
  background: #fff3e0;
}

.cartoon-btn:active {
  transform: translateY(2px);
  box-shadow: 0 1px 0 rgba(60, 38, 24, 0.22);
}

.cartoon-btn.is-disabled {
  opacity: 0.48;
  pointer-events: none;
  box-shadow: none;
}

.btn-gold {
  background: #ffc928;
  color: #3c2618;
}

.btn-mint {
  background: #34c769;
  color: #ffffff;
}

.btn-sky {
  background: #3399ff;
  color: #ffffff;
}

.btn-coral {
  background: #ff6b57;
  color: #ffffff;
}

.btn-lavender {
  background: #9b72f2;
  color: #ffffff;
}

.btn-warm {
  background: #fff3e0;
  color: #3c2618;
}

.btn-soft-red {
  background: #ffe9e9;
  color: #a61c1c;
}
</style>
