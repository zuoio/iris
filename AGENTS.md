# AGENTS.md — Iris 开发指南

Iris 是一个本地优先的图像创作单仓库。**本地优先是指数据存储，不是本地推理**：生成时会把提示词和所选参考图发给用户配置的供应商，可能产生费用。Web 和 Flutter 可独立开发、运行和发布，不同步会话、作品或供应商配置。

| 应用 | 入口与工具链 | 数据与凭据 |
| --- | --- | --- |
| [Web](apps/web/README.md) · `apps/web/` | React / TypeScript / Vite；Express / Sharp / `node:sqlite`；Node.js 22（最低 22.13） | Express 代理供应商请求。会话、任务、供应商和媒体元数据在服务端 SQLite，图片单独存文件；新 Key 可由表单提交给 Express，但已保存的完整 Key 只在服务端持久化和使用，不回传浏览器。 |
| [移动端](apps/flutter/README.md) · `apps/flutter/` | Flutter / Dart，SDK 以 [`.fvmrc`](apps/flutter/.fvmrc) 为准；Riverpod、GoRouter、Drift | App 直接请求 HTTPS 供应商，不需要 Web 服务。SQLite 和媒体位于 App 私有目录；完整 Key 只存系统安全存储。Android 是已验证的交付目标；保留 iOS 工程，不代表已完成 iPhone 验收。 |

## 开发与验证命令

命令在表中指定的目录运行；使用 FVM 时把 `flutter` 换成 `fvm flutter`。依赖安装使用仓库锁文件，不顺手升级 SDK 或依赖。

| 目录 | 安装依赖 | 启动 | 验证 |
| --- | --- | --- | --- |
| `apps/web/` | `npm ci` | `npm run dev`（Vite `127.0.0.1:5173`，Express `127.0.0.1:8790`）；生产构建后 `npm start` | `npm test`、`npm run typecheck`、`npm run build`（包含类型检查） |
| `apps/flutter/` | `flutter pub get --enforce-lockfile` | `flutter run` | `flutter analyze`、`flutter test`；只格式化涉及的 Dart 文件：`dart format <文件>`（FVM：`fvm dart format <文件>`） |

[Iris CI](.github/workflows/ci.yml) 分别跑 Web 集成测试和构建，以及 Flutter 分析和测试。只改一端时先跑该端检查；同时改两端行为时两端都跑。Flutter CI 不构建 APK，也不替代设备验收。

## 两端共同约束

