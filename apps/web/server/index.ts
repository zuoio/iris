import fs from "node:fs";
import path from "node:path";
import express, { type NextFunction, type Request, type RequestHandler, type Response } from "express";
import multer from "multer";
import {
  QUALITY_OPTIONS,
  RATIO_OPTIONS,
  RESOLUTION_OPTIONS,
  type QualityId,
  type RatioId,
  type ResolutionId,
} from "../shared/constants";
import type { AppConfig, GenerateRequest, ProviderInput, SubmitGeneration } from "../shared/types";
import { serverConfig } from "./config";
import { AppError, isAppError } from "./errors";
import { normalizeProviderBaseUrl, ProviderStore } from "./providerStore";
import { probeProviderModels } from "./providerProbe";
import { LibraryStore } from "./store";
import { IrisDatabase } from "./database";
import { GenerationWorker } from "./generationWorker";
import { StudioStore } from "./studioStore";
import { parseLegacySession, parseLocalId } from "./legacyHistory";

import { GALLERY_FACETS, GALLERY_PAGE_SIZES, isMaterialCategory } from "../shared/gallery";
import type { GalleryFilters, GallerySearch } from "../shared/types";
import { openBuiltinCatalog } from "./galleryCatalog";
import { GalleryStore } from "./galleryStore";

const app = express();
const db = new IrisDatabase(serverConfig.dataDir);
const store = new LibraryStore(serverConfig.dataDir, db);
const providerStore = new ProviderStore(serverConfig.dataDir, db);
const studio = new StudioStore(db, store);
const worker = new GenerationWorker(studio, providerStore, store);
const gallery = new GalleryStore(db, store,
  openBuiltinCatalog(process.env.GALLERY_INDEX_PATH?.trim(), process.env.GALLERY_METADATA_DIR?.trim()),
  serverConfig.maxUploadMb * 1024 * 1024, serverConfig.maxPromptChars);

function buildPublicConfig(): AppConfig {
  const models = providerStore.listAvailableModels();
  const selection = providerStore.getDefaultSelection(serverConfig.seed.defaultModel);
  return {
    configured: models.length > 0,
    providerCount: providerStore.enabledProviderCount(),
    models,
    defaults: {
      providerId: selection.providerId,
      model: selection.model,
      ratio: serverConfig.defaults.ratio,
      resolution: serverConfig.defaults.resolution,
      quality: serverConfig.defaults.quality,
    },
    maxReferences: serverConfig.maxReferences,
    maxUploadMb: serverConfig.maxUploadMb,
    maxPromptChars: serverConfig.maxPromptChars,
  };
}

const allowedMimeTypes = new Set([
  "image/png",
  "image/jpeg",
  "image/jpg",
  "image/webp",
  "image/gif",
]);

const upload = multer({
  storage: multer.memoryStorage(),
  limits: {
    fileSize: serverConfig.maxUploadMb * 1024 * 1024,
    files: serverConfig.maxReferences,
  },
  fileFilter: (_req, file, callback) => {
    if (!allowedMimeTypes.has(file.mimetype.toLowerCase())) {
      callback(new AppError(400, "UNSUPPORTED_IMAGE", "参考图仅支持 PNG、JPG、WebP 或 GIF。"));
      return;
    }
    callback(null, true);
  },
});

function asyncRoute(
  handler: (req: Request, res: Response, next: NextFunction) => Promise<unknown>,
): RequestHandler {
  return (req, res, next) => {
    void Promise.resolve(handler(req, res, next)).catch(next);
  };
}

app.disable("x-powered-by");
app.use("/api/studio/import", express.json({ limit: "12mb" }));
app.use(express.json({ limit: "1mb" }));
app.use((_req, res, next) => {
  res.setHeader("X-Content-Type-Options", "nosniff");
  res.setHeader("Referrer-Policy", "same-origin");
  res.setHeader("X-Frame-Options", "DENY");
  res.setHeader(
    "Content-Security-Policy",
    `default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:${gallery.catalog.imageOrigin ? ` ${gallery.catalog.imageOrigin}` : ""}; font-src 'self'; connect-src 'self'; media-src 'self' blob:; object-src 'none'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'`,
  );
  next();
});

app.get("/api/health", (_req, res) => {
  res.json({ ok: true });
});

app.get(
  "/api/config",
  asyncRoute(async (_req, res) => {
    res.setHeader("Cache-Control", "no-store");
    res.json(buildPublicConfig());
  }),
);

