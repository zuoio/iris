# AGENTS.md

本文档面向参与 Iris 项目的开发者与编码智能体。

## 项目概览

Iris 是一个本地优先的 AI 图像创作站：

- React + TypeScript 前端，Express + TypeScript 后端。
- 在页面内管理多个 OpenAI Images 兼容供应商，支持各自的 Base URL、API Key、启停状态与模型列表。
- 创作台支持文生图、参考图生图、模型选择、比例、分辨率与质量设置。
- 对话采用一问一答样式；生成结果自动进入本地作品库。
- 作品库支持收藏、搜索、排序、批量删除、详情查看与下载。
- 供应商、图片和参考图持久化在服务端 `data/`；对话历史保存在浏览器 localStorage。

关键原则：**API Key 只能存在于服务端，绝不返回浏览器。**

## 技术栈

| 层 | 技术 |
| --- | --- |
| 前端 | React 19、TypeScript、Vite、原生 CSS、Lucide 图标 |
| 后端 | Node.js、Express、Multer、Sharp |
| 图像接口 | OpenAI Images 兼容协议 |
| 存储 | 本地文件 + JSON 元数据 |

## 目录

```text
server/
  index.ts             路由、请求校验、静态资源
  config.ts            环境变量与首次初始化配置
  providerStore.ts     供应商配置、密钥、模型持久化
  store.ts             作品与参考图持久化
  upstream.ts          上游图像 API 请求与错误映射
shared/
  constants.ts         比例、分辨率、质量、尺寸计算
  types.ts             前后端共享类型（修改 API 契约时必须同步）
src/
  App.tsx              全局状态、生成流程、弹窗编排
  api.ts               前端请求封装
  components/          UI 组件
  lib/                 本地存储与格式化
  styles.css           主样式与设计系统
  provider.css         供应商设置与模型菜单样式
data/                  运行时数据，不提交 Git
```

## 常用命令

```bash
npm run dev        # Vite :5173 + Express :8790
npm run typecheck  # 前后端 TypeScript 检查，提交前必须通过
npm run build      # 类型检查 + 前端构建 + 服务端构建
npm start          # 运行生产构建
```

默认地址：前端 `http://127.0.0.1:5173`，后端 `http://127.0.0.1:8790`。

## 配置与数据

- 供应商通过前端「模型供应商」页面管理，写入 `data/providers.json`。
- `.env` 只在 `data/providers.json` 不存在时用于初始化第一个供应商，之后不再参与运行时配置。
- 前端不得读取、打印或回传完整 API Key。`GET /api/providers` 只允许返回 `hasApiKey` 和脱敏后的 `keyHint`。
- `data/`、`dist/`、`dist-server/`、`.env` 均不得提交 Git。
- `.agents/`、`.zcode/`、`skills-lock.json` 属于本地工具环境，已被忽略，不要修改或提交。
- 不要为了测试真实供应商而把真实 Key 写进源码、测试文件、日志或提交历史；使用本地 mock。

## 架构约定

### 供应商与生成

- 生成请求必须带 `providerId` 与 `model`。
- 服务端必须通过 `ProviderStore.findForGeneration()` 校验供应商存在、已启用且包含该模型。
- 每次生成都要把当时的 `providerId` 与 `providerName` 快照写入作品记录；对话消息也应保留 `providerName`，避免供应商改名或删除后历史信息丢失。
- 当前供应商协议只支持 OpenAI Images 兼容格式：
  - 文生图：`{Base URL}/images/generations`
  - 参考图：`{Base URL}/images/edits`，multipart 字段由 `OPENAI_IMAGE_EDIT_FIELD` 控制，默认 `image[]`
- 不要把供应商的 Base URL、API Key 或请求细节塞进前端配置响应。
- 连接测试和模型发现必须通过服务端 `POST /api/providers/probe` 请求 `{Base URL}/models`，不得让浏览器直连第三方接口；优先使用 new-api 返回的 `supported_endpoint_types` 中 `image-generation` 标记识别图像模型。
- 批量生成由前端对同一提示词扇出 1–4 个独立的 `/api/generate` 请求，结果聚合到同一条助手消息的 `items` 中，由一条 Iris 回复展示全部图片；不要假设服务端支持 `n` 参数。
- 旧版按图片拆分的批量消息在读取 localStorage 时会合并迁移为 `items` 结构；新增字段时仍需保持旧消息可渲染、可收藏、可删除。
- 批量结果使用固定显示高度、按图片真实宽高比计算宽度；不要用等宽裁切破坏图片比例。
- 生成计时必须以 `ChatResultItem.startedAt` 为准，不能用组件挂载时间，否则切换会话或刷新后会从零开始。
- 同一对话生成期间禁止提交新任务，但允许对失败结果逐项并行重试，不同对话之间仍可并行。用会话级任务计数拦截新提交，用单项 in-flight 集合防止同一结果重复重试；重试期间输入框仍需保持禁用。
- 进入页面时应恢复本地历史，但默认激活新的空草稿；空草稿不展示在「最近创作」中。
- 创作标题允许用户内联重命名；重命名不得修改 `updatedAt`，以免打乱历史顺序和时间显示。
- 长提示词只在消息气泡内折叠展示，展开状态属于本地 UI 状态，不写入会话数据。
- 用户消息的「重置」必须把该条提示词和参考图填入 Composer，参考图复用历史 `ImageReference`，不要重新上传；替换现有草稿时释放旧的 blob 预览 URL。
- 修改供应商数据结构时，要考虑旧 localStorage 对话与旧图片记录的兼容。
- 新增或修改模型选择时，必须同时更新：
  - `shared/types.ts`
  - `ProviderStore` / `GET /api/config`
  - `App.normalizeSettings`
  - Composer 模型菜单与生成请求体