- **模型身份是 `providerId` + 原始 `model` ID**，不要按展示名或只按模型 ID 匹配。菜单按供应商分组，停用项不可选。会话和作品保留生成时的供应商/模型信息；改名、停用或删除后，不能靠现有供应商列表来还原历史。
- **一批 1–4 张，每张独立请求，上屏时聚合成一条回复**。纯文本走 `{Base URL}/images/generations`（JSON），有参考图走 `/images/edits`（multipart，默认 `image[]`；Web 由 `OPENAI_IMAGE_EDIT_FIELD` 控制，Flutter 使用批次里的字段快照）；不发送 `n`，`quality=auto` 时省略 `quality`。`/models` 只能验证目录可读，不保证具备生图权限；保留手输模型 ID 的路径。参考图最多 4 张，每张 ≤ 20 MiB。
- **不自动重发可能已到达上游的生图 POST**。重试必须针对单项，不得重跑整批；排队不显示生成耗时，计时用实际派发写入的 `startedAt`，不能用组件挂载时间。下载、落盘与重新生成是不同操作，不应把本地故障变成另一次付费请求。
- **尺寸只从现有换算入口取值**：Web [`shared/constants.ts`](apps/web/shared/constants.ts) 的 `computeSize`；Flutter [`studio/dimensions.dart`](apps/flutter/lib/studio/dimensions.dart) 的 `studioSize`。固定比例下，1K、2K、4K 的长边分别固定为 1024、2048、4096 像素，短边按比例取最接近的 16 的倍数。改固定尺寸规则时核对两端及 Flutter 的 [`web_sizes.json`](apps/flutter/test/studio/web_sizes.json) 快照。Web 的 `size=auto` 是独立选项，不假定 Flutter 也支持；有结果后以实际像素为准，批量预览不得拉伸或等宽裁切原图。
- 沿用暖纸色、墨色与橙色强调，不为局部 UI 引入新设计系统。重命名不刷新对话排序时间；提示词展开属于展示状态。「重置」应复用已有参考图，不能悄悄上传或发起生成。用户可见错误应说明下一步；技术详情须脱敏，禁止输出 Key、鉴权头、带签名的下载链接或私有媒体路径。测试只用合成图片和假 Key。
- **两端都允许在同一会话继续编辑和提交**。生图按供应商独立排队，同一供应商的模型共享滚动 60 秒 RPM。额度不足时按提交顺序等待，不阻塞其他供应商；响应结束不提前返还额度。单项重试要防重，实际派发才计次。
- **图库只创建可编辑草稿**。人物、姿势、服饰每类最多选一张，按此顺序给已选图片连续编号，保留视角和图型。参考图未就绪时禁止提交，失败可单张重试或移除；只有用户手动发送才请求生图。删除本机素材不能破坏已有引用。预置目录随端分发，图片从 R2 读取；保留来源、许可和原图校验，不把上传凭据写入目录或快照。

## Web：服务端为准

| 改动 | 首先查阅（相对于 `apps/web/`） |
| --- | --- |
| 浏览器状态、提交、轮询与旧历史 | `src/App.tsx`、`src/api.ts`、`src/lib/useStudio.ts`、`src/lib/storage.ts` |
| 路由、类型与选项 | `shared/types.ts`、`shared/constants.ts`、`server/index.ts` |
| 供应商与上游 | `server/providerStore.ts`、`server/providerProbe.ts`、`server/upstream.ts` |
| 素材图库、提示词模板与画风 | `src/components/MaterialGallery.tsx`、`src/components/SettingsDialog.tsx`、`shared/gallery.ts`、`server/galleryCatalog.ts`、`server/galleryStore.ts`；部署时保留 `resources/gallery/` |
| 队列、迁移与媒体 | `server/studioStore.ts`、`server/generationWorker.ts`、`server/database.ts`、`server/legacyHistory.ts`、`server/store.ts` |

- `/api/generate` 每批提交一次并返回 `202`，不是同步取图，也不是浏览器扇出。`StudioStore` 按 `sessionId` + `submissionId` 幂等入队；网络结果不明时，客户端再次提交**原内容**复用 ID。`useStudio` 按 `revision` 拉取 `/api/studio`。进入创作台默认使用空草稿，不在历史里创建空会话。
- `GenerationWorker` 派发前重新校验供应商、原始模型和参考图。每个供应商独立计算过去 60 秒的派发次数（RPM）；每张和每次实际派发的重试各计一次，模型探测不计。领取任务、写入 `startedAt` 和记 RPM 要保持原子性。服务重启会恢复排队项，已派发但结果不明的项转为失败，不能自动重发；删除对话不取消后台任务，迟到作品仍可入库。
- 默认数据目录 `apps/web/data/`，`DATA_DIR` 可覆盖。`iris.sqlite` 持久化会话等业务数据，浏览器 localStorage 只保留界面设置和兼容读取的旧历史，不再是会话真源。旧 JSON（`providers.json`、`images.json`、`references.json`）和原浏览器同源历史要可重复导入，不覆盖新数据或复活已删除会话；迁移前停服务并备份整个数据目录。同一目录只允许一个服务实例；`IrisDatabase.transaction()` 的回调必须同步。`.env` 中供应商种子只用于首次初始化，不能覆盖已保存的供应商。
- 探测统一走服务端 `POST /api/providers/probe`，由服务端请求 `/models`；保留 new-api 的 `supported_endpoint_types` / `image-generation` 识别。`GET /api/config` 不暴露供应商凭据或连接细节；管理接口可返回编辑所需的 Base URL，但已保存 Key 只返回 `hasApiKey` 和可选脱敏 `keyHint`。Web 默认仅监听本机、没有访问控制，不要直接暴露到公网。
- 改 API 先改 `shared/types.ts`，再同步路由校验和 `src/api.ts`；模型选择另核对 `ProviderStore`、`GET /api/config`、`normalizeSettings`、Composer 与提交体。保持 TypeScript strict，不用 `any` 或非空断言绕过校验。服务端用 `AppError` 输出 `{ error: { code, message, detail? } }`，浏览器用 `ClientApiError` 和中文反馈；服务端校验是准绳。
- UI 复用 `src/styles.css`、`src/provider.css` 的变量与组件。对话框验证 Escape、遮罩关闭及未保存确认，控件提供键盘操作、label 或可访问名称，开关用 `role="switch"`。替换或移除本地参考图以及组件卸载时释放不再使用的 blob URL。