app.get(
  "/api/providers",
  asyncRoute(async (_req, res) => {
    res.setHeader("Cache-Control", "no-store");
    res.json({ providers: providerStore.listPublic() });
  }),
);

app.post(
  "/api/providers/probe",
  asyncRoute(async (req, res) => {
    if (!req.body || typeof req.body !== "object" || Array.isArray(req.body)) {
      throw new AppError(400, "INVALID_PROBE_REQUEST", "连接测试参数不正确。");
    }
    const source = req.body as Record<string, unknown>;
    if (source.apiKey !== undefined && typeof source.apiKey !== "string") {
      throw new AppError(400, "INVALID_API_KEY", "API Key 格式不正确。");
    }
    if (typeof source.apiKey === "string" && source.apiKey.trim().length > 4096) {
      throw new AppError(400, "API_KEY_TOO_LONG", "API Key 过长。");
    }
    const providerId = typeof source.providerId === "string" ? source.providerId.trim() : "";
    const baseUrl = normalizeProviderBaseUrl(source.baseUrl);
    const draftApiKey = typeof source.apiKey === "string" ? source.apiKey.trim() : "";
    const apiKey = draftApiKey || (providerId ? providerStore.getStoredApiKey(providerId) : "");
    const result = await probeProviderModels({ baseUrl, apiKey });
    res.setHeader("Cache-Control", "no-store");
    res.json(result);
  }),
);

app.post(
  "/api/providers",
  asyncRoute(async (req, res) => {
    const provider = await providerStore.create(req.body as ProviderInput);
    res.status(201).json({ provider });
  }),
);

app.patch(
  "/api/providers/:id",
  asyncRoute(async (req, res) => {
    const provider = await providerStore.update(req.params.id, req.body as ProviderInput);
    res.json({ provider });
  }),
);

app.delete(
  "/api/providers/:id",
  asyncRoute(async (req, res) => {
    await providerStore.delete(req.params.id);
    res.json({ deletedId: req.params.id });
  }),
);

function listGallery(req: express.Request, res: express.Response) {
  const { category, q = "", offset = "0", localOnly, poseImage = "model" } = req.query;
  const invalidQuery = () => new AppError(400, "INVALID_GALLERY_QUERY", "素材筛选参数不正确，请重新选择分类。");
  if (!isMaterialCategory(category) || typeof q !== "string" || q.length > 100
    || typeof offset !== "string" || !/^\d{1,6}$/.test(offset) || (poseImage !== "model" && poseImage !== "depth")) throw invalidQuery();
  const { pageSize, adult } = req.query;
  if ((pageSize !== undefined && (typeof pageSize !== "string" || !GALLERY_PAGE_SIZES.includes(Number(pageSize))))
    || (adult !== undefined && adult !== "true" && adult !== "false")) throw invalidQuery();
  const search: GallerySearch = {};
  if (req.method === "POST") {
    for (const key of ["favorites", "restore"] as const) {
      const ids: unknown = req.body?.[key];
      if (ids === undefined) continue;
      if (!Array.isArray(ids) || ids.length > (key === "restore" ? 3 : 20000)
        || !ids.every((id) => typeof id === "string" && id.length <= 2048)) throw invalidQuery();
      search[key] = ids;
    }
  }
  const filters: GalleryFilters = {};
  for (const field of GALLERY_FACETS[category]) {
    const value = req.query[field];
    if (value === undefined) continue;
    if (typeof value !== "string" || value.length > 160) throw invalidQuery();
    if (value.trim()) filters[field] = value.trim();
  }
  res.setHeader("Cache-Control", "no-store");
  res.json(gallery.list({ category, q: q.trim(), localOnly: localOnly === "true", offset: Number(offset), filters, poseImage,
    pageSize: pageSize ? Number(pageSize) : undefined, adult: adult === "true", ...search }));
}
app.get("/api/gallery/materials", listGallery);
app.post("/api/gallery/search", listGallery);

app.post("/api/gallery/materials", upload.single("file"), asyncRoute(async (req, res) => {
  if (!req.file) throw new AppError(400, "NO_FILES", "请选择一张要添加的图片。");
  const material = await gallery.upload(req.body, req.file);
  res.status(201).json(material);
}));

