import { defineConfig } from 'vite';
import uni from '@dcloudio/vite-plugin-uni';

export default defineConfig({
  base: './',
  plugins: [uni()],
  server: {
    host: '0.0.0.0',
    port: 5173,
    proxy: {
      '/ws': {
        target: 'ws://127.0.0.1:8788',
        ws: true,
        changeOrigin: true,
      },
      '/api': {
        target: 'http://127.0.0.1:8788',
        changeOrigin: true,
      },
      '/multiplayer': {
        target: 'http://127.0.0.1:8788',
        changeOrigin: true,
      },
      '/healthz': {
        target: 'http://127.0.0.1:8788',
        changeOrigin: true,
      },
    },
  },
});