## Flutter：设备端负责请求和恢复

| 改动 | 首先查阅（相对于 `apps/flutter/`） |
| --- | --- |
| 启动、导航、主题与偏好 | `lib/main.dart`、`lib/core/runtime.dart`、`lib/core/theme.dart`、`lib/core/preferences.dart` |
| 草稿、选图、生成和逐项重试 | `lib/studio/` 的 `page.dart`、`controller.dart`、`coordinator.dart`（`controller.dart` 的 `part`）、`dimensions.dart` |
| 供应商、Key、目录与传输 | `lib/providers/providers.dart` 及同目录 `configuration.dart`、`images.dart`、`diagnostics.dart` |
| 素材图库与草稿准备 | `lib/gallery/`、`lib/studio/gallery_draft.dart`、`assets/gallery/`；按移动端 README 用 `tool/export_gallery.mjs` 刷新快照，常规构建不依赖 Web |
| SQLite、私有媒体、导出 | `lib/core/store.dart`、`lib/core/media_limits.dart`、`lib/library/library.dart`、`lib/library/media_files.dart`；系统操作走 `iris/media`（Android `MainActivity.kt`、iOS `MediaChannel.swift`） |

- **先落盘，后发送。** `StudioController` 在事务中写会话、批次和各结果项，再放入本进程队列；派发前复核 RPM，在同一次 `store.batch()` 中写入 `sending`、`attemptId`、`startedAt` 和供应商派发记录。派发后不等响应就可调度下一项。两个工作槽只限制重试下载和重试保存，不限制生图，也不占生图额度。重试用批次快照，校验供应商仍启用、模型仍存在、Base URL 没有换掉；不要静默换供应商或端点。
- **启动是对账，不是重发。** `IrisRuntime` 先清理未使用的凭据，再调用 `MediaLibrary.recover()`，最后初始化 Studio。进程重启后，未派发的 `queued` 变 `notSent`；已发但结果未知变 `uncertain`。优先恢复已入库的作品、写入日志或完整暂存文件。`retryDownload` 只做 GET、`retrySave` 只做本地保存；重新生成 `uncertain` / `resultLost` 前明确确认可能重复计费。删除会话可以丢弃未派发项，不能抹掉在途结果，迟到的成功仍可保存到作品库。
- **保护草稿归属和媒体所有权。** 新创作恢复自己的草稿，历史草稿按会话保存；空草稿不进历史。调用系统选图前记录草稿 owner 和 token，`retrieveLostData()` 返回后只附到仍匹配的草稿；否则进入待恢复区，不能覆盖当前输入。`IrisStore.batch()` 串行写入，提交成功后更新内存缓存和通知 UI；改存储字段要考虑已安装版本的旧记录，涉及 schema 时补迁移与重开测试。
- **区分原图、暂存和缓存。** `IrisRuntime` 使用应用支持目录下的 `iris/`；`MediaLibrary` 管理私有相对路径与文件校验，以结果项 ID 保存原图。完整结果先原子写到 staging，记录 `mediaWrites` 后移入原图目录，再提交作品元数据。回收时保留仍被草稿、历史、作品、写入日志或临时选图引用的文件；清缓存只清可重建内容，导出/分享使用原图而非缩略图。大小和像素限制统一用 `MediaLimits`；不要绕过路径、文件格式或解码校验。
- **Key 和下载 URL 走不同通道。** SQLite 只记录凭据引用，不存 Key；用 `ProviderVault` 和已有的轮换/清理日志，不要硬编码默认 Key。移动端新增供应商或换 origin（协议、域名、端口）时必须提供 Key，只允许同源沿用。生产仅 HTTPS；`allowLoopbackHttp` 仅给非 release 的回环 mock 使用，不关闭 TLS 校验。带凭据的 `/models` 和生图请求不跟随重定向；结果下载独立请求，不携带鉴权和 Cookie。签名下载 URL 和限长、脱敏后的诊断仅留内存，业务记录只持久化错误码。
- UI 沿用 `irisTheme`、现有 `material_ui` 组件和 GoRouter 返回路径。新增或改动文案要覆盖简体中文和英文；按模块沿用 `Strings` 或现有 `tr(...)` / 错误映射。改 ARB 时同步更新 `lib/l10n/app_zh.arb` 和 `app_en.arb`，跑 `flutter gen-l10n`，检查受 Git 跟踪的 `strings*.dart` 是否有预期变化，不手改生成文件。

