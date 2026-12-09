import { defineConfig } from "tsup";

export default defineConfig({
  // sqlite is a prefix-only Node builtin; stripping the prefix resolves an npm package instead.
  removeNodeProtocol: false,
});
