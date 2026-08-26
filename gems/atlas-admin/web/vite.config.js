import { defineConfig } from "vite";
import preact from "@preact/preset-vite";

// Optional richer shell. Shipped UI lives in ../public (no Node required at runtime).
export default defineConfig({
  plugins: [preact()],
  build: {
    outDir: "../public",
    emptyOutDir: false
  }
});
