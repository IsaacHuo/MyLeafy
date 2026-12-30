import { configDefaults, defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    environment: "jsdom",
    // Use jsdom storage even when Node exposes its own Web Storage globals.
    execArgv: ["--no-experimental-webstorage"],
    exclude: [...configDefaults.exclude, "e2e/**"],
    setupFiles: ["./src/test/setup.ts"]
  }
});
