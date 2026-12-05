import { fileURLToPath } from 'node:url';
import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';

export default defineConfig({
  plugins: [react()],
  appType: 'mpa',
  server: {
    port: 5174,
    strictPort: true,
    proxy: {
      '/api': 'http://127.0.0.1:8000',
    },
  },
  build: {
    rolldownOptions: {
      input: {
        ru: fileURLToPath(new URL('./index.html', import.meta.url)),
        uz: fileURLToPath(new URL('./uz/index.html', import.meta.url)),
      },
    },
  },
});