## 按改动补验收

- **Web 生成、数据或供应商**：先复用 `apps/web/tests/web.test.mjs` 的临时数据目录和本地上游 mock。按改动补文生图、参考图、鉴权/上游错误、供应商增改删停、多供应商模型切换、重复提交、RPM 隔离、重启和旧数据导入等回归。Web 界面至少检查桌面与 `390px`，覆盖空/加载/失败状态、键盘与弹窗关闭、底部操作可达和无横向溢出。
- **Flutter 逻辑和界面**：在 `test/{core,studio,providers,library,gallery}/` 就近补单元/组件测试；网络用回环 mock，存储用 `IrisStore.memory()` 或临时 SQLite，凭据可注入测试 `ProviderVault`。窄屏检查 `390` 逻辑像素（改结果卡也查 `320`），覆盖中英、浅/深色、键盘弹起、系统返回、取消操作。改任务或文件链路时测进程中断、迟到结果、失败后重试和原图保留。
- **Flutter 设备、原生插件或打包**：在专用模拟器上跑 `flutter test -d <设备ID> integration_test/mobile_flow_test.dart`。进程中断、系统选图/分享/相册/导出的脚本和限制见 [移动端验证记录](apps/flutter/VALIDATION.md)；不要对个人安装执行清数据、强制停止或会写相册的夹具。发布时在 `apps/flutter` 用 `flutter build apk --release`（FVM：`fvm flutter build apk --release`），核对实际 APK 版本、签名和启动；覆盖更新须保持包名和签名一致，`versionCode` 不得回退。不要把 debug 签名的侧载包当成商店包，也不要把 mock 或模拟器结果写成真实供应商或真机已验证。
- **图库与队列**：改图库时验证缺选素材、视角与编号、模板和画风、原图准备失败与删除后引用；改调度时验证同会话连续提交、同供应商跨模型共享额度、不同供应商互不阻塞和重启恢复。

## Git、文档与交付

