# Iris Mobile

一款自用的 Android 图像创作工具：手机直接请求你选的 HTTPS Images 供应商，无需 Iris 服务器或开着电脑。无网时可继续浏览、收藏和整理已保存的作品。iOS 工程保留，尚未做 iPhone 构建和验收。

## 在手机上开始

1. 安装本机生成的 `build/app/outputs/flutter-apk/app-release.apk`。这是侧载包，不会上架。
2. 在 App 内打开 **设置 → 模型供应商 → 新增供应商**。照 Web 版同一条配置填写 **HTTPS Base URL（含路径前缀）、原始模型 ID**，再输入你自己的 Key。不要在聊天、截图或 Git 中提供 Key。手机上没有预置 Key，也不会从电脑自动搬运配置。
3. 在 **创作** 里选模型，输入提示词或添加参考图；一次可生成 1–4 项。**作品** 里可以预览、收藏、另存原文件、保存到相册和分享。
4. 系统语言和外观默认自动跟随，也可在 **设置** 单独选简体中文 / English、浅色 / 深色。

如果请求中断且供应商是否已执行不明，Iris 不会自动再发；手动重试可能再次计费。若只是下载或落盘失败，优先重试取图或保存。图片、会话、草稿在 App 私有目录，Key 在系统安全存储。**卸载或清除应用数据可能丢失作品与历史**，重要原图请先导出；作品导出不等于备份会话和配置。

## 开发与打包

工程使用 **Flutter 3.50.0 stable / Dart 3.14.0**（见 `.fvmrc`）。目标 Android 最低 API 24，iOS 工程最低 15。使用 FVM 时，可将以下 `flutter` 命令换成 `fvm flutter`。

```sh
flutter pub get
flutter gen-l10n
flutter analyze
flutter test
flutter run
flutter build apk --release
```

Android 使用 NDK `28.2.13676358`。自用构建默认复用这台电脑的 Android 调试签名；release 模式并不意味着使用了商店发布签名。想长期使用自有签名，可在首次正式安装前提供不入库的 `android/key.properties`，字段为 `storeFile`（绝对路径或相对 `android` 的路径）、`storePassword`、`keyAlias`、`keyPassword`。不要提交它或 keystore。**保管好首次安装使用的签名**：同一包名需同一签名才能覆盖更新而保留数据。Android 包名 `com.example.iris_mobile`，iOS `com.example.irisMobile`。

## 文档

- [功能与验收清单](FEATURES.md)：45 个编号，Web 行为基准 `acc28ec`。
- [开发规划](DEVELOPMENT_PLAN.md)：架构、任务状态和持久化约束。
- [验证记录](VALIDATION.md)：测试证据、模拟器复现命令及未覆盖的真机条件。
