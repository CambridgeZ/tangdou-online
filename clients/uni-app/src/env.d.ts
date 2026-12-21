/// <reference types="vite/client" />

declare module '*.vue' {
  import type { DefineComponent } from 'vue';
  const component: DefineComponent<Record<string, unknown>, Record<string, unknown>, unknown>;
  export default component;
}

interface ImportMetaEnv {
  readonly VITE_DEFAULT_WS_URL?: string;
  readonly VITE_WECHAT_APPID?: string;
  readonly VITE_WX_CLOUD_ENV?: string;
  readonly VITE_WX_VOIP_CLOUD_FN?: string;
}

interface ImportMeta {
  readonly env: ImportMetaEnv;
}