app.patch("/api/gallery/materials/:id", (req, res) => res.json(gallery.updateLocal(req.params.id, req.body)));
app.delete("/api/gallery/materials/:id", (req, res) => {
  gallery.deleteLocal(req.params.id);
  res.status(204).end();
});

app.get("/api/creative-settings", (_req, res) => {
  res.setHeader("Cache-Control", "no-store");
  res.json(gallery.settings());
});
app.put("/api/creative-settings", (req, res) => res.json(gallery.saveSettings(req.body)));
app.post("/api/gallery/plan", (req, res) => {
  res.setHeader("Cache-Control", "no-store");
  res.json(gallery.plan(req.body));
});
app.post("/api/gallery/materials/:id/reference", asyncRoute(async (req, res) => {
  res.setHeader("Cache-Control", "no-store");
  res.json(await gallery.prepareReference(req.params.id));
}));
app.post("/api/gallery/prepare", asyncRoute(async (req, res) => {
  res.setHeader("Cache-Control", "no-store");
  res.json(await gallery.prepare(req.body));
}));

app.post("/api/references", (req, res, next) => {
  upload.array("files", serverConfig.maxReferences)(req, res, (error) => {
    if (error) {
      next(error);
      return;
    }
    void (async () => {
      const files = ((req.files as Express.Multer.File[] | undefined) ?? []).map((file) => ({
        buffer: file.buffer,
        originalName: file.originalname,
      }));
      if (files.length === 0) {
        throw new AppError(400, "NO_FILES", "请选择至少一张参考图。");
      }
      const references = await store.addReferences(files);
      res.status(201).json({ references });
    })().catch(next);
  });
});

function parseGenerationRequest(body: unknown, legacy = false): GenerateRequest {
  if (!body || typeof body !== "object") {
    throw new AppError(400, "INVALID_REQUEST", "请求格式不正确。");
  }

  const source = body as Record<string, unknown>;
  const prompt = typeof source.prompt === "string" ? source.prompt.trim() : "";
  if (!prompt) throw new AppError(400, "PROMPT_REQUIRED", "请先写下想生成的画面。");
  if (prompt.length > serverConfig.maxPromptChars) {
    throw new AppError(400, "PROMPT_TOO_LONG", `提示词不能超过 ${serverConfig.maxPromptChars} 个字符。`);
  }

  const providerId = typeof source.providerId === "string" ? source.providerId.trim() : "";
  if (!providerId && !legacy) {
    throw new AppError(400, "PROVIDER_REQUIRED", "请选择模型供应商。");
  }
  const model = typeof source.model === "string" ? source.model.trim() : "";
  if (!model) throw new AppError(400, "MODEL_NOT_FOUND", "所选模型不可用，请重新选择。");

  const ratio = source.ratio as RatioId;
  if (!RATIO_OPTIONS.some((option) => option.id === ratio)) {
    throw new AppError(400, "INVALID_RATIO", "图片比例不合法。");
  }

  const resolution = source.resolution as ResolutionId;
  if (!RESOLUTION_OPTIONS.some((option) => option.id === resolution)) {
    throw new AppError(400, "INVALID_RESOLUTION", "图片分辨率不合法。");
  }

  const quality = (typeof source.quality === "string" ? source.quality : "auto") as QualityId;
  if (!QUALITY_OPTIONS.some((option) => option.id === quality)) {
    throw new AppError(400, "INVALID_QUALITY", "图片质量参数不合法。");
  }

  const rawReferenceIds = source.referenceIds;
  if (rawReferenceIds !== undefined && !Array.isArray(rawReferenceIds)) {
    throw new AppError(400, "INVALID_REFERENCES", "参考图参数不合法。");
  }
  if (Array.isArray(rawReferenceIds) && rawReferenceIds.some((id) => typeof id !== "string")) {
    throw new AppError(400, "INVALID_REFERENCES", "参考图参数不合法。");
  }
  const referenceIds = [...new Set((rawReferenceIds as string[] | undefined) ?? [])].slice(
    0,
    serverConfig.maxReferences,
  );

  return {
    prompt,
    providerId,
    model,
    ratio,
    resolution,
    quality,
    referenceIds,
  };
}

app.get("/api/studio", (req, res) => {
  res.setHeader("Cache-Control", "no-store");
  const snapshot = studio.snapshot(Number(req.query.revision ?? -1));
  if (snapshot) res.json(snapshot);
  else res.sendStatus(204);
});

