# Iris · 图像工作室

Iris 有两个可独立运行和发布的图像创作应用。同一个 `main` 分支管理它们，不再按平台切换分支。

| 应用 | 目录 | 运行方式 |
| --- | --- | --- |
| Web | [apps/web](apps/web/README.md) | React + Express；Express 保存供应商 Key、代理生成请求并托管作品库。 |
| Flutter | [apps/flutter](apps/flutter/README.md) | Android 独立运行，直连用户配置的 HTTPS 供应商；保留 iOS 工程，尚未验收。 |

如果将来做独立 Windows 应用，先评估在现有 Flutter 工程中添加 Windows 目标，不另开长期平台分支。现阶段未添加桌面目标。

## 开发与验证

在仓库根目录选择应用。两个应用各有自己的锁文件和构建流程；GitHub Actions 分别检查 Web 构建和 Flutter 静态分析、测试。

**Web**（建议 Node.js 22）：

```sh
cd apps/web
npm ci
npm run dev
```

开发页面是 `http://127.0.0.1:5173`；`npm run build` 后，在同一目录运行 `npm start`，默认地址是 `http://127.0.0.1:8790`。现有部署只需把安装、构建和启动的工作目录改为 `apps/web`。

**Flutter**（SDK 版本见 `apps/flutter/.fvmrc`）：

```sh
cd apps/flutter
flutter pub get --enforce-lockfile
flutter analyze
flutter test
flutter run
```

Android APK 打包、签名和更新说明见 [Flutter README](apps/flutter/README.md)。不要更换已安装应用的包名或签名；保留原签名才能覆盖更新并保留手机上的数据。

## 从旧目录切换

- **Web 运行时数据不随 Git 迁移。** 停止旧服务并备份数据后，选择将旧 `data/` 完整复制到 `apps/web/data/`，或在新的 `apps/web/.env` 里把 `DATA_DIR` 指向原数据目录的绝对路径。不要同时运行两个写入同一数据目录的服务。仍需保留的 `.env` 设置可在新目录本地重新配置；如果旧值是相对路径，要以新目录为基准检查。浏览器会话仍由原浏览器及原访问源（协议、主机、端口一致）管理。
- **Flutter 源码换目录，不迁移设备数据。** 保留原有签名材料；自定义签名如用 `android/key.properties`，请在新工程的 `apps/flutter/android/` 本地配置，并重新检查其中的 keystore 路径。不要把密钥、签名材料、作品或 `.env` 提交到 Git。
- Web 的 `feature/image2prompt` 和 Flutter 的 `codex/mobile-personal` 已分别包含在迁移前的应用历史中；它们的分支头也单独备份了，不需要重复合入。

### 迁移前的回退点

| 远端分支 | 保留的状态 |
| --- | --- |
| `codex/backup/pre-monorepo-web` | 合并前的独立 Web，含未推送的本地提交 |
| `codex/backup/pre-monorepo-mobile` | 合并前的独立 Flutter，含本地提交及锁文件更新 |
| `codex/backup/pre-monorepo-image2prompt` | 原 Web 功能分支 |
| `codex/backup/pre-monorepo-mobile-personal` | 原 Flutter 个人版功能分支 |

需要暂时恢复旧布局时，从相应备份分支另行检出并运行，不要重置或强推共享 `main`。原远端 `mobile` 分支也保留为原始历史。本次没有移动旧工作目录里的数据或签名。
