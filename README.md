# Iris · 图像工作室

一个本地优先的 AI 图像创作站。使用 React + TypeScript 构建界面，通过 Express 在服务端安全接入图像 API。

现在可以在前端直接管理多个模型供应商：为每个供应商单独配置 Base URL、API Key、启停状态与模型列表，然后在创作台的模型选择器中跨供应商切换。

支持文生图、参考图生图、比例 / 分辨率 / 模型 / 质量设置，以及完整的本地作品库管理。API Key 只在服务端保存和使用，不会进入浏览器代码或前端 API 响应。

## 功能

- **多供应商管理**：前端新增、编辑、删除和停用供应商；每个供应商拥有独立的 Base URL、API Key 与模型列表。
- **连接测试与模型发现**：在供应商设置中直接测试地址和 Key，并通过 `/v1/models` 拉取可用模型。针对 new-api 会优先识别 `supported_endpoint_types` 中带 `image-generation` 的图像模型，勾选后即可添加。
- **模型选择**：创作台的模型菜单按供应商分组，可随时切换模型；作品会记录生成时使用的供应商与模型。
- **文生图**：输入提示词，以一问一答的方式生成图片。
- **批量生成**：同一条提示词可一次生成 1–4 张画面，所有结果聚合在同一条 Iris 回复中，并以圆角卡片展示：图片在左、操作按钮在右，比例与尺寸叠放在图片左下角；每张结果都可以选择参考图、同批图片或本地图片进行对比，比例不一致时可先裁剪；当前对话生成期间仍可新建创作并继续提交任务。
- **图片对比**：支持左右、前后、横向分割和纵向分割四种模式；左右模式同步缩放与平移，前后模式按住按钮查看底图，分割模式可拖动分割线。
- **参考图生图**：最多 4 张参考图（PNG / JPG / WebP / GIF，单张 ≤ 20MB），支持点击上传、拖拽上传与剪贴板粘贴；也可以把已生成的作品直接「用作参考图」。
- **画布控制**：7 种固定比例（1:1、4:3、3:2、16:9、9:16、2:3、3:4）外加「自动」尺寸，1K / 2K / 4K 三档输出，自动计算最终像素尺寸；自动尺寸会请求 `size=auto`，由模型决定比例；另可选质量档位。
- **作品管理**：本地持久化、瀑布流作品库、收藏、提示词搜索、最新/最早排序、批量删除、作品详情、页面内原图预览（10%–500% 缩放，支持滚轮缩放、左键拖拽平移和预设比例菜单）、下载。
- **对话记录**：最近创作保存在浏览器 localStorage；进入页面默认打开新的空创作，历史标题可内联重命名，长提示词可折叠查看；每条用户提示词支持复制，或把提示词与参考图重置回输入框再次发送。作品文件、参考图与供应商配置保存在服务端。
- **接口兼容**：兼容 OpenAI Images 风格的图像接口，支持 `b64_json` 与 `url` 两种返回格式；参考图编辑按 `multipart/form-data` 的 `image[]` 字段提交。
- **响应式界面**：桌面、平板、手机分别优化布局。

## 技术栈

| 层 | 技术 |
| --- | --- |
| 前端 | React 19、TypeScript、Vite、原生 CSS、Lucide 图标、自托管 Manrope / Noto Sans SC / Noto Serif SC 字体 |
| 后端 | Node.js、Express、Multer、Sharp |
| 存储 | 本地文件 + JSON 元数据（无数据库依赖） |
| 图像处理 | Sharp 生成 WebP 缩略图，原图保持原始格式 |

## 快速开始

环境要求：Node.js **20.19+**（推荐 22），npm 10+。

```bash
cd D:/project/private/image_generation
npm install
npm run dev
```