- **授权边界**：除非用户明确要求，不自动提交、推送、开 PR、合并、打 Tag 或发布。用户要求推送时，默认授权一并提交必要的日志更新，不包含合并或发布。不得强推或改写共享历史。
- **日常开发**：长期保留 `develop` 和 `main`。日常直接在 `develop` 开发、提交，无需每个任务建分支或开 PR。需要隔离实验、并行开发或单独评审时，才从最新 `origin/develop` 切 `feature/*` 临时分支，本地检查后通过 PR 合回 `develop`，核对合入后的 CI，确认没有未推送工作再清理临时分支。详见[分支管理规范](docs/branch-workflow.md)。
- **稳定分支**：不直接在 `main` 提交或向其推送。阶段性成果通过 `develop` → `main` PR，检查完整差异。所有 PR 仅用 **Create a merge commit**，不用 Squash 或 Rebase。紧急修复如需从 `main` 切 `hotfix/*` 临时分支，也须经同样的 PR 和检查，合入 `main` 后通过 `main` → `develop` PR 同步历史和修复，保留两条长期分支。
- **CI**：推送到 `develop`、`main` 或向 `main` 提 PR 会触发 [Iris CI](.github/workflows/ci.yml)，也可手动运行。临时分支推送和目标为 `develop` 的 PR 不自动触发。合入 `main` 前确认最新 PR 的 `Web build` 和 `Flutter analysis and tests` 均通过；未运行不算通过。合并后核对 `main` 的 CI，失败则暂停发布。

### 用户明确要求推送时

1. **先维护根 [CHANGELOG.md](CHANGELOG.md)，再提交并推送**。先读「未发布」和近期版本，缺少根日志时按下述结构创建。核对目标远端分支、全部待推送提交及本次拟提交的差异，不只看工作区或最后一次提交。若提交已完成，必要时在授权范围内另补日志提交，不改写历史。若用户限制文件或只允许推送已有提交，无法纳入必要的日志更新时先停下确认。仅本地编辑或提交不自动触发此步骤。
2. 在 `## 未发布` 下只保留有内容的组，用中文按 `### Web`、`### Flutter`、`### 仓库` 分组，简述实际变化、影响和必要的升级操作。跨端行为分别写到受影响端，共用流程只记一次。对照已有条目合并同类项，修正或移除已撤销的描述，不照抄提交列表；重复推送、回合并或没有新变化时不凑条目。
3. 核对日志与推送范围一致，保留其他未发布内容和历史版本。需要更新时将根日志纳入本次推送，不用端内旧日志替代。不要因普通推送自行定版本、打 Tag 或发布。

### 发布

- 发布准备时直接在 `develop` 上核对各端上次 Tag 和本次交付范围，在「未发布」下方按新到旧整理 `## <Tag>（YYYY-MM-DD）`。将已确定交付的条目按分组**移入**对应版本，核对实际发布日期，保留「未发布」标题及未交付内容。单端发布不带走另一端条目，仓库项只归档一次。
- 从 `main` 上通过检查的提交构建并验收，记录实际 SHA；只给对应提交打 Tag。Web 用 `web-vX.Y.Z`，Android 用 `android-vX.Y.Z`；同版本、同提交且同步交付时可共用 `vX.Y.Z` 和一份 Release。按端发布只区分交付物，不会筛选 PR 的差异。发布说明取自对应版本日志。

### 交付检查

- 保留用户在工作区的修改；只暂存任务涉及文件。交付前看 `git status --short`、`git diff --check` 和 `git diff --cached --check`，说明跑过与没跑的检查。提交用英文 Conventional Commits，单行不超过 72 字符。注释用英文解释事务、迁移、兼容或非显然的约束；不要静默吞掉影响用户流程的错误。
- 不提交运行数据、真实凭据、`.env`、Android keystore / `key.properties`、构建产物、测试日志或机器本地工具文件（如 `.agents/`、`.zcode/`、`skills-lock.json`）。有用户可见流程、配置或接口变化，同步对应端 README 或 `.env.example`；有移动端验收证据再更新 `FEATURES.md` / `VALIDATION.md`，不要把历史验证当作当前结果。
