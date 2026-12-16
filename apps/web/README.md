# Iris · 图像工作室

一个本地优先的 AI 图像创作站。使用 React + TypeScript 构建界面，通过 Express 在服务端安全接入图像 API。

现在可以在前端直接管理多个模型供应商：为每个供应商单独配置 Base URL、API Key、启停状态与模型列表，然后在创作台的模型选择器中跨供应商切换。

支持文生图、参考图生图、比例 / 分辨率 / 模型 / 质量设置，以及完整的本地作品库管理。API Key 只在服务端保存和使用，不会进入浏览器代码或前端 API 响应。

## 功能

近期变化见 [Web 更新记录](CHANGELOG.md)。

- **多供应商管理**：前端新增、编辑、删除和停用供应商；每个供应商拥有独立的 Base URL、API Key、每分钟请求数（RPM）与模型列表。
- **连接测试与模型发现**：在供应商设置中直接测试地址和 Key，并通过 `/v1/models` 拉取可用模型。针对 new-api 会优先识别 `supported_endpoint_types` 中带 `image-generation` 的图像模型，勾选后即可添加。
- **模型选择**：创作台的模型菜单按供应商分组，可随时切换模型；作品会记录生成时使用的供应商与模型。
- **素材图库与创作设置**：浏览人物、姿势、服饰及自传素材，用当前模板和选定画风生成可编辑的参考图草稿。供应商、提示词模板和画风预设在同一「设置」弹窗管理。详见[素材图库与创作设置](#素材图库与创作设置)。
- **文生图**：输入提示词，以一问一答的方式生成图片。
- **批量生成**：同一条提示词可一次生成 1–4 张画面，所有结果聚合在同一条 Iris 回复中，并以圆角卡片展示：图片在左、操作按钮在右，比例与尺寸叠放在图片左下角；每张结果都可以选择参考图、同批图片或本地图片进行对比，比例不一致时可先裁剪；同一对话可以连续提交，不必等待上一条生成完成。
- **图片对比**：支持左右、前后、横向分割和纵向分割四种模式；左右模式同步缩放与平移，前后模式按住按钮查看底图，分割模式可拖动分割线。
- **参考图生图**：最多 4 张参考图（PNG / JPG / WebP / GIF，单张 ≤ 20MB），支持点击上传、拖拽上传与剪贴板粘贴；也可以把已生成的作品直接「用作参考图」。
- **画布控制**：7 种固定比例（1:1、4:3、3:2、16:9、9:16、2:3、3:4）外加「自动」尺寸，1K / 2K / 4K 三档输出，自动计算最终像素尺寸；自动尺寸会请求 `size=auto`，由模型决定比例；另可选质量档位。
- **作品管理**：本地持久化、瀑布流作品库、收藏、提示词搜索、最新/最早排序、批量删除、作品详情、页面内原图预览（10%–500% 缩放，支持滚轮缩放、左键拖拽平移和预设比例菜单）、下载。
- **对话记录**：最近创作保存在服务端 SQLite；进入页面默认打开新的空创作，历史标题可内联重命名，长提示词可折叠查看；每条用户提示词支持复制，或把提示词与参考图重置回输入框再次发送。作品文件、参考图与供应商配置保存在服务端。
- **后台任务**：请求提交成功后，由服务端排队并执行；关闭页面不影响任务。右上角可查看排队中、生成中的任务，点击可跳回对话。
- **接口兼容**：兼容 OpenAI Images 风格的图像接口，支持 `b64_json` 与 `url` 两种返回格式；参考图编辑按 `multipart/form-data` 的 `image[]` 字段提交。
- **响应式界面**：桌面、平板、手机分别优化布局。

## 技术栈

| 层 | 技术 |
| --- | --- |
| 前端 | React 19、TypeScript、Vite、原生 CSS、Lucide 图标、自托管 Manrope / Noto Sans SC / Noto Serif SC 字体 |
| 后端 | Node.js、Express、Multer、Sharp |
| 存储 | SQLite（Node.js 内置）+ 本地图片文件 |
| 图像处理 | Sharp 生成 WebP 缩略图，原图保持原始格式 |

## 快速开始

环境要求：Node.js **22.13+**，npm 10+。

```bash
cd apps/web
npm ci
npm run dev
```

打开 [http://127.0.0.1:5173](http://127.0.0.1:5173)。

首次使用时还没有供应商：

1. 打开侧边栏底部的「尚未配置模型服务」，或右上角的设置按钮；
2. 点击「添加供应商」；
3. 在「连接设置」填写供应商名称、Base URL（例如 `https://api.openai.com/v1`）与 API Key；编辑已有供应商时，API Key 留空会保留已保存的值；
4. 「测试连接」可检查模型目录是否可访问。在「模型列表」中点击「获取模型」从供应商的 `/v1/models` 选取模型，或直接输入模型 ID 并添加；
5. 如需调整超时或 RPM，在模型列表下方的「高级设置」修改。保存后即可回到创作台选择模型并生成。

`.env` 不是必需项。API Key 可以直接在界面中配置。

## 使用环境变量初始化供应商（可选）

旧版本使用的 `.env` 配置仍然兼容。只有 SQLite 第一次初始化、且没有旧版 `providers.json` 时，服务端才会用以下环境变量创建第一个供应商；之后请统一在界面中管理。

```dotenv
OPENAI_API_KEY=sk-...
OPENAI_BASE_URL=https://api.openai.com/v1
OPENAI_PROVIDER_NAME=OpenAI
IMAGE_MODELS=gpt-image-2,gpt-image-2.5-flare
```

管理多供应商时推荐直接在页面中操作，不需要再修改 `.env`。

## 生产运行

```bash
npm run build
npm start
```

打开 [http://127.0.0.1:8790](http://127.0.0.1:8790)。生产模式下 Express 直接托管 `dist/` 静态文件与 API。

### 使用 GitHub Release 的预构建包

解压 `iris-web-<版本号>.zip`，在解压后的目录中安装锁定的生产依赖，直接启动（不需要重新构建）：

```bash
npm ci --omit=dev
npm start
```

升级前先停止旧服务，备份整个旧数据目录。需要沿用数据时，将 `DATA_DIR` 指向备份后要继续使用的数据目录（建议使用绝对路径），并保留所需的 `.env` 配置。同一数据目录不能同时由两个服务进程使用。默认仅监听本机，不要直接将服务暴露到公网。

常用检查：

```bash
npm run typecheck
npm test            # 使用本地模拟供应商验证 Web API 和后台队列
```

## 环境变量

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `OPENAI_API_KEY` | — | 可选，仅用于首次初始化供应商；之后由界面管理 |
| `OPENAI_BASE_URL` | `https://api.openai.com/v1` | 首次初始化供应商的 Base URL，需包含 `/v1` |
| `OPENAI_PROVIDER_NAME` | `OpenAI` / `默认图像服务` | 首次初始化时显示的供应商名称 |
| `IMAGE_MODELS` | 内置三个 GPT Image 模型 | 首次初始化供应商的模型列表，逗号分隔 |
| `DEFAULT_IMAGE_MODEL` | 列表第一项 | 首次初始化与默认选中模型 |
| `DEFAULT_IMAGE_RATIO` | `1:1` | 默认比例，可选 `auto` 或固定比例 |
| `DEFAULT_IMAGE_RESOLUTION` | `1k` | 默认分辨率：`1k` / `2k` / `4k` |
| `DEFAULT_IMAGE_QUALITY` | `auto` | 默认质量：`auto` / `low` / `medium` / `high` |
| `OPENAI_IMAGE_EDIT_FIELD` | `image[]` | 参考图编辑接口的 multipart 文件字段名；兼容网关可调整 |
| `PORT` | `8790` | 后端端口 |
| `HOST` | `127.0.0.1` | 后端监听地址；局域网/容器部署时可设为 `0.0.0.0` |
| `DATA_DIR` | `./data` | 供应商、作品、参考图与缩略图存储目录 |
| `GALLERY_INDEX_PATH` | — | 预置素材的只读 SQLite 索引路径（无需 R2 写入密钥） |
| `GALLERY_METADATA_DIR` | — | 与索引匹配的原图库中文元数据目录 |
| `API_TIMEOUT_MS` | `300000` | 未单独设置的供应商使用此超时（毫秒），最长 15 分钟 |

### 素材图库与创作设置

- 在侧边栏打开「素材图库」，在「人物」「姿势」「服饰」之间切换，每类最多选一张；选择「我的素材」只看当前类别的本机上传。人物可按分区、发长及发型筛选；姿势可按体系、分类及视角筛选（默认正面）；服饰可按来源、分类、标签及视角筛选。列表每页最多 35 项。多视角素材归为一组，可用缩略图切换正面、俯视等实际存在的视角。列表封面按卡片比例填满，原图不裁切。点击素材图片会打开与作品库共用的原图预览器；右侧可查看素材信息、切换视角并选择素材。姿势可在「白模」和「深度」间切换，所选图型与视角会原样带进创作。点击页签旁的「上传素材」打开弹窗，可把自己的图片上传到当前类别（单张最多 20 MiB），名称与描述可选，图片和记录保存在本机。上传后可编辑名称和描述，不能换图；删除只从图库移除素材，不影响已使用的参考图。选择画风后点「下一步」，Iris 会先打开带提示词的创作草稿，再在后台按人物、姿势、服饰的顺序准备参考图。就绪前不能提交，失败的单张图片可以重试或移除。可以继续修改提示词和参考图，只有在创作页手动提交时才会向已配置的供应商发送。
- 「设置」集中管理供应商、提示词模板和画风预设。`person`、`pose`、`costume` 支持 `name`、`description`、`image`（例如「图2」）和适合嵌入句子的 `instruction`；画风支持 `name`、`description` 和 `instruction`。例如 `服装：…（${costume.instruction}）`、`风格：${style.instruction}。`，也可写成 `$costume.instruction`。未选择的字段为空；如果模板没引用画风，已选画风会附加在末尾。自定义模板仍可用 `${recipe.faceless}`（仅同时选姿势和服饰、未选人物时填入无脸展示说明）。内置「按参考图创作」和新建模板使用三张参考图的写实文案；少选素材时，需在创作台调整固定的数量和说明。升级会更新未修改的内置模板，并将旧 `.line` 占位符转换成可编辑文案；已保存的 `${recipe.intro}` 会改为固定开场「请根据提供的 3 张参考图，生成一张完整的真实人物照片：」。
- 预置图库可选。把 `ai-pose-upload` 生成的 `pose-gallery.sqlite` 路径填入 `GALLERY_INDEX_PATH`，把原图库 `data/` 目录路径填入 `GALLERY_METADATA_DIR`（部署只需 `portrait-zh.json`、`pose-zh.json`、`costume-zh.json`、`costume-shisei-zh.json`）。两者都配置后重启 Web 服务。未配置或索引不可用时，自有素材和设置仍可用。
- 预置目录只列出索引中实际存在的 R2 素材，不抓取只在原站提供的外链；所有已索引并匹配元数据的素材直接展示，不额外隐藏原图库分类。缩略图和大图预览直接从索引配置的 HTTPS 入口读取；进入创作台后服务端在后台下载所选原图、校验哈希并保存为本地参考图。参考图可重复使用，不依赖 R2 随后仍可用。换域名时，在上传项目更新索引中的读取 Base URL，并重启 Iris Web 重新加载目录，不必重传图片。

### 供应商与模型规则

- 当前版本的供应商类型统一为 **OpenAI Images Compatible**：生成请求发往 `{Base URL}/images/generations`，带参考图时发往 `{Base URL}/images/edits`。
- 尺寸参数遵循 OpenAI Images 协议：固定比例发送服务端换算后的 `WIDTHxHEIGHT`，选择「自动」时发送 `size=auto`。
- Base URL 应填写到 `/v1` 为止，不要包含 `/images/...` 或 `/models`。
- 「测试连接」和「获取模型」会由服务端携带 API Key 请求 `{Base URL}/models`，密钥不会经过浏览器直连供应商。
- 针对常见的 [new-api](https://github.com/QuantumNous/new-api) 部署，系统会读取返回模型中的 `supported_endpoint_types`，把带 `image-generation` 的模型标记为图像模型并优先展示。没有该字段的兼容供应商会回退到模型 ID 特征判断。
- 如果供应商不支持 `/v1/models`，连接测试会提示接口不存在，但仍可关闭模型列表后手动填写模型 ID 并保存。
- 每个供应商最多 30 个模型；供应商名称不能重复。
- API Key 可留空，适用于不需要鉴权的本地图像服务。需要鉴权的服务必须填写。
- 未启用的供应商不会出现在创作台的模型菜单中。
- 模型展示名称由服务端根据模型 ID 自动生成；实际请求始终使用填写的原始模型 ID。

### 尺寸计算

比例 × 分辨率会在服务端换算为具体的 `WIDTHxHEIGHT`：

- 所有边长都会对齐到 **16 的倍数**；
- 1K / 2K 以长边为上限；
- 4K 限制在 **3840 × 2160** 的安全边界内（竖图自动翻转）；
- 例如：4:3 + 4K = `2880 × 2160`，9:16 + 4K = `2160 × 3840`；
- 比例为「自动」时发送 `size=auto`，不套用上述换算，最终尺寸由模型决定；分辨率选项暂不生效。该能力依赖所选模型支持自动尺寸。

最终尺寸会显示在画布设置中，生成完成后以图片实际像素为准。

## 数据与隐私

```text
data/
├── images/            # 生成的原图
├── thumbnails/        # 作品库用的 WebP 缩略图
├── references/        # 上传的参考图
└── iris.sqlite        # 供应商/模型、参考图/作品元数据、对话、任务、RPM 记录
```

- 服务端使用结构化表保存数据，包括 `providers`、`provider_models`、`images`、`image_references`、`chat_sessions`、`chat_messages`、`generation_jobs` 和 `provider_dispatches`；原图、缩略图和参考图文件不存入 SQLite。
- 已保存的 API Key 不会回显。供应商接口只返回 `hasApiKey` 和脱敏的 `keyHint`。SQLite 和旧的 `providers.json` 备份都可能包含明文 Key，请保护整个 `data/` 目录。
- 删除作品会删除原图与缩略图；参考图会保留。清除浏览器站点数据不会清空已入库的对话，仅会清除本地界面偏好等数据。
- 备份或迁移时请先停止服务，再复制整个 `data/`。同一个数据目录只运行一个 Iris 服务实例。

### 从旧版本迁移

1. 先停掉旧服务并备份原 `data/`。新服务首次启动会把 `providers.json`、`images.json` 和 `references.json` 导入 SQLite；原 JSON 和图片文件均不移动、不删除。已有供应商的 RPM 默认是 3。
2. 用保存旧对话的浏览器打开**原访问地址**（协议、主机、端口必须相同），页面会自动把本地对话导入 SQLite。已经导入或删除的对话不会被旧副本覆盖或恢复。迁移前不要清空浏览器站点数据；迁移后旧本地副本仍保留，但新对话只写入服务端。有未能导入的记录时页面会提示。
3. 旧版刷新前未完成、又没有对应后端任务的结果会标记为失败，可手动重试；不会在导入时自动重新发请求。

### 超时、RPM 与后台任务

- 每个供应商可在「高级设置」设置 1–900 秒的生图超时，留空沿用 `API_TIMEOUT_MS`。生图请求和结果下载各自计时，包含读取响应内容的时间；修改只影响后续派发的请求。测试连接与获取模型仍使用独立的探测超时。
- 每个供应商独立统计过去 60 秒内**发往上游的生图请求**，默认 3 次，可设为 1–600 的整数。一批里的每张图和每次重试各计一次；不会影响其他供应商，连接测试不占用生图名额。
- 超限项按提交顺序等待。调整 RPM 会影响接下来可派发的任务；停用或删除供应商后，尚未派发的任务会显示失败，已派发的任务继续等待结果。
- 服务端确认接收后可关闭页面。重启服务后，排队任务会恢复，并沿用最近 60 秒的派发记录。重启时已经发往上游、但尚未保存结果的任务会标为失败，不自动重发，以免重复生成或扣费。
- 删除对话不会取消它的后台任务；成功的作品仍会进入作品库。

> 本项目默认监听 `127.0.0.1`，没有登录或访问控制，面向个人本地使用。多个浏览器访问同一个实例会共享其中的对话和作品。不要直接以 `HOST=0.0.0.0` 暴露到公网。

## API 摘要

用于调试与二次开发：

| 方法 | 路径 | 作用 |
| --- | --- | --- |
| `GET` | `/api/config` | 前端配置、可用模型、默认参数 |
| `GET` | `/api/providers` | 供应商列表（不含完整 Key） |
| `POST` | `/api/providers/probe` | 测试供应商连接并拉取 `/v1/models` 模型列表 |
| `POST` | `/api/providers` | 创建供应商 |
| `PATCH` | `/api/providers/:id` | 更新供应商；`apiKey` 留空保持不变；`timeoutSeconds` 省略保持不变，`null` 恢复服务端默认 |
| `DELETE` | `/api/providers/:id` | 删除供应商 |
| `POST` | `/api/references` | 上传参考图，multipart 字段 `files` |
| `POST` | `/api/generate` | 提交生图批次，返回 `202` 和 `sessionId`、`submissionId`；同一对话内相同 `submissionId` 不会重复入队 |
| `GET` | `/api/studio` | 对话、结果与未完成任务；传 `?revision=旧值`，未变化时返回 `204` |
| `PATCH` / `DELETE` | `/api/sessions/:id` | 重命名 / 删除对话 |
| `POST` | `/api/sessions/:sessionId/messages/:messageId/jobs/:itemId/retry` | 把失败的单张任务重新入队 |
| `GET` | `/api/images` | 作品列表，支持 `q`、`favorite`、`sort`、`offset`、`limit` |
| `PATCH` | `/api/images/:id` | 收藏 / 取消收藏 |
| `POST` | `/api/images/bulk-delete` | 批量删除，body `{ "ids": [...] }` |
| `DELETE` | `/api/images/:id` | 删除单张作品 |
| `GET` | `/files/images/*` | 原图文件 |
| `GET` | `/files/thumbnails/*` | 缩略图文件 |
| `GET` | `/files/references/*` | 参考图文件 |

生成请求体示例：

```json
{
  "sessionId": "local-session-id",
  "submissionId": "unique-submission-id",
  "batchSize": 2,
  "prompt": "清晨薄雾中的湖边木屋，电影静帧",
  "providerId": "provider-id-from-config",
  "model": "gpt-image-2",
  "ratio": "16:9",
  "resolution": "2k",
  "quality": "high",
  "referenceIds": []
}
```

## 目录结构

```text
server/
  index.ts              Express 路由、校验、静态文件
  config.ts             环境变量、首次初始化配置
  database.ts           SQLite 表结构、事务与旧数据迁移
  providerStore.ts      供应商配置持久化与校验
  studioStore.ts        对话、任务与 RPM 记录
  generationWorker.ts   按供应商派发队列并保存生成结果
  store.ts              作品/参考图的文件与元数据持久化
  upstream.ts           图像 API 请求、错误映射与结果解析
  models.ts             首次初始化的模型列表与名称生成
shared/
  constants.ts          比例、分辨率、质量、尺寸计算
  types.ts              前后端共享类型
src/
  App.tsx               应用状态、会话、生成流程
  components/           Composer、ChatView、LibraryView、ProviderSettingsDialog 等
  api.ts                请求封装
  lib/                  本地存储与格式化
  styles.css            主设计系统与页面样式
  provider.css          供应商设置与多供应商模型菜单样式
```

## 常见问题

**在供应商设置中保存后，创作台没有出现模型**

确认供应商处于启用状态、模型列表至少有一个模型，并检查是否保存成功。模型菜单按供应商分组显示。

**API 鉴权失败**

检查该供应商的 API Key 是否有效。已保存的 Key 不会回显；直接输入新 Key 并保存即可替换。

**接口返回 404 或找不到模型**

确认 Base URL 包含正确的 `/v1` 路径，并且模型 ID 是该供应商真实支持的 ID。

**修改了 `.env` 但没有生效**

数据库初始化后，`.env` 不再参与供应商配置。请在前端「模型供应商」中修改。

**端口被占用**

修改 `.env` 中的 `PORT`。开发模式下 Vite 会自动读取新的端口；若使用生产构建，请重启 `npm start`。

**生成很慢或超时**

先在右上角查看是否在等待供应商的 RPM 名额。已经开始但经常超时，可在该供应商的「高级设置」提高生图超时。超时不代表上游没有收到请求，Iris 不会自动重发。

**4K 的实际尺寸不是 3840×3840**

4K 使用 3840 × 2160 的安全边界。非 16:9 比例会在此边界内取最大可用尺寸，例如 4:3 为 2880 × 2160，1:1 为 2160 × 2160。

## 当前范围

每次上游请求生成一张图片，供应商协议为 OpenAI Images 兼容格式，不支持流式预览、蒙版局部重绘、图片变体和多用户账号。供应商管理 API 已按独立协议字段封装，后续可在 `server/upstream.ts` 与 `server/providerStore.ts` 中扩展更多 API 类型。