打开 [http://127.0.0.1:5173](http://127.0.0.1:5173)。

首次使用时还没有供应商：

1. 打开侧边栏底部的「尚未配置模型服务」，或右上角的设置按钮；
2. 点击「添加供应商」；
3. 填写供应商名称、Base URL（例如 `https://api.openai.com/v1`）与 API Key；
4. 点击「测试连接」确认地址与 Key 可用，再点击「获取模型」从供应商的 `/v1/models` 选择图像模型；也可以手动填写模型 ID；
5. 保存后即可回到创作台选择模型并生成。

`.env` 不是必需项。API Key 可以直接在界面中配置。

## 使用环境变量初始化供应商（可选）

旧版本使用的 `.env` 配置仍然兼容。只有当前不存在 `data/providers.json` 时，服务端才会用以下环境变量创建第一个供应商；之后请统一在界面中管理。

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

常用检查：

```bash
npm run typecheck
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
| `API_TIMEOUT_MS` | `300000` | 请求图像服务的超时时间，最长 15 分钟 |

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
├── images.json        # 作品元数据
├── references.json    # 参考图元数据
└── providers.json     # 供应商配置与 API Key（仅服务端）
```

- 供应商配置与 Key 只写入本机 `data/providers.json`，不会回传到浏览器。前端接口只返回 `hasApiKey` 和密钥末尾提示（如 `••••4f2a`）。
- 已保存的 Key 无法在浏览器中回显；需要更换时在供应商设置中直接输入新 Key，留空则保持原样。
- 生成结果与参考图只写入本机 `data/`。
- 删除作品会同时删除原图与缩略图；参考图会保留在本地，便于旧对话继续使用。
- 对话历史保存在当前浏览器 localStorage；清除站点数据后对话列表会清空，作品库与供应商配置仍在服务端保留。
- `.env` 中的 Key 仅在首次创建供应商时读取；之后请通过界面管理。

> 本项目默认监听 `127.0.0.1`，没有登录、配额或访问控制，面向个人本地使用。若要暴露到公网，请在反向代理层增加身份认证、限流和 HTTPS；不要直接以 `HOST=0.0.0.0` 公开运行。`providers.json` 中的 API Key 为明文存储，请保护好本机文件系统。

## API 摘要

用于调试与二次开发：

| 方法 | 路径 | 作用 |
| --- | --- | --- |
| `GET` | `/api/config` | 前端配置、可用模型、默认参数 |
| `GET` | `/api/providers` | 供应商列表（不含完整 Key） |
| `POST` | `/api/providers/probe` | 测试供应商连接并拉取 `/v1/models` 模型列表 |
| `POST` | `/api/providers` | 创建供应商 |
| `PATCH` | `/api/providers/:id` | 更新供应商；`apiKey` 留空保持不变 |
| `DELETE` | `/api/providers/:id` | 删除供应商 |
| `POST` | `/api/references` | 上传参考图，multipart 字段 `files` |
| `POST` | `/api/generate` | 生成图片，JSON 请求中包含 `providerId` |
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
  providerStore.ts      供应商配置持久化与校验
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

`data/providers.json` 存在后，`.env` 不再参与供应商配置。请在前端「模型供应商」中修改。

**端口被占用**

修改 `.env` 中的 `PORT`。开发模式下 Vite 会自动读取新的端口；若使用生产构建，请重启 `npm start`。

**生成很慢或超时**

图像生成通常需要几十秒。可提高 `API_TIMEOUT_MS`；如果使用反向代理，也要同步提高代理的超时和请求体大小限制。

**4K 的实际尺寸不是 3840×3840**

4K 使用 3840 × 2160 的安全边界。非 16:9 比例会在此边界内取最大可用尺寸，例如 4:3 为 2880 × 2160，1:1 为 2160 × 2160。

## 当前范围

当前版本一次请求生成一张图片，供应商协议为 OpenAI Images 兼容格式，不支持流式预览、蒙版局部重绘、图片变体和多用户账号。供应商管理 API 已按独立协议字段封装，后续可在 `server/upstream.ts` 与 `server/providerStore.ts` 中扩展更多 API 类型。