### 尺寸

- 比例、分辨率和尺寸计算统一使用 `shared/constants.ts`。
- 尺寸必须保持 16 的倍数；4K 输出受 `3840 × 2160` 安全边界约束。
- 不要在组件或接口中另写一套尺寸换算规则。

### 前端

- 使用函数组件和显式类型；共享接口优先放在 `shared/types.ts`。
- 保持现有设计语言：暖纸色、黑色墨色、单一橙色强调、克制的动效。
- 复用现有 CSS 变量和组件，不要随意引入第二套设计系统或大型 UI 框架。
- 供应商菜单必须按供应商分组；模型选择必须同时匹配 `providerId` 和 `model`。
- 所有设置弹窗、确认弹窗需要支持 Escape、点击遮罩关闭（有未保存内容时先确认）和移动端布局。
- 用户可见文案使用中文；代码标识符使用英文。
- 保证键盘可用性：按钮有可访问名称，开关使用 `role="switch"`，表单控件有 label 或 `aria-label`。

## 开发规范

### TypeScript

- 保持 `strict` 类型检查通过，不为消除错误滥用 `any` 或非空断言。
- 新增 API 字段时，先更新共享类型，再改服务端和前端。
- 不要在前后端之间复制不一致的枚举值；比例、分辨率、质量统一从 `shared/constants.ts` 读取。
- 校验用户输入时以服务端为准，前端校验只负责改善体验。

### 注释

- 注释使用英文，用户界面文案使用中文。
- 注释解释“为什么”或隐含约束，不复述代码表面行为。
- 有副作用的公共函数、复杂尺寸换算、兼容逻辑和数据迁移需要简短注释。
- 避免无意义注释、逐行注释、残留代码和没有上下文的 `TODO`。
- `TODO` 必须写清触发条件或后续负责人，例如：`// TODO(provider-test): add a connectivity check once the gateway supports /models.`

### 错误处理

- 服务端统一抛 `AppError`，返回 `{ error: { code, message, detail? } }`。
- 用户可见错误用中文，技术细节放 `detail`，不要把堆栈或密钥返回给前端。
- 前端请求错误统一通过 `ClientApiError` 处理，同时提供界面状态和必要的 toast。
- 不要静默吞掉影响用户流程的错误；仅可忽略装饰性、非关键请求（例如作品计数刷新）。

### Git 提交

提交前必须：

```bash
git status --short
git diff --check
npm run typecheck
npm run build
```

提交规则：

- 默认分支为 `main`；未经要求不要 force push，也不要改写已推送的历史。
- 只暂存本次改动涉及的文件，使用明确的路径，例如：
  ```bash
  git add src/components/ProviderSettingsDialog.tsx src/provider.css
  git commit -m "feat(providers): add provider settings dialog"
  ```
- 当前工作区可能包含用户未提交的修改；不要用无差别的 `git add .` 把无关改动混入提交。
- 一个提交只解决一件事；不要混入格式化全仓库、依赖升级和功能改动。
- 提交信息使用 Conventional Commits，英文、祈使句、单行不超过 72 字符：
  - `feat(providers): add per-provider model selection`
  - `fix(composer): preserve provider when switching models`
  - `refactor(server): isolate provider validation`
  - `docs: document frontend provider setup`
  - `chore: update build script`
- 需要解释动机时在提交正文中说明，不要只重复标题。
- 不提交 `data/`、构建产物、日志、截图、测试临时文件或任何密钥。
- 除非用户明确要求，不要自动 commit 或 push。

### 验证

当前项目没有自动化测试套件，最低验收标准：

1. `npm run typecheck` 通过。
2. `npm run build` 通过。
3. 涉及生成链路时，用本地 mock 至少验证：
   - 文生图
   - 参考图生图
   - 多供应商模型分组与切换
   - 供应商新增、修改、删除、停用
   - API 鉴权失败与上游错误
4. 涉及界面改动时，至少检查桌面与 `390px` 移动端；重点检查：
   - 无横向溢出
   - 弹窗可滚动且底部操作可达
   - 加载、空状态、错误状态
   - Escape 和遮罩关闭
5. 真实供应商接口未配置时，不要声称真实 API 已通过测试；明确说明使用了 mock。

## 完成定义

一个变更完成前，应满足：

- 类型检查和构建通过。
- 用户主流程可用，空状态与失败状态均可理解。
- API Key 没有出现在前端响应、日志或提交中。
- 新增配置/数据有明确的持久化位置和迁移策略。
- 相关文档（`README.md`、本文件或 `.env.example`）同步更新。
- `git status` 中只包含本次预期改动的文件。
