import type { QualityId } from "../shared/constants";
import { serverConfig } from "./config";
import { AppError, redactApiKey } from "./errors";
import type { ReferenceForGeneration } from "./store";
import type { ProviderForGeneration } from "./providerStore";

export interface UpstreamGenerationInput {
  prompt: string;
  model: string;
  size: string;
  quality: QualityId;
  references: ReferenceForGeneration[];
}

export interface UpstreamGenerationResult {
  buffer: Buffer;
  revisedPrompt?: string;
}

function authorizationHeader(apiKey: string): string | undefined {
  if (!apiKey) return undefined;
  return apiKey.toLowerCase().startsWith("bearer ") ? apiKey : `Bearer ${apiKey}`;
}

function cleanDetail(value: unknown, key: string): string | undefined {
  if (typeof value !== "string" || !value.trim()) return undefined;
  return redactApiKey(value, key).replace(/\s+/g, " ").trim().slice(0, 700);
}

function parseErrorBody(text: string, key: string): { message?: string; code?: string } {
  try {
    const parsed = JSON.parse(text) as {
      error?: { message?: string; code?: string; type?: string };
      message?: string;
      code?: string;
    };
    return {
      message: cleanDetail(parsed.error?.message ?? parsed.message, key),
      code: parsed.error?.code ?? parsed.error?.type ?? parsed.code,
    };
  } catch {
    return { message: cleanDetail(text, key) };
  }
}

function toUpstreamError(status: number, body: { message?: string; code?: string }): AppError {
  const detail = body.message;
  if (status === 401 || status === 403) {
    return new AppError(
      502,
      "UPSTREAM_AUTH",
      "图像服务鉴权失败，请检查当前供应商的 API Key。",
      detail,
    );
  }
  if (status === 429) {
    return new AppError(
      429,
      "UPSTREAM_RATE_LIMIT",
      "请求过于频繁或额度不足，请稍后重试。",
      detail,
    );
  }
  if (status === 404) {
    return new AppError(
      502,
      "UPSTREAM_NOT_FOUND",
      "没有找到图像接口或所选模型，请检查供应商的 Base URL 与模型名称。",
      detail,
    );
  }
  if (status === 400 || status === 422) {
    return new AppError(
      422,
      body.code ?? "UPSTREAM_REJECTED",
      "生成请求未被图像服务接受。",
      detail,
    );
  }
  if (status === 408 || status === 504) {
    return new AppError(504, "UPSTREAM_TIMEOUT", "图像服务响应超时，请稍后重试。", detail);
  }
  return new AppError(502, "UPSTREAM_ERROR", "图像服务暂时不可用，请稍后重试。", detail);
}

async function downloadResult(url: string, timeoutMs: number): Promise<Buffer> {
  const signal = AbortSignal.timeout(timeoutMs);
  let arrayBuffer: ArrayBuffer;
  try {
    const response = await fetch(url, { signal });
    if (!response.ok) {
      await response.body?.cancel();
      throw new AppError(502, "UPSTREAM_DOWNLOAD_FAILED", "无法下载图像服务返回的图片。");
    }
    arrayBuffer = await response.arrayBuffer();
  } catch (error) {
    if (signal.aborted) {
      throw new AppError(504, "UPSTREAM_TIMEOUT", "下载生成图片超时，可在供应商的高级设置中调整超时时间。");
    }
    if (error instanceof AppError) throw error;
    throw new AppError(502, "UPSTREAM_DOWNLOAD_FAILED", "无法下载图像服务返回的图片。");
  }

  if (arrayBuffer.byteLength === 0) {
    throw new AppError(502, "EMPTY_UPSTREAM_IMAGE", "图像服务返回了空文件。");
  }
  return Buffer.from(arrayBuffer);
}

