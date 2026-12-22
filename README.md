# Iris · 图像工作室

<p align="center">
  <img src="apps/web/public/favicon.svg" width="108" height="108" alt="Iris Logo">
</p>

<p align="center">
  <strong>Iris</strong> —— 一个简单的图片生成客户端。
</p>

<p align="center">
  <img src="https://img.shields.io/badge/React-Web-087EA4?logo=react" alt="React">
  <img src="https://img.shields.io/badge/Express-Server-303030?logo=express" alt="Express">
  <img src="https://img.shields.io/badge/Flutter-Android-02569B?logo=flutter" alt="Flutter">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-E8562D" alt="MIT License"></a>
</p>

---

## ✨ 核心特性

- **对话式创作**：输入提示词生成画面，也可以添加最多 4 张参考图。同一条提示词可生成 1–4 张图片，结果汇集在同一条回复中。
- **多供应商与模型**：接入自选的 OpenAI Images 兼容服务，按供应商切换模型。可以拉取供应商的模型列表，也可以手动填写模型 ID。
- **画布控制**：自选画幅比例、1K / 2K / 4K 分辨率和质量；可用参数以供应商和模型实际支持为准。
- **本地作品库**：生成结果自动保存，可搜索、收藏、排序、批量删除或导出；也可以把已有作品用作下一次创作的参考图。
- **素材图库**：两端都能从人物、姿势、服饰中各选一张，配合提示词模板和画风预设创建可编辑草稿，也可添加自己的素材。等参考图就绪、核对提示词和图片编号后，再手动发送。
- **按供应商排队**：同一对话里可以继续提交下一条。每个供应商独立限流，同一供应商的模型共享每分钟请求额度；每张图单独请求，失败后可单独重试。
- **Web 工作室**：支持拖入和粘贴参考图、图片对比和裁剪。
- **Android 应用**：无需运行 Web 服务，直接连接自己的 HTTPS 供应商；离线也能整理已保存的作品，可将原图保存到相册或分享。

## 🛠️ 技术栈

| 应用 | 技术 | 存储 |
| --- | --- | --- |
| Web | React、TypeScript、Vite、Express、Sharp | 服务端 SQLite 与本地图片文件 |
| Android | Flutter、Dart、Riverpod、Dio、Drift | 应用私有文件、SQLite；API Key 存于系统安全存储 |

Web 与 Android 独立运行，**不会同步作品、会话、草稿、素材、模板、画风或供应商配置**。仓库保留 iOS 工程，尚未完成 iPhone 构建与验收。

## 🖼️ 界面截图

### Web 工作室

![Iris Web 工作室](docs/screenshots/web.png)

### Android 手机端

![Iris Android 创作台|700](docs/screenshots/mobile.png)

## 🚀 快速开始

从仓库根目录选择一个版本即可，无需安装另一端的工具链。Iris 不提供公共 API Key，请准备自己的图像供应商接口地址和所需凭据。

### Web

使用 Node.js 22（最低 22.13，与 CI 使用同一主版本）和 npm：

```bash
cd apps/web
npm ci
npm run dev
```

