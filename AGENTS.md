# Iris 仓库开发约定

- `apps/web/` 是 React + Express 应用；修改前先读 [Web 开发约定](apps/web/AGENTS.md)。在该目录运行 `npm ci`、`npm run typecheck` 和 `npm run build`。
- `apps/flutter/` 是 Flutter 应用；在该目录使用 `.fvmrc` 指定的 SDK，运行 `flutter pub get --enforce-lockfile`、`flutter analyze` 和 `flutter test`。涉及 Android 打包时再按 [Flutter README](apps/flutter/README.md) 验证 APK。
- 平台通过目录区分；日常从 `main` 建功能分支。两个应用依赖、数据和发布独立，不必为了同仓而共用后端或绑定版本。
- Web 的供应商 Key 仅在 Express 服务端持久化和使用，不回传浏览器；Flutter 的供应商 Key 留在设备安全存储中。`.env`、运行时数据、Android 签名、构建产物和本地工具配置不得提交。
- 迁移备份分支只用于回溯；不要在其上继续开发、改写历史或强推。
