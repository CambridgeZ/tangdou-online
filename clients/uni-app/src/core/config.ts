export type ClientPlatform =
  | 'uni-h5'
  | 'mp-weixin'
  | 'mp-alipay'
  | 'mp-toutiao'
  | 'mp-baidu'
  | 'mp-qq'
  | 'app';

export function detectClientPlatform(): ClientPlatform {
  // #ifdef H5
  return 'uni-h5';
  // #endif
  // #ifdef MP-WEIXIN
  return 'mp-weixin';
  // #endif
  // #ifdef MP-ALIPAY
  return 'mp-alipay';
  // #endif
  // #ifdef MP-TOUTIAO
  return 'mp-toutiao';
  // #endif
  // #ifdef MP-BAIDU
  return 'mp-baidu';
  // #endif
  // #ifdef MP-QQ
  return 'mp-qq';
  // #endif
  // #ifdef APP-PLUS
  return 'app';
  // #endif
  // eslint-disable-next-line no-unreachable
  return 'uni-h5';
}

export function getPlatformDisplayName(platform?: string): string {
  switch (platform) {
    case 'mp-weixin':
      return '微信小程序';
    case 'uni-h5':
      return '轻量 H5';
    case 'mp-alipay':
      return '支付宝小程序';
    case 'mp-toutiao':
      return '抖音小程序';
    case 'mp-baidu':
      return '百度小程序';
    case 'mp-qq':
      return 'QQ 小程序';
    case 'app':
      return '移动 App';
    case 'godot-web':
    case 'web':
      return '网页版';
    default:
      return '跨端客户端';
  }
}

export function normalizeWsUrl(raw: string): string {
  let s = String(raw || '').trim();
  if (!s) return '';
  if (s.startsWith('https://')) s = `wss://${s.slice(8)}`;
  else if (s.startsWith('http://')) s = `ws://${s.slice(7)}`;
  else if (!s.startsWith('ws://') && !s.startsWith('wss://')) {
    const isLocal = /^(127\.0\.0\.1|localhost|192\.168\.|10\.|172\.)/.test(s);
    s = `${isLocal ? 'ws' : 'wss'}://${s}`;
  }
  s = s.replace(/\/+$/, '');
  if (!s.endsWith('/ws')) {
    s = `${s}/ws`;
  }
  return s;
}

export function wsToHttpOrigin(wsUrl: string): string {
  const clean = normalizeWsUrl(wsUrl);
  if (!clean) return '';
  const withoutPath = clean.replace(/\/ws(\?.*)?$/, '');
  if (withoutPath.startsWith('wss://')) return `https://${withoutPath.slice(6)}`;
  if (withoutPath.startsWith('ws://')) return `http://${withoutPath.slice(5)}`;
  return withoutPath;
}

export function getDefaultWsUrl(): string {
  const envUrl = normalizeWsUrl(import.meta.env.VITE_DEFAULT_WS_URL || '');
  if (envUrl) return envUrl;
  // #ifdef H5
  if (typeof window !== 'undefined' && window.location && window.location.host) {
    const isCapacitor =
      window.location.protocol === 'capacitor:' ||
      Boolean((window as unknown as { Capacitor?: { isNativePlatform?: () => boolean } }).Capacitor?.isNativePlatform?.());
    if (!isCapacitor) {
      const proto = window.location.protocol === 'https:' ? 'wss' : 'ws';
      return `${proto}://${window.location.host}/ws`;
    }
  }
  // #endif
  return 'ws://127.0.0.1:8788/ws';
}

export function getWechatAppId(): string {
  const envId = String(import.meta.env.VITE_WECHAT_APPID || '').trim();
  if (envId) return envId;
  // #ifdef MP-WEIXIN
  try {
    if (typeof wx !== 'undefined' && typeof wx.getAccountInfoSync === 'function') {
      const info = wx.getAccountInfoSync();
      if (info?.miniProgram?.appId) return info.miniProgram.appId;
    }
  } catch {}
  // #endif
  return '';
}

export function getWxCloudConfig(): { env: string; fnName: string } {
  return {
    env: String(import.meta.env.VITE_WX_CLOUD_ENV || '').trim(),
    fnName: String(import.meta.env.VITE_WX_VOIP_CLOUD_FN || 'voipSign').trim(),
  };
}