1. 打开 [http://127.0.0.1:5173](http://127.0.0.1:5173)，在「设置 → 供应商」中添加供应商。首次使用不需要创建 `.env`。
2. 填写供应商给出的 Base URL（例如 `https://example.com/v1`，不要附加 `/images/generations`）；如果服务需要鉴权，再填入 API Key。获取并选择图像模型，或手动填写模型 ID，然后保存。
3. 回到创作台，选中模型并输入提示词，或添加参考图后生成。

### Android

安装 [`.fvmrc`](apps/flutter/.fvmrc) 指定的 Flutter SDK，连接 Android 设备或启动模拟器。使用 FVM 时，将下列 `flutter` 替换为 `fvm flutter`。

```bash
cd apps/flutter
flutter pub get --enforce-lockfile
flutter run
```

在 App 内打开「设置 → 模型供应商」，添加 HTTPS Base URL 和 API Key，保存图像模型后即可在「创作」中生成。

## 🏗️ 构建与验证

**Web**：在 `apps/web` 运行 `npm test` 和 `npm run build`（包含 TypeScript 检查），然后运行 `npm start`，访问 [http://127.0.0.1:8790](http://127.0.0.1:8790)。手动部署时保留预置图库目录 `apps/web/resources/gallery/`。配置项、接口和部署说明见 [Web 文档](apps/web/README.md)。

**Android**：在 `apps/flutter` 运行 `flutter analyze` 和 `flutter test`。APK 构建、签名和覆盖更新见 [移动端文档](apps/flutter/README.md)；保留相同包名和签名，才能覆盖安装并保留设备数据。

[Iris CI](.github/workflows/ci.yml) 在推送到 `develop` 或 `main`、向 `main` 提交 PR 时运行以上两端的测试和检查，也支持手动触发。CI 不构建 APK，也不替代设备验收。

## 🔒 数据与隐私

**本地优先指的是存储，不是推理。** 生成时，提示词和选用的参考图会发送给你配置的供应商，生成可能产生费用。请求中断后，如果供应商已经收到请求，手动重新生成可能再次计费。

**预置图库需要联网取图。** 两端自带目录，缩略图和未缓存的预置原图从 Cloudflare R2 读取。打开图库或创建草稿不会触发生图。素材来源和许可见 [Web 第三方说明](apps/web/public/third-party-notices.txt) 和 [Android 第三方说明](apps/flutter/assets/gallery/notices.txt)。

- **Web**：浏览器通过 Iris 的 Express 服务请求供应商。对话、任务、作品元数据和供应商配置默认保存在 `apps/web/data/iris.sqlite`，图片文件保存在同一数据目录下；完整 API Key 不会由服务端回传浏览器。Web 服务默认只监听本机，不要将它直接暴露到公网。
- **Android**：手机直接请求 HTTPS 供应商。卸载或清除应用数据可能丢失本地作品和历史，重要原图请先导出。

<details>
<summary>从旧目录升级</summary>

- **Web**：先停掉旧服务并备份。将旧 `data/` 完整复制到 `apps/web/data/`，或在 `apps/web/.env` 中用 `DATA_DIR` 指向原目录的绝对路径。不要让两个服务同时写入同一个数据目录。首次启动会导入旧 JSON；然后用保存过旧对话的浏览器打开原访问地址（相同协议、主机和端口），自动把对话导入服务端。
- **Android**：把构建工作目录改为 `apps/flutter`。设备数据无需迁移；如果使用自定义签名，在 `apps/flutter/android/` 重新配置本地 `key.properties`，并检查 keystore 路径。

</details>

## 🌿 开发与发布

日常直接在 `develop` 开发。需要隔离或单独评审时，从 `develop` 创建 `feature/*` 临时分支，完成本地检查后通过 PR 合回 `develop`，确认合入且没有未推送工作后再清理。临时分支推送及面向 `develop` 的 PR 不自动运行 CI。

`main` 是稳定发布基线，不直接提交或推送。阶段性成果稳定后，从 `develop` 向 `main` 提 PR，等 **Web build** 和 **Flutter analysis and tests** 都通过后用 **Create a merge commit** 合并，不用 Squash 或 Rebase。保留两条长期分支。

- **更新日志**：只有用户明确要求推送时，AI 才执行推送流程。推送前先核对全部待推送改动，在根 [CHANGELOG.md](CHANGELOG.md) 的「未发布」下用中文按 Web、Flutter、仓库分组，合并重复条目。发布时只把本次交付内容移入对应版本，其他内容保留在「未发布」。
- **版本交付**：合并不等于发布。核对 `main` 的 CI 后，从实际构建并验收的 `main` 提交打 Tag。Web 和 Android 可独立发布（`web-vX.Y.Z`、`android-vX.Y.Z`），同提交、同版本且同步交付时可共用 `vX.Y.Z`。详细步骤见[分支管理规范](docs/branch-workflow.md)。

## 📂 仓库导航

| 路径 | 职责 |
| --- | --- |
| [`apps/web/src/`](apps/web/src/) | Web 创作台、供应商设置与作品库 |
| [`apps/web/server/`](apps/web/server/) · [`apps/web/shared/`](apps/web/shared/) | Express 路由、供应商接入、文件存储与共享类型 |
| [`apps/flutter/lib/`](apps/flutter/lib/) | Android 创作流程、作品库、供应商配置与本地存储 |
| [`apps/flutter/test/`](apps/flutter/test/) | 移动端的自动化测试 |

贡献前请阅读 [项目开发与验证规范](AGENTS.md)。请勿提交 API Key、运行时数据、`.env` 或 Android 签名材料。

## ⚖️ 开源协议

Iris 项目源码采用 [MIT License](LICENSE)。第三方依赖和字体保留各自的许可证，移动端字体授权见 [字体目录](apps/flutter/assets/type/)。
