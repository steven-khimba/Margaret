import { defineConfig } from "vite";
export default defineConfig({
  server: {
    port: 5188,
    strictPort: true,
    proxy: {
      "/oauth": process.env.API_PROXY || "http://127.0.0.1:8787",
      "/auth": process.env.API_PROXY || "http://127.0.0.1:8787",
      "/api": process.env.API_PROXY || "http://127.0.0.1:8787",
      "/health": process.env.API_PROXY || "http://127.0.0.1:8787",
    },
  },
});