app.post("/api/studio/import", asyncRoute(async (req, res) => {
  studio.importHistory([parseLegacySession(req.body, (value) => parseGenerationRequest(value, true))]);
  res.sendStatus(204);
}));

app.patch("/api/sessions/:id", asyncRoute(async (req, res) => {
  const title = typeof req.body?.title === "string" ? req.body.title.trim() : "";
  if (!title || Array.from(title).length > 60) throw new AppError(400, "INVALID_TITLE", "对话名称须为 1–60 个字符。");
  studio.rename(parseLocalId(req.params.id), title);
  res.sendStatus(204);
}));

app.delete("/api/sessions/:id", asyncRoute(async (req, res) => {
  studio.delete(parseLocalId(req.params.id));
  res.sendStatus(204);
}));

app.post("/api/generate", asyncRoute(async (req, res) => {
  const sessionId = parseLocalId(req.body?.sessionId);
  const submissionId = parseLocalId(req.body?.submissionId);
  if (!studio.hasSubmission(sessionId, submissionId)) {
    const input = parseGenerationRequest(req.body);
    const batchSize: unknown = req.body?.batchSize ?? 1;
    if (batchSize !== 1 && batchSize !== 2 && batchSize !== 3 && batchSize !== 4) {
      throw new AppError(400, "INVALID_BATCH_SIZE", "每次可提交 1–4 张图片。");
    }
    const provider = providerStore.findForGeneration(input.providerId, input.model);
    store.validateReferences(input.referenceIds);
    const submission: SubmitGeneration = { ...input, sessionId, submissionId, batchSize };
    studio.submit(submission, provider.provider.name);
  }
  res.status(202).json({ sessionId, submissionId });
  worker.kick();
}));

app.post("/api/sessions/:sessionId/messages/:messageId/jobs/:itemId/retry", asyncRoute(async (req, res) => {
  const { job, request } = studio.retryRequest(parseLocalId(req.params.sessionId),
    parseLocalId(req.params.messageId, true), parseLocalId(req.params.itemId));
  // Pre-provider history can select an existing model; modern retries retain the original request.
  if (!request.providerId) {
    const available = providerStore.listAvailableModels();
    const model = available.find((candidate) => candidate.id === request.model) ?? available[0];
    request.providerId = model?.providerId ?? "";
    request.model = model?.id ?? request.model;
  }
  const provider = providerStore.findForGeneration(request.providerId, request.model);
  store.validateReferences(request.referenceIds);
  studio.retry(job, request, provider.provider.name);
  res.status(202).json({ accepted: true });
  worker.kick();
}));

app.get(
  "/api/images",
  asyncRoute(async (req, res) => {
    const offset = Math.max(0, Number.parseInt(String(req.query.offset ?? "0"), 10) || 0);
    const rawLimit = Number.parseInt(String(req.query.limit ?? "30"), 10) || 30;
    const limit = Math.min(100, Math.max(1, rawLimit));
    const favorite = req.query.favorite === "true" || req.query.favorite === "1";
    const sort = req.query.sort === "oldest" ? "oldest" : "newest";
    const query = typeof req.query.q === "string" ? req.query.q.slice(0, 200) : "";

    const { items, total } = await store.listImages({
      favorite,
      query,
      sort,
      offset,
      limit,
    });

    res.setHeader("Cache-Control", "no-store");
    res.json({
      items,
      total,
      offset,
      limit,
      hasMore: offset + items.length < total,
    });
  }),
);

app.patch(
  "/api/images/:id",
  asyncRoute(async (req, res) => {
    const { favorite } = req.body as { favorite?: unknown };
    if (typeof favorite !== "boolean") {
      throw new AppError(400, "INVALID_FAVORITE", "收藏状态不合法。");
    }
    const image = await store.setFavorite(req.params.id, favorite);
    res.json({ image });
  }),
);

app.post(
  "/api/images/bulk-delete",
  asyncRoute(async (req, res) => {
    const { ids } = req.body as { ids?: unknown };
    if (!Array.isArray(ids) || ids.length === 0 || ids.some((id) => typeof id !== "string")) {
      throw new AppError(400, "INVALID_IDS", "请选择要删除的作品。");
    }
    if (ids.length > 100) {
      throw new AppError(400, "TOO_MANY_IDS", "一次最多删除 100 张作品。");
    }
    const deletedIds = await store.deleteImages(ids as string[]);
    res.json({ deletedIds });
  }),
);

