# Iris Mobile

Iris 的独立 Flutter 移动版。目标是让手机直连用户配置的供应商，密钥、会话和作品保存在本机，无需 Iris 后端。首个对外版本以 Web 版用户功能等价为目标，不照搬 Web 布局。

**当前状态：已初始化 Android / iOS 工程并安装基础依赖，尚未实现业务功能。** Web 行为基准为相邻 `image_generation` 仓库的 `acc28ec`。

## 本地开发

工程使用 **Flutter 3.50.0 stable / Dart 3.14.0**。使用 FVM 时可根据 `.fvmrc` 安装 SDK，并将下列 `flutter` 命令改为 `fvm flutter`。

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

运行前用 `flutter devices` 确认 Android 真机或模拟器可用。iOS 构建和运行需在 macOS / Xcode 环境完成。脚手架配置的最低版本为 Android API 24 / iOS 15，目前使用临时标识：Android `com.example.iris_mobile`、iOS `com.example.irisMobile`。兼容性和正式发布标识、签名另行验证。

## 规划与验收

- [功能清单与验收标准](FEATURES.md)：按编号审阅保留、适配和新增能力。
- [开发规划](DEVELOPMENT_PLAN.md)：直连与本地数据约束、任务恢复规则、阶段和验收证据。正式接入目标和发布渠道仍待确认。

默认 Android 真机先行、iOS 独立验收。相册写入插件等平台验证后再定；真实供应商验证须单列，不能由 mock 结果替代。