export async function requestImage(
  input: UpstreamGenerationInput,
  provider: ProviderForGeneration,
): Promise<UpstreamGenerationResult> {
  const hasReferences = input.references.length > 0;
  const endpoint = hasReferences
    ? `${provider.baseUrl}/images/edits`
    : `${provider.baseUrl}/images/generations`;

  const headers: Record<string, string> = {
    Accept: "application/json, image/*",
    "User-Agent": "Iris-Image-Studio/1.0",
  };
  const authorization = authorizationHeader(provider.apiKey);
  if (authorization) headers.Authorization = authorization;

  let body: BodyInit;

  if (hasReferences) {
    const form = new FormData();
    form.append("model", input.model);
    form.append("prompt", input.prompt);
    form.append("size", input.size);
    if (input.quality !== "auto") form.append("quality", input.quality);

    for (const reference of input.references) {
      const blob = new Blob([new Uint8Array(reference.buffer)], { type: reference.mimeType });
      form.append(serverConfig.editField, blob, reference.filename);
    }
    body = form;
  } else {
    headers["Content-Type"] = "application/json";
    body = JSON.stringify({
      model: input.model,
      prompt: input.prompt,
      size: input.size,
      ...(input.quality !== "auto" ? { quality: input.quality } : {}),
    });
  }

  const timeoutSeconds = provider.provider.timeoutSeconds;
  const timeoutMs = timeoutSeconds === null ? serverConfig.apiTimeoutMs : timeoutSeconds * 1000;
  const signal = AbortSignal.timeout(timeoutMs);
  let responseText: string;
  try {
    const response = await fetch(endpoint, { method: "POST", headers, body, signal });
    if (!response.ok) {
      const text = await response.text().catch(() => {
        signal.throwIfAborted();
        return "";
      });
      throw toUpstreamError(response.status, parseErrorBody(text, provider.apiKey));
    }

    // Some compatible gateways return the image bytes directly instead of JSON.
    if (response.headers.get("content-type")?.toLowerCase().startsWith("image/")) {
      const bytes = await response.arrayBuffer();
      if (bytes.byteLength === 0) {
        throw new AppError(502, "EMPTY_UPSTREAM_IMAGE", "图像服务返回了空文件。");
      }
      return { buffer: Buffer.from(bytes) };
    }
    responseText = await response.text();
  } catch (error) {
    if (signal.aborted) {
      throw new AppError(504, "UPSTREAM_TIMEOUT", "图像服务响应超时，可在供应商的高级设置中调整超时时间。");
    }
    if (error instanceof AppError) throw error;
    const reason = error instanceof Error ? cleanDetail(error.message, provider.apiKey) : undefined;
    throw new AppError(502, "UPSTREAM_UNREACHABLE", "无法连接图像服务，请检查网络与接口地址。", reason);
  }

  let payload: {
    data?: Array<{ b64_json?: string; url?: string; revised_prompt?: string }>;
    error?: { message?: string; code?: string };
  };
  try {
    payload = JSON.parse(responseText) as typeof payload;
  } catch {
    throw new AppError(
      502,
      "INVALID_UPSTREAM_RESPONSE",
      "图像服务返回了无法解析的响应。",
      cleanDetail(responseText, provider.apiKey),
    );
  }

  if (payload.error) {
    throw toUpstreamError(502, {
      message: cleanDetail(payload.error.message, provider.apiKey),
      code: payload.error.code,
    });
  }

  const item = payload.data?.[0];
  if (!item) {
    throw new AppError(502, "EMPTY_UPSTREAM_RESPONSE", "图像服务没有返回图片。");
  }

  let buffer: Buffer;
  if (item.b64_json) {
    const base64 = item.b64_json.replace(/^data:image\/[a-zA-Z0-9.+-]+;base64,/, "");
    try {
      buffer = Buffer.from(base64, "base64");
    } catch {
      throw new AppError(502, "INVALID_UPSTREAM_IMAGE", "图像服务返回的图片数据无效。");
    }
    if (buffer.byteLength === 0) {
      throw new AppError(502, "EMPTY_UPSTREAM_IMAGE", "图像服务返回了空文件。");
    }
  } else if (item.url) {
    buffer = await downloadResult(item.url, timeoutMs);
  } else {
    throw new AppError(502, "EMPTY_UPSTREAM_IMAGE", "图像服务返回的数据中没有图片。");
  }

  return {
    buffer,
    revisedPrompt: cleanDetail(item.revised_prompt, provider.apiKey),
  };
}