app.delete(
  "/api/images/:id",
  asyncRoute(async (req, res) => {
    const deletedIds = await store.deleteImages([req.params.id]);
    res.json({ deletedIds });
  }),
);

app.use("/files/images", express.static(store.imagesDir, {
  fallthrough: true,
  dotfiles: "deny",
  index: false,
  immutable: true,
  maxAge: "1y",
}));
app.use("/files/references", express.static(store.referencesDir, {
  fallthrough: true,
  dotfiles: "deny",
  index: false,
  immutable: true,
  maxAge: "1y",
}));
app.use("/files/thumbnails", express.static(store.thumbnailsDir, {
  fallthrough: true,
  dotfiles: "deny",
  index: false,
  immutable: true,
  maxAge: "1y",
}));
app.use("/files", (_req, res) => {
  res.status(404).json({ error: { code: "FILE_NOT_FOUND", message: "文件不存在。" } });
});

app.use("/api", (_req, res) => {
  res.status(404).json({ error: { code: "NOT_FOUND", message: "接口不存在。" } });
});

const distDir = path.resolve(process.cwd(), "dist");
if (fs.existsSync(path.join(distDir, "index.html"))) {
  app.use(express.static(distDir, { fallthrough: true, index: false }));
  app.get("*", (_req, res) => {
    res.sendFile(path.join(distDir, "index.html"));
  });
}

app.use((error: unknown, _req: Request, res: Response, next: NextFunction) => {
  if (res.headersSent) {
    next(error);
    return;
  }

  if (error instanceof multer.MulterError) {
    if (error.code === "LIMIT_FILE_SIZE") {
      res.status(413).json({
        error: {
          code: "FILE_TOO_LARGE",
          message: `单张参考图不能超过 ${serverConfig.maxUploadMb}MB。`,
        },
      });
      return;
    }
    if (error.code === "LIMIT_FILE_COUNT" || error.code === "LIMIT_UNEXPECTED_FILE") {
      res.status(400).json({
        error: {
          code: "TOO_MANY_FILES",
          message: `最多上传 ${serverConfig.maxReferences} 张参考图。`,
        },
      });
      return;
    }
    res.status(400).json({
      error: { code: "UPLOAD_ERROR", message: "参考图上传失败，请重试。" },
    });
    return;
  }

  if (isAppError(error)) {
    if (error.status >= 500) {
      console.error(`[error] ${error.code}: ${error.message}`);
    }
    res.status(error.status).json({
      error: {
        code: error.code,
        message: error.message,
        ...(error.detail ? { detail: error.detail } : {}),
      },
    });
    return;
  }

  if (error && typeof error === "object" && "type" in error && error.type === "entity.too.large") {
    res.status(413).json({ error: { code: "BODY_TOO_LARGE", message: "请求内容超过大小限制。" } });
    return;
  }

  if (error instanceof SyntaxError && "status" in error && (error as { status?: number }).status === 400) {
    res.status(400).json({
      error: { code: "INVALID_JSON", message: "请求内容不是有效的 JSON。" },
    });
    return;
  }

  console.error("[error] unhandled:", error);
  res.status(500).json({
    error: { code: "INTERNAL_ERROR", message: "服务器出现异常，请查看终端日志。" },
  });
});

async function main(): Promise<void> {
  await Promise.all([store.init(), providerStore.init()]);
  const server = app.listen(serverConfig.port, serverConfig.host, () => {
    worker.start();
    const hostForUrl = serverConfig.host === "0.0.0.0" ? "127.0.0.1" : serverConfig.host;
    console.log("");
    console.log("  Iris · 图像工作室");
    console.log(`  Server   http://${hostForUrl}:${serverConfig.port}`);
    console.log(`  Data     ${serverConfig.dataDir}`);
    console.log(
      `  Providers ${providerStore.listPublic().length} configured (front-end managed)`,
    );
    console.log("");
  });

  server.on("error", (error: NodeJS.ErrnoException) => {
    if (error.code === "EADDRINUSE") {
      console.error(`\n  Port ${serverConfig.port} is already in use.`);
      console.error("  Change PORT in .env, or stop the process using that port.\n");
    } else {
      console.error("\n  Server failed to start:", error.message, "\n");
    }
    process.exitCode = 1;
  });
}

main().catch((error) => {
  console.error("Failed to start Iris:", error);
  process.exitCode = 1;
});
