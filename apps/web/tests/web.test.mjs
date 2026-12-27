import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { once } from "node:events";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { pathToFileURL } from "node:url";
import path from "node:path";
import { DatabaseSync } from "node:sqlite";
import { test } from "node:test";
import { setTimeout as delay } from "node:timers/promises";
import sharp from "sharp";

const host = "127.0.0.1";
const key = "test-key-never-returned";
const model = "mock-image";
const now = "2025-01-01T00:00:00.000Z";
const request = { prompt: "雪中车站", ratio: "1:1", resolution: "1k", quality: "auto", model, referenceIds: [] };

async function listen(server) {
  server.listen(0, host);
  await once(server, "listening");
  return server.address().port;
}

async function until(check, description) {
  const deadline = Date.now() + 8_000;
  do {
    const result = await check();
    if (result) return result;
    await delay(35);
  } while (Date.now() < deadline);
  assert.fail(`Timed out: ${description}`);
}

function reply(response, status, payload) {
  if (response.destroyed) return;
  response.writeHead(status, { "Content-Type": "application/json" });
  response.end(JSON.stringify(payload));
}

test("Bundled gallery index contains only public catalog fields and needs no WAL files", () => {
  const catalog = new DatabaseSync("resources/gallery/pose-gallery.sqlite", { readOnly: true });
  try {
    assert.equal(catalog.prepare("PRAGMA quick_check").get().quick_check, "ok");
    assert.equal(catalog.prepare("PRAGMA journal_mode").get().journal_mode, "delete");
    const columns = (table) => catalog.prepare("SELECT name FROM pragma_table_info(?)").all(table).map(({ name }) => name);
    assert.deepEqual(columns("gallery_source"), ["id", "public_base_url", "object_prefix"]);
    assert.deepEqual(columns("gallery_asset"), ["relative_path", "collection", "variant", "content_type", "byte_size", "sha256"]);
  } finally {
    catalog.close();
  }
});

test("Web migration, independent RPM windows, durable jobs and gallery with a local upstream", { timeout: 30_000 }, async (t) => {
  const dir = await mkdtemp(path.join(tmpdir(), "iris-web-test-"));
  const png = await sharp({ create: { width: 16, height: 16, channels: 3, background: "orange" } }).png().toBuffer();
  const success = (res) => reply(res, 200, { data: [{ b64_json: png.toString("base64") }] });
  const calls = [];
  const held = new Map();
  const downloads = [];
  const mock = createServer(async (req, res) => {
    if (req.url === "/slow-download.png") {
      downloads.push(req.headers.authorization);
      res.writeHead(200, { "Content-Type": "image/png" });
      res.write(png.subarray(0, 8)); // Leave the body incomplete after sending response headers.
      return;
    }
    if (req.url.endsWith("/probe-failure/models")) {
      return reply(res, 401, { error: { message: `Unauthorized ${key}` } });
    }
    if (req.url.endsWith("/models")) {
      return reply(res, 200, { data: [{ id: model, supported_endpoint_types: ["image-generation"] }] });
    }
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const body = Buffer.concat(chunks).toString("utf8");
    const text = req.url.endsWith("/edits") ? "edit" : JSON.parse(body).prompt;
    calls.push({ url: req.url, text, body, authorization: req.headers.authorization });
    if (text.startsWith("hold")) return held.set(text, res);
    if (text === "slow-response") {
      res.writeHead(200, { "Content-Type": "application/json" });
      res.write('{"data":');
      return;
    }
    if (text === "slow-download") {
      return reply(res, 200, { data: [{ url: `http://${host}:${mock.address().port}/slow-download.png` }] });
    }
    if (text === "use-default-timeout") {
      await delay(1250);
      return success(res);
    }
    if (text === "bad-key" && calls.filter((call) => call.text === text).length === 1) {
      return reply(res, 401, { error: { message: `Unauthorized ${key}` } });
    }
    if (text === "upstream-error") return reply(res, 503, { error: { message: "Temporarily unavailable" } });
    success(res);
  });
  const mockUrl = `http://${host}:${await listen(mock)}`;
  let server;
  async function stop() {
    if (!server || server.exitCode !== null || server.signalCode !== null) return;
    const exited = once(server, "exit");
    server.kill();
    await exited;
  }
  t.after(async () => {
    await stop();
    mock.closeAllConnections();
    await new Promise((resolve) => mock.close(resolve));
    const target = path.resolve(dir);
    assert.equal(path.dirname(target), path.resolve(tmpdir()));
    assert.match(path.basename(target), /^iris-web-test-/);
    await rm(target, { recursive: true, force: true });
  });
  const placeholder = createServer();
  const port = await listen(placeholder);
  await new Promise((resolve) => placeholder.close(resolve));
  const base = `http://${host}:${port}`;
  let logs = "";

  async function start(galleryIndex = "") {
    server = spawn(process.execPath, ["dist-server/index.js"], {
      env: { ...process.env, HOST: host, PORT: String(port), DATA_DIR: dir, OPENAI_API_KEY: "",
        OPENAI_IMAGE_EDIT_FIELD: "image[]", API_TIMEOUT_MS: "20000", GALLERY_INDEX_PATH: galleryIndex, GALLERY_METADATA_DIR: "" },
    });
    server.stdout.on("data", (data) => { logs += String(data); });
    server.stderr.on("data", (data) => { logs += String(data); });
    await until(async () => (await fetch(`${base}/api/config`).catch(() => null))?.ok, `server startup\n${logs}`);
  }

  async function api(url, status, { method = "GET", body, form, signal } = {}) {
    const response = await fetch(`${base}${url}`, { method, signal,
      ...(form ? { body: form } : body ? { headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) } : {}) });
    const content = await response.text();
    assert.equal(response.status, status, content);
    assert.ok(!content.includes(key), "API response must not echo the stored key");
    return content ? JSON.parse(content) : undefined;
  }
  const studio = () => api("/api/studio", 200);
  const getSession = async (id = "current") => (await studio()).sessions.find((session) => session.id === id);
  const assistant = async (id, sessionId) => (await getSession(sessionId))?.messages.find((msg) => msg.id === `a:${id}`);
  const waitStatus = (id, status, sessionId) => until(async () => (await assistant(id, sessionId))?.status === status, `${id}: ${status}`);
  const submit = (submissionId, providerId, extra = {}) => api("/api/generate", 202, { method: "POST", body: {
    ...request, sessionId: "current", submissionId, providerId, batchSize: 1, ...extra,
  } });

  const legacyReference = { id: "legacy-ref", filename: "legacy-ref.png", mimeType: "image/png", width: 16, height: 16, createdAt: now };
  const legacyImage = { ...request, id: "legacy-img", filename: "legacy-img.png", mimeType: "image/png", bytes: png.length,
    width: 16, height: 16, size: "16x16", favorite: true, references: [legacyReference], createdAt: now };
  const legacyProvider = { id: "legacy-A", name: "供应商 A", baseUrl: `${mockUrl}/a`, apiKey: key,
    enabled: true, models: [{ id: model }], createdAt: now, updatedAt: now };
  for (const [name, records] of [["providers", [legacyProvider]], ["references", [legacyReference]], ["images", [legacyImage]]]) {
    await writeFile(path.join(dir, `${name}.json`), JSON.stringify(records));
  }
  await mkdir(path.join(dir, "images"));
  await mkdir(path.join(dir, "references"));
  await writeFile(path.join(dir, "images", legacyImage.filename), png);
  await writeFile(path.join(dir, "references", legacyReference.filename), png);

  await start();
  // Only inspect the bundled catalog; tests must not fetch the remote image bytes.
  for (const category of ["person", "pose", "costume"]) {
    const listed = await api(`/api/gallery/materials?category=${category}`, 200);
    assert.equal(listed.builtinStatus, "ready");
    assert.ok(listed.total > 0, `missing bundled ${category} materials`);
    const item = listed.groups[0].variants[0];
    assert.equal(item.source, "builtin");
    assert.equal(new URL(item.thumbnailUrl).protocol, "https:");
  }
  const depth = await api("/api/gallery/materials?category=pose&poseImage=depth", 200);
  assert.ok(depth.groups[0].variants.some((item) => item.poseImage === "depth"));
  assert.equal((await api("/api/gallery/materials?category=person&localOnly=true", 200)).total, 0);
  const { providers: [a] } = await api("/api/providers", 200);
  assert.equal(a.rpm, 3);
  assert.equal(a.timeoutSeconds, null);
  await stop();
  const v1 = new DatabaseSync(path.join(dir, "iris.sqlite"));
  // Recreate the previous schema with populated provider and media tables.
  v1.exec("DROP TABLE gallery_reference_cache; DROP TABLE gallery_materials; DROP TABLE creative_settings; ALTER TABLE providers DROP COLUMN timeoutSeconds; PRAGMA user_version = 1");
  v1.close();
  await start(path.resolve("resources/gallery/pose-gallery.sqlite"));
  const partial = await api("/api/gallery/materials?category=person", 200);
  assert.equal(partial.builtinStatus, "unavailable", "partial overrides must not mix catalogs");
  assert.equal(partial.total, 0);
  assert.deepEqual((await api("/api/providers", 200)).providers, [a]);
  await stop();
  const gallery = new DatabaseSync(path.join(dir, "iris.sqlite"));
  assert.equal(gallery.prepare("PRAGMA user_version").get().user_version, 7);
  const savedConfig = JSON.stringify({ activeTemplateId: "sample", styles: [],
    templates: [{ id: "sample", name: "Sample", body: "Sample prompt" }] });
  gallery.prepare("INSERT INTO creative_settings VALUES (1, 42, ?)").run(savedConfig);
  gallery.prepare("INSERT INTO gallery_materials VALUES (?, 'pose', 'Pose', '')").run(legacyReference.id);
  gallery.prepare("INSERT INTO gallery_reference_cache VALUES ('sample', ?)").run(legacyReference.id);
  gallery.close();
  await start();
  assert.deepEqual((await api("/api/providers", 200)).providers, [a]);
  const { items: [imported] } = await api("/api/images?favorite=1&q=" + encodeURIComponent("雪中"), 200);
  assert.equal(imported.references[0].id, legacyReference.id);
  assert.equal((await fetch(`${base}${imported.url}`)).status, 200);
  const legacySession = { id: "old-chat", title: "旧创作", createdAt: now, updatedAt: now, messages: [
    { id: "old-user", role: "user", text: request.prompt, references: [legacyReference], createdAt: now },
    { id: "old-assistant", role: "assistant", status: "done", image: legacyImage, request, createdAt: now },
    { id: "old-running", role: "assistant", status: "generating", request, createdAt: now },
  ] };
  await api("/api/studio/import", 204, { method: "POST", body: legacySession });
  await api("/api/studio/import", 204, { method: "POST", body: legacySession });
  const restored = await getSession("old-chat");
  assert.equal(restored.messages[1].items[0].image.id, imported.id);
  assert.equal(restored.messages[2].items[0].status, "error");
  await api("/api/sessions/old-chat", 204, { method: "PATCH", body: { title: "已重命名" } });
  assert.equal((await getSession("old-chat")).updatedAt, now);
  await api("/api/sessions/old-chat", 204, { method: "DELETE" });
  await api("/api/studio/import", 204, { method: "POST", body: legacySession });
  assert.equal(await getSession("old-chat"), undefined);

  await api(`/api/providers/${a.id}`, 400, { method: "PATCH", body: { ...a, rpm: 0 } });
  await api(`/api/providers/${a.id}`, 200, { method: "PATCH", body: { ...a, rpm: 1 } });
  const { provider: b } = await api("/api/providers", 201, { method: "POST", body: {
    name: "供应商 B", baseUrl: `${mockUrl}/b`, rpm: 20, apiKey: key, models: [{ id: model }],
  } });
  const config = await api("/api/config", 200);
  assert.deepEqual(config.models.map(({ providerId }) => providerId), [a.id, b.id]);
  assert.equal((await api("/api/providers/probe", 200, { method: "POST", body: { providerId: b.id, baseUrl: b.baseUrl } })).imageModelCount, 1);

  const probeFailure = await api("/api/providers/probe", 502, { method: "POST", body: {
    baseUrl: `${mockUrl}/probe-failure`, apiKey: `Bearer ${key}`,
  } });
  assert.equal(probeFailure.error.code, "PROBE_AUTH_FAILED");

  await submit("one", a.id, { prompt: "hold-one", batchSize: 2 });
  await until(() => held.has("hold-one"), "first upstream request");
  await submit("one", a.id, { prompt: "hold-one", batchSize: 2 });
  await submit("two", a.id, { prompt: "second" });
  await submit("three", b.id, { prompt: "hold-three", resolution: "4k" });
  await until(() => held.has("hold-three"), "B starts while A is saturated");
  assert.equal(JSON.parse(calls.find((call) => call.text === "hold-three").body).size, "4096x4096");
  let state = await studio();
  assert.deepEqual(state.active.map(({ providerName, status }) => [providerName, status]), [
    [a.name, "generating"], [b.name, "generating"], [a.name, "queued"], [a.name, "queued"],
  ]);
  assert.equal((await assistant("one")).items.length, 2);
  await api(`/api/studio?revision=${state.revision}`, 204);

  // The submission client is already gone; nothing needs to keep its HTTP connection open.
  success(held.get("hold-three"));
  await waitStatus("three", "done");
  const image = (await assistant("three")).items[0].image;
  await api(`/api/images/${image.id}`, 200, { method: "PATCH", body: { favorite: true } });
  assert.equal((await assistant("three")).items[0].image.favorite, true);
  await api(`/api/images/${image.id}`, 200, { method: "DELETE" });
  await waitStatus("three", "error");
  assert.equal((await fetch(`${base}${image.url}`)).status, 404);

  const data = new FormData();
  data.append("files", new Blob([png], { type: "image/png" }), "reference.png");
  const { references: [ref] } = await api("/api/references", 201, { method: "POST", form: data });
  await submit("edited", b.id, { ratio: "9:16", resolution: "4k", referenceIds: [ref.id] });
  await waitStatus("edited", "done");
  const edit = calls.find((call) => call.text === "edit");
  assert.match(edit.body, /name="size"\r\n\r\n2304x4096\r\n/);
  assert.match(edit.url, /\/b\/images\/edits$/);
  assert.match(edit.body, /name="image\[\]"/);
  assert.equal(edit.authorization, `Bearer ${key}`);
  assert.equal((await assistant("edited")).items[0].image.references[0].id, ref.id);

  await submit("auth", b.id, { prompt: "bad-key" });
  await waitStatus("auth", "error");
  assert.match((await assistant("auth")).items[0].error.message, /鉴权失败/);
  await api("/api/sessions/current/messages/a%3Aauth/jobs/1/retry", 202, { method: "POST" });
  await waitStatus("auth", "done");
  await submit("failure", b.id, { prompt: "upstream-error" });
  await waitStatus("failure", "error");
  assert.match((await assistant("failure")).items[0].error.message, /暂时不可用/);

  await stop();
  await start();
  assert.equal((await assistant("one")).items[0].status, "error");
  assert.equal((await assistant("one")).items[1].status, "queued");
  assert.equal((await assistant("two")).status, "queued");
  assert.equal(calls.filter((call) => call.url.includes("/a/")).length, 1, "restart must preserve usage and not silently replay a running attempt");
  // Advance only the persisted window for A; FIFO dispatch makes the older pending batch item win.
  const sqlite = new DatabaseSync(path.join(dir, "iris.sqlite"));
  sqlite.prepare("UPDATE provider_dispatches SET startedMs = ? WHERE providerId = ?").run(Date.now() - 60_000, a.id);
  sqlite.close();
  held.delete("hold-one");
  await until(() => held.has("hold-one"), "next slot goes to older batch item");
  assert.equal((await assistant("two")).status, "queued");
  await api(`/api/providers/${a.id}`, 200, { method: "PATCH", body: { ...a, rpm: 1, enabled: false } });
  await waitStatus("two", "error");
  assert.match((await assistant("two")).items[0].error.message, /停用/);
  await api(`/api/providers/${a.id}`, 200, { method: "DELETE" });
  success(held.get("hold-one"));
  await until(async () => (await assistant("one")).items[1].status === "done", "already started job completes after provider deletion");
  assert.equal((await assistant("one")).items[1].image.providerName, a.name);
  assert.ok(!(await api("/api/providers", 200)).providers.some(({ id }) => id === a.id));
  assert.equal(JSON.parse(await readFile(path.join(dir, "providers.json"), "utf8"))[0].id, a.id);
  const timeoutProviderInput = {
    name: "超时测试", baseUrl: `${mockUrl}/timeout`, rpm: 10, apiKey: key, models: [{ id: model }],
  };
  for (const timeoutSeconds of [0, 901, 1.5, "1"]) {
    const invalid = await api("/api/providers", 400, { method: "POST", body: { ...timeoutProviderInput, timeoutSeconds } });
    assert.equal(invalid.error.code, "INVALID_PROVIDER_TIMEOUT");
  }
  const { provider: timed } = await api("/api/providers", 201, { method: "POST", body: { ...timeoutProviderInput, timeoutSeconds: 1 } });
  assert.equal(timed.timeoutSeconds, 1);
  const providerUrl = `/api/providers/${timed.id}`;
  const unchanged = await api(providerUrl, 200, { method: "PATCH", body: timeoutProviderInput });
  assert.equal(unchanged.provider.timeoutSeconds, 1, "omitting the field preserves the override");
  await stop();
  await start();
  const afterRestart = (await api("/api/providers", 200)).providers.find(({ id }) => id === timed.id);
  assert.equal(afterRestart.timeoutSeconds, 1);
  assert.ok(!JSON.stringify(await api("/api/config", 200)).includes("timeoutSeconds"));
  await submit("response-timeout", timed.id, { prompt: "slow-response" });
  await submit("download-timeout", timed.id, { prompt: "slow-download" });
  await waitStatus("response-timeout", "error");
  await waitStatus("download-timeout", "error");
  assert.match((await assistant("response-timeout")).items[0].error.message, /^图像服务响应超时/);
  assert.match((await assistant("download-timeout")).items[0].error.message, /^下载生成图片超时/);
  assert.equal(calls.filter(({ text }) => text === "slow-response").length, 1);
  assert.equal(calls.filter(({ text }) => text === "slow-download").length, 1);
  assert.deepEqual(downloads, [undefined], "result downloads do not reuse provider credentials");

  const cleared = await api(providerUrl, 200, { method: "PATCH", body: { ...timeoutProviderInput, timeoutSeconds: null } });
  assert.equal(cleared.provider.timeoutSeconds, null);
  await submit("use-default-timeout", timed.id, { prompt: "use-default-timeout" });
  await waitStatus("use-default-timeout", "done");
  assert.ok(!logs.includes(key));

  await stop();
  const reopened = new DatabaseSync(path.join(dir, "iris.sqlite"));
  assert.equal(reopened.prepare("PRAGMA user_version").get().user_version, 7);
  assert.equal(reopened.prepare("SELECT name FROM gallery_materials WHERE id = ?").get(legacyReference.id).name, "Pose");
  assert.equal(reopened.prepare("SELECT referenceId FROM gallery_reference_cache").get().referenceId, legacyReference.id);
  assert.deepEqual({ ...reopened.prepare("SELECT revision, config FROM creative_settings").get() },
    { revision: 42, config: savedConfig });
  function assertStartupRejected(reason) {
    const child = spawnSync(process.execPath, ["dist-server/index.js"], {
      env: { ...process.env, HOST: host, PORT: String(port), DATA_DIR: dir, OPENAI_API_KEY: "" },
      encoding: "utf8", timeout: 3000,
    });
    assert.equal(child.status, 1);
    assert.match(child.stderr, reason);
  }
  reopened.exec("PRAGMA user_version = 8");
  reopened.close();
  assertStartupRejected(/Unsupported Iris database schema version: 8/);
  const incomplete = new DatabaseSync(path.join(dir, "iris.sqlite"));
  incomplete.exec("PRAGMA user_version = 7; DROP TABLE gallery_materials");
  incomplete.close();
  assertStartupRejected(/missing gallery tables/);
});

test("Material gallery persists local uploads and settings; preparation only stages editable references", { timeout: 30_000 }, async (t) => {
  const dir = await mkdtemp(path.join(tmpdir(), "iris-web-test-"));
  const png = await sharp({ create: { width: 19, height: 17, channels: 3, background: "blue" } }).png().toBuffer();
  const depth = await sharp(png).webp().toBuffer();
  const sha256 = createHash("sha256").update(png).digest("hex");
  const providerCalls = [];
  const mock = createServer(async (req, res) => {
    const parts = [];
    for await (const chunk of req) parts.push(chunk);
    providerCalls.push({ url: req.url, body: Buffer.concat(parts).toString(), authorization: req.headers.authorization });
    reply(res, 200, { data: [{ b64_json: png.toString("base64") }] });
  });
  const mockPort = await listen(mock);
  const metadata = path.join(dir, "catalog");
  const catalogPath = path.join(dir, "catalog.sqlite");
  const preload = path.join(dir, "fetch-fixture.mjs");
  const catalog = new DatabaseSync(catalogPath);
  catalog.exec(`CREATE TABLE gallery_source (id INTEGER PRIMARY KEY, public_base_url TEXT, object_prefix TEXT);
    INSERT INTO gallery_source VALUES (1, 'https://gallery.example.test/media', 'iris/gallery/');
    CREATE TABLE gallery_asset (relative_path TEXT, collection TEXT, variant TEXT, content_type TEXT, byte_size INTEGER, sha256 TEXT);`);
  const front = "img/测试 #.png";
  const paginationFixtures = Array.from({ length: 36 }, (_, i) => ({ 标题: `分页合成人像${i}`, 原图: `img/portrait/page-${i}.png` }));
  const listedAssets = [
    [front, "pose"], ["img/overhead.png", "pose"], ["img/sensitive.png", "pose"], ["img/bad.png", "pose"], ["img/side.png", "pose"],
    ["thumbs/测试 #.png", "pose"], ["img/depth/测试 #.webp", "pose_depth"], ["thumbs/depth/测试 #.webp", "pose_depth"],
    ["img/depth/overhead.webp", "pose_depth"], ["img/portrait/test.png", "portrait"],
    ["img/costumes/shisei/front.png", "costume_shisei"], ["img/costumes/shisei/back.png", "costume_shisei"],
    ...paginationFixtures.map(({ 原图 }) => [原图, "portrait"]),
  ];
  for (const [relative, collection] of listedAssets) {
    const data = collection === "pose_depth" ? depth : png;
    catalog.prepare("INSERT INTO gallery_asset VALUES (?, ?, ?, ?, ?, ?)").run(relative, collection,
      relative.startsWith("thumbs/") ? "thumbnail" : "image", collection === "pose_depth" ? "image/webp" : "image/png",
      data.length, relative === "img/bad.png" ? "0".repeat(64) : createHash("sha256").update(data).digest("hex"));
  }
  catalog.close();
  await mkdir(metadata);
  await Promise.all([
    ["pose-zh.json", [
      { 姿势编号: "P001", 姿势名称: "托腮", 体系: "上半身单人", 角度: "正面", 分类: "坐姿", 原图: front, 缩略图: "thumbs/测试 #.png" },
      { 姿势编号: "P001", 姿势名称: "托腮", 体系: "上半身单人", 角度: "俯视", 分类: "坐姿", 原图: "img/overhead.png" },
      { 姿势名称: "原图库曾隐藏", 体系: "双人缠绵", 角度: "正面", 原图: "img/sensitive.png" },
      { 姿势名称: "坏图", 角度: "正面", 原图: "img/bad.png" },
      { 姿势名称: "仅侧面的动作", 角度: "侧面", 原图: "img/side.png" },
    ]], ["costume-zh.json", []], ["costume-shisei-zh.json", [
      { id: "sample", 服装名称: "测试衣装", 分类: "中国历代", 标签: ["织物"], views: [
        { label: "正面", 原图: "img/costumes/shisei/front.png" }, { label: "背面", 原图: "img/costumes/shisei/back.png" },
      ] },
    ]], ["portrait-zh.json", [
      { id: "portrait-test", 标题: "短发样张", 分区: "正脸参考", 发长: "短发", 发型名称: "波波头", 原图: "img/portrait/test.png" },
      ...paginationFixtures,
    ]],
  ].map(([name, entries]) => writeFile(path.join(metadata, name), JSON.stringify(entries))));
  await writeFile(preload, `const realFetch = globalThis.fetch;
    globalThis.fetch = (url, options) => {
      if (typeof url !== 'string' || !url.startsWith('https://gallery.example.test/')) return realFetch(url, options);
      if (options.headers || options.redirect !== 'error') throw new Error('Unexpected gallery request options');
      if (!url.startsWith('https://gallery.example.test/media/iris/gallery/img/')) throw new Error('Unjoined gallery key');
      console.log('[gallery-fixture] original requested');
      const isDepth = url.includes('/depth/');
      const data = isDepth ? '${depth.toString("base64")}' : '${png.toString("base64")}';
      return Promise.resolve(new Response(Buffer.from(data, 'base64'), { headers: { 'content-type': isDepth ? 'image/webp' : 'image/png' } }));
    };`);
  let server;
  async function stop() {
    if (!server || server.exitCode !== null || server.signalCode !== null) return;
    const exited = once(server, "exit"); server.kill(); await exited;
  }
  t.after(async () => {
    await stop();
    mock.closeAllConnections();
    await new Promise((resolve) => mock.close(resolve));
    const target = path.resolve(dir);
    assert.equal(path.dirname(target), path.resolve(tmpdir()));
    assert.match(path.basename(target), /^iris-web-test-/);
    await rm(target, { recursive: true, force: true });
  });
  const placeholder = createServer();
  const port = await listen(placeholder);
  await new Promise((resolve) => placeholder.close(resolve));
  const base = `http://${host}:${port}`;
  let logs = "";
  async function start() {
    server = spawn(process.execPath, ["--import", pathToFileURL(preload).href, "dist-server/index.js"], { env: { ...process.env,
      HOST: host, PORT: String(port), DATA_DIR: dir, OPENAI_API_KEY: "", GALLERY_INDEX_PATH: catalogPath, GALLERY_METADATA_DIR: metadata } });
    for (const stream of [server.stdout, server.stderr]) stream.on("data", (data) => { logs += String(data); });
    await until(async () => (await fetch(`${base}/api/config`).catch(() => null))?.ok, "gallery server startup");
  }
  async function api(url, status = 200, body, method = body ? "POST" : "GET") {
    const response = await fetch(`${base}${url}`, { method, ...(body instanceof FormData ? { body }
      : body ? { headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) } : {}) });
    const payload = response.status === 204 ? null : await response.json();
    assert.equal(response.status, status, JSON.stringify(payload));
    assert.ok(!JSON.stringify(payload).includes(key));
    return payload;
  }
  async function upload(category, name, description) {
    const form = new FormData();
    form.set("category", category); form.set("name", name); form.set("description", description);
    form.set("file", new Blob([png], { type: "image/png" }), "fixture.png");
    return api("/api/gallery/materials", 201, form);
  }

  await start();
  const fresh = await api("/api/creative-settings");
  assert.equal(fresh.styles.length, 11);
  assert.equal(fresh.styles[0].name, "写实人像写真");
  assert.match(fresh.styles.find(({ id }) => id === "manga").description, /日本黑白漫画原稿风格/);
  const defaultBody = [
    "请根据提供的 3 张参考图，生成一张完整的真实人物照片：",
    "• 人物：保持${person.image}中人物的脸型、五官、发型和发色一致，所有裸露皮肤与脸部肤色统一。",
    "• 服装：穿上${costume.image}中的整套服装和配饰（${costume.instruction}），颜色、款式和面料以参考图为准。",
    "• 姿势：按照${pose.image}中的动作和镜头角度摆姿势（${pose.instruction}），不复制姿势图中人物或模型的外观。",
    "• 风格：${style.instruction}。人物比例协调，手部与五官自然，光影统一。",
    "画面中没有任何文字、标志或水印。",
  ];
  assert.equal(fresh.templates[0].body, defaultBody.join("\n"));
  await stop();
  const old = new DatabaseSync(path.join(dir, "iris.sqlite"));
  const legacy = {
    activeTemplateId: "kept", templates: [
      { id: "kept", name: "我的旧模板", body: "自定义 ${pose.description}" },
      { id: "reference-scene", name: "按参考图创作", body: "请结合参考图创作一张构图自然、细节清晰的独立画面。\n${person.instruction}\n${pose.instruction}\n${costume.instruction}\n${style.instruction}" },
    ], styles: [
      { id: "portrait-photo", name: "写实人像", description: "自然柔和的光线，真实的肌肤和织物纹理，85mm 人像摄影质感。" },
      { id: "editorial", name: "保留我改过的画风", description: "手调颜色" },
    ],
  };
  old.exec("ALTER TABLE gallery_reference_cache RENAME COLUMN cacheKey TO sha256; PRAGMA user_version = 3");
  old.prepare("INSERT INTO creative_settings VALUES (1, 7, ?)").run(JSON.stringify(legacy));
  old.prepare("INSERT INTO image_references VALUES ('old-cached-ref', 'old-cache.png', 'image/png', 19, 17, '旧引用', ?)").run(now);
  old.prepare("INSERT INTO gallery_reference_cache VALUES (?, 'old-cached-ref')").run(sha256);
  old.close();
  await writeFile(path.join(dir, "references", "old-cache.png"), png);
  await start();
  const defaults = await api("/api/creative-settings");
  assert.equal(defaults.revision, 8);
  assert.equal(defaults.activeTemplateId, "kept");
  assert.deepEqual(defaults.templates[0], legacy.templates[0]);
  assert.deepEqual(defaults.templates[1], fresh.templates[0]);
  assert.equal(defaults.styles[0].name, "写实人像写真");
  assert.deepEqual(defaults.styles[1], legacy.styles[1]);
  assert.ok(!defaults.styles.some(({ id }) => id === "film"), "a previously removed preset stays removed");
  assert.ok(defaults.styles.some(({ id }) => id === "manga"), "new source presets are present");
  assert.equal((await fetch(`${base}/files/references/old-cache.png`)).status, 200);
  const reopened = new DatabaseSync(path.join(dir, "iris.sqlite"), { readOnly: true });
  assert.equal(reopened.prepare("PRAGMA user_version").get().user_version, 7);
  assert.deepEqual(reopened.prepare("PRAGMA table_info(gallery_reference_cache)").all().map(({ name }) => name), ["cacheKey", "referenceId"]);
  assert.equal(reopened.prepare("SELECT COUNT(*) AS n FROM gallery_reference_cache").get().n, 0);
  assert.equal(reopened.prepare("SELECT COUNT(*) AS n FROM image_references WHERE id = 'old-cached-ref'").get().n, 1);
  reopened.close();

  // Upgrade an edited v4 template without changing literal text or inline placeholders.
  await stop();
  const v4 = new DatabaseSync(path.join(dir, "iris.sqlite"));
  const v4Body = "手写标题\r\n  ${person.instruction}\r\n姿势（${pose.instruction}）\r\n${style.instruction}";
  const { revision: v4Revision, ...v4Config } = defaults;
  v4Config.templates = v4Config.templates.map((template) => template.id === "kept" ? { ...template, body: v4Body } : template);
  v4.exec("PRAGMA user_version = 4");
  v4.prepare("UPDATE creative_settings SET config = ? WHERE id = 1").run(JSON.stringify(v4Config));
  v4.close();
  await start();
  const fromV4 = await api("/api/creative-settings");
  assert.equal(fromV4.revision, v4Revision + 1);
  assert.equal(fromV4.templates[0].body, ["手写标题", `  ${defaultBody[1]}`, "姿势（${pose.instruction}）", defaultBody[4]].join("\r\n"));

  await stop();
  const v5 = new DatabaseSync(path.join(dir, "iris.sqlite"));
  const { revision: v5Revision, ...v5Config } = fromV4;
  v5Config.templates = v5Config.templates.map((template) => ({ ...template, body: template.id === "kept"
    ? "先写我的内容。\r\n${person.line}\r\n$pose.line\r\n${costume.line}\r\n${style.line}\r\n${pose.instruction}"
    : "${recipe.intro}\n${person.line}\n${costume.line}\n${pose.line}\n${recipe.faceless}\n${style.line}\n画面中没有任何文字、标志或水印。" }));
  v5.exec("PRAGMA user_version = 5");
  v5.prepare("UPDATE creative_settings SET config = ? WHERE id = 1").run(JSON.stringify(v5Config));
  v5.close();
  await start();
  const fromV5 = await api("/api/creative-settings");
  assert.equal(fromV5.revision, v5Revision + 1);
  assert.equal(fromV5.activeTemplateId, "kept");
  assert.equal(fromV5.templates[0].body, ["先写我的内容。", defaultBody[1], defaultBody[3], defaultBody[2], defaultBody[4], "${pose.instruction}"].join("\r\n"));
  assert.deepEqual(fromV5.templates[1], fresh.templates[0]);
  assert.deepEqual(fromV5.styles, fromV4.styles);

  await stop();
  const v6 = new DatabaseSync(path.join(dir, "iris.sqlite"));
  const { revision: v6Revision, ...v6Config } = fromV5;
  const introLines = ["我的开头", "${ recipe.intro }", "姿势：${pose.instruction}", "${recipe.faceless}", "备用开场：$recipe.intro"];
  v6Config.templates = v6Config.templates.map((template) => template.id === "kept" ? { ...template, body: introLines.join("\r\n") } : template);
  v6.exec("PRAGMA user_version = 6");
  v6.prepare("UPDATE creative_settings SET config = ? WHERE id = 1").run(JSON.stringify(v6Config));
  v6.close();
  await start();
  const migrated = await api("/api/creative-settings");
  assert.equal(migrated.revision, v6Revision + 1);
  assert.equal(migrated.activeTemplateId, "kept");
  assert.equal(migrated.templates[0].body, [introLines[0], defaultBody[0], introLines[2], introLines[3], `备用开场：${defaultBody[0]}`].join("\r\n"));
  assert.deepEqual(migrated.templates[1], fresh.templates[0]);
  assert.deepEqual(migrated.styles, fromV5.styles);

  const safe = await api("/api/gallery/materials?category=pose");
  assert.equal(safe.total, 2);
  assert.ok(!safe.options.system.includes("双人缠绵"));
  const listed = await api("/api/gallery/materials?category=pose&adult=true");
  const hidden = listed.groups[1];
  const filtered = await api("/api/gallery/search?category=pose", 200, {
    favorites: [hidden.id], restore: [hidden.defaultId, listed.groups[0].defaultId],
  });
  assert.equal(filtered.total, 0);
  assert.equal(filtered.restored.length, 1);
  assert.equal(filtered.restored[0].length, 4);
  assert.equal(listed.builtinStatus, "ready");
  assert.equal(listed.total, 3);
  assert.ok(listed.groups.some(({ name }) => name === "原图库曾隐藏"));
  const [group, , badGroup] = listed.groups;
  const pose = group.variants.find(({ id }) => id === group.defaultId);
  const bad = badGroup.variants[0];
  assert.equal(group.variants.length, 4, "each view supplies its model and depth image");
  assert.equal(group.code, "P001");
  assert.deepEqual(group.details, { system: ["上半身单人"], classification: ["坐姿"] });
  assert.deepEqual(listed.options.view, ["正面", "俯视", "侧面"]);
  const sideList = await api(`/api/gallery/materials?category=pose&view=${encodeURIComponent("侧面")}`);
  assert.deepEqual(sideList.groups.map(({ name }) => name), ["仅侧面的动作"]);
  assert.equal(pose.thumbnailUrl, "https://gallery.example.test/media/iris/gallery/thumbs/%E6%B5%8B%E8%AF%95%20%23.png");
  assert.equal(pose.originalUrl, "https://gallery.example.test/media/iris/gallery/img/%E6%B5%8B%E8%AF%95%20%23.png");
  const depthList = await api(`/api/gallery/materials?${new URLSearchParams({ category: "pose", system: "上半身单人", classification: "坐姿", view: "俯视", poseImage: "depth" })}`);
  assert.equal(depthList.total, 1);
  const depthMatch = depthList.groups[0].variants.find(({ id }) => id === depthList.groups[0].defaultId);
  assert.equal(depthMatch.poseImage, "depth");
  assert.equal(depthMatch.view, "俯视");
  const headshot = await api(`/api/gallery/materials?${new URLSearchParams({ category: "person", section: "正脸参考", hairLength: "短发", hairStyle: "波波头" })}`);
  assert.equal(headshot.total, 1);
  assert.deepEqual(headshot.groups[0].details, { section: ["正脸参考"], hairLength: ["短发"], hairStyle: ["波波头"] });
  const dress = await api(`/api/gallery/materials?${new URLSearchParams({ category: "costume", collection: "Shisei 中国历代服饰", classification: "中国历代", tag: "织物", view: "背面" })}`);
  assert.equal(dress.total, 1);
  assert.deepEqual(dress.groups[0].details.tag, ["织物"]);
  assert.equal(dress.groups[0].variants.find(({ id }) => id === dress.groups[0].defaultId).view, "背面");
  assert.match((await fetch(`${base}/api/health`)).headers.get("content-security-policy"), /img-src[^;]+https:\/\/gallery\.example\.test;/);
  assert.equal(pose.view, "正面");
  const pageUrl = `/api/gallery/materials?category=person&q=${encodeURIComponent("分页合成人像")}`;
  const pageOne = await api(pageUrl);
  assert.equal((await api(pageUrl + "&pageSize=12")).groups.length, 12);
  await api(pageUrl + "&pageSize=13", 400);
  const pageTwo = await api(`${pageUrl}&offset=35`);
  const favorites = await api("/api/gallery/search?category=person", 200, { favorites: [pageTwo.groups[0].id] });
  assert.deepEqual(favorites.groups, pageTwo.groups);
  assert.equal(pageOne.total, 36);
  assert.equal(pageOne.groups.length, 35);
  assert.equal(pageTwo.groups.length, 1);
  assert.ok(!pageOne.groups.some(({ id }) => id === pageTwo.groups[0].id));
  await api("/api/gallery/materials?category=unknown", 400);
  await api("/api/gallery/materials?category=pose&poseImage=invalid", 400);
  const person = await upload("person", "我的人物", "短发，金丝眼镜");
  const costume = await upload("costume", "自制外套", "深绿羊毛");
  const ownPose = await upload("pose", "自有动作", "跑步");
  assert.deepEqual((await api("/api/gallery/materials?category=pose&localOnly=true")).groups[0].variants, [ownPose]);
  assert.deepEqual((await api(`/api/gallery/materials?category=person&localOnly=true&q=${encodeURIComponent("金丝")}`)).groups[0].variants, [person]);
  assert.equal((await api("/api/gallery/materials?category=costume&localOnly=true")).total, 1);
  const served = await fetch(`${base}${person.thumbnailUrl}`);
  assert.deepEqual(Buffer.from(await served.arrayBuffer()), png);

  const partialPlan = await api("/api/gallery/plan", 200, { materialIds: [pose.id, costume.id], styleId: null });
  assert.ok(partialPlan.prompt.startsWith(`我的开头\n${defaultBody[0]}\n姿势：托腮 · 正面`));
  assert.match(partialPlan.prompt, /无脸展示/);

  const sourceSettings = await api("/api/creative-settings", 200, { ...migrated, activeTemplateId: "reference-scene" }, "PUT");
  const sample = await api("/api/gallery/prepare", 200, { materialIds: [costume.id, depthMatch.id, person.id], styleId: "portrait-photo" });
  assert.match(sample.prompt, /^请根据提供的 3 张参考图，生成一张完整的真实人物照片：/);
  assert.match(sample.prompt, /• 人物：保持图1中人物的脸型/);
  assert.match(sample.prompt, /• 服装：穿上图3中的整套服装和配饰（深绿羊毛）/);
  assert.match(sample.prompt, /• 姿势：按照图2中的动作和镜头角度摆姿势（托腮 · 俯视 · 深度图）/);
  assert.match(sample.prompt, /• 风格：写实商业摄影级质感.*8k 高清画质。人物比例协调/);
  assert.match(sample.prompt, /画面中没有任何文字、标志或水印。$/);
  assert.match(sample.references[1].originalName, /俯视.*深度图/);
  assert.deepEqual(Buffer.from(await (await fetch(`${base}${sample.references[1].url}`)).arrayBuffer()), depth);
  const updated = { ...sourceSettings, activeTemplateId: "my-template", templates: [...migrated.templates, {
    id: "my-template", name: "分镜模板", body: "人物：${person.image} ${person.description}\n姿势：按${pose.image}摆姿势（${pose.instruction}）\n服饰：穿上${costume.image}的整套服装（$costume.instruction）\n风格：${style.instruction}。光影统一。",
  }], styles: [{ id: "custom-style", name: "手绘", description: "轻透水彩。" }] };
  const saved = await api("/api/creative-settings", 200, updated, "PUT");
  assert.equal(saved.revision, sourceSettings.revision + 1);
  assert.equal((await api("/api/creative-settings", 409, updated, "PUT")).error.code, "CREATIVE_SETTINGS_CHANGED");
  for (const body of ["${process.env}", "${recipe.intro}", "$recipe.intro", "${person.line}", "$costume.line", "${pose.line}", "${style.line}"]) {
    const invalid = { ...saved, templates: [{ id: "bad", name: "错误", body }] };
    assert.equal((await api("/api/creative-settings", 400, invalid, "PUT")).error.code, "INVALID_PROMPT_TEMPLATE");
  }
  const selection = { materialIds: [costume.id, pose.id, person.id], styleId: "custom-style" };
  const fetchCount = () => logs.match(/gallery-fixture/g)?.length ?? 0;
  const originalRequests = fetchCount();
  const plan = await api("/api/gallery/plan", 200, selection);
  assert.equal(plan.prompt, "人物：图1 短发，金丝眼镜\n姿势：按图2摆姿势（托腮 · 正面）\n服饰：穿上图3的整套服装（深绿羊毛）\n风格：轻透水彩。光影统一。");
  assert.deepEqual(plan.materials.map(({ id }) => id), [person.id, pose.id, costume.id]);
  assert.equal(fetchCount(), originalRequests, "navigation must not request originals");
  const refUrl = `/api/gallery/materials/${encodeURIComponent(pose.id)}/reference`;
  const [firstRef, secondRef] = await Promise.all([api(refUrl, 200, {}), api(refUrl, 200, {})]);
  assert.deepEqual(firstRef, secondRef, "concurrent drafts reuse one stored reference");
  assert.equal(fetchCount(), originalRequests + 1);
  const draft = await api("/api/gallery/prepare", 200, selection);
  assert.equal(draft.prompt, plan.prompt);
  assert.deepEqual(draft.references[1], firstRef);
  assert.deepEqual(draft.references.map(({ originalName }) => originalName), [person.name, pose.name, costume.name]);
  assert.deepEqual(Buffer.from(await (await fetch(`${base}${draft.references[1].url}`)).arrayBuffer()), png);
  assert.deepEqual(await api("/api/gallery/prepare", 200, selection), draft, "reuse cached reference without making another copy");
  assert.equal((await api("/api/gallery/prepare", 502, { ...selection, materialIds: [bad.id] })).error.code, "GALLERY_IMAGE_UNAVAILABLE");
  await api("/api/gallery/prepare", 400, { ...selection, materialIds: [pose.id, bad.id] });
  await api("/api/gallery/prepare", 404, { ...selection, materialIds: ["https://not-a-material.test/image.png"] });
  await api("/api/gallery/prepare", 409, { ...selection, styleId: "removed" });
  assert.equal(providerCalls.length, 0);
  assert.deepEqual((await api("/api/studio")).sessions, []);

  await stop(); await start();
  assert.deepEqual(await api("/api/creative-settings"), saved);
  const ownPortraits = await api("/api/gallery/materials?category=person&localOnly=true");
  assert.equal(ownPortraits.total, 1);
  assert.deepEqual(ownPortraits.groups[0].variants, [person]);
  assert.deepEqual(ownPortraits.options.section, ["正脸参考"], "category options remain available while browsing uploads");
  assert.deepEqual(await api("/api/gallery/prepare", 200, selection), draft);
  const personUrl = `/api/gallery/materials/${encodeURIComponent(person.id)}`;
  const builtinUrl = `/api/gallery/materials/${encodeURIComponent(pose.id)}`;
  const details = { name: "  新人像标题  ", description: "新描述" };
  await api(builtinUrl, 404, details, "PATCH");
  await api(builtinUrl, 404, undefined, "DELETE");
  await api(personUrl, 400, { ...details, image: "replace.png" }, "PATCH");
  assert.deepEqual(await api(personUrl, 200, details, "PATCH"), { ...person, name: "新人像标题", description: "新描述" });
  assert.match((await api("/api/gallery/plan", 200, selection)).prompt, /图1 新描述/);
  assert.deepEqual(await api(`${personUrl}/reference`, 200, {}), { ...draft.references[0], originalName: "新人像标题" });
  await api(personUrl, 204, undefined, "DELETE");
  await api(`${personUrl}/reference`, 404, {});
  await api("/api/gallery/plan", 404, selection);
  assert.equal((await api("/api/gallery/materials?category=person&localOnly=true")).total, 0);
  assert.deepEqual(Buffer.from(await (await fetch(`${base}${draft.references[0].url}`)).arrayBuffer()), png);
  const { provider } = await api("/api/providers", 201, { name: "gallery test", baseUrl: `http://${host}:${mockPort}/v1`,
    apiKey: key, rpm: 10, models: [{ id: model }] });
  await api("/api/generate", 202, { ...request, providerId: provider.id, sessionId: "gallery-test", submissionId: "manual",
    prompt: `${draft.prompt}\n手动修改`, referenceIds: draft.references.map(({ id }) => id), batchSize: 1 });
  await until(() => providerCalls.length === 1, "manual generation dispatch");
  assert.equal(providerCalls[0].url, "/v1/images/edits");
  assert.equal(providerCalls[0].authorization, `Bearer ${key}`);
  assert.match(providerCalls[0].body, /手动修改/);
  assert.equal(providerCalls[0].body.match(/name="image\[\]"/g)?.length, 3);
  assert.ok(!logs.includes(key));
});

test("Composer drafts isolate sessions and restore interrupted references without blob URLs", async (t) => {
  const { tsImport } = await import("tsx/esm/api");
  const { readDraft, writeDraft, draftSnapshot, NEW_DRAFT } = await tsImport("../src/lib/drafts.ts", import.meta.url);
  const memory = new Map();
  const previous = Object.getOwnPropertyDescriptor(globalThis, "localStorage");
  Object.defineProperty(globalThis, "localStorage", { configurable: true, value: {
    getItem: (key) => memory.get(key), setItem: (key, value) => memory.set(key, value), removeItem: (key) => memory.delete(key),
  } });
  t.after(() => {
    if (previous) Object.defineProperty(globalThis, "localStorage", previous);
    else delete globalThis.localStorage;
  });
  const reference = { id: "r", url: "/files/references/r.png" };
  writeDraft(NEW_DRAFT, { prompt: "雪", attachments: [
    { localId: "a", name: "A", previewUrl: reference.url, reference },
    { localId: "b", name: "B", previewUrl: "/thumb", materialId: "pose" },
    { localId: "c", name: "C", previewUrl: "blob:temporary", file: {} },
  ] });
  writeDraft("history", { prompt: "雨", attachments: [] });
  assert.doesNotMatch(draftSnapshot(NEW_DRAFT), /blob:|"file"/);
  assert.deepEqual(readDraft(NEW_DRAFT).attachments.map((a) => [a.localId, a.status, a.materialId]),
    [["a", "ready", undefined], ["b", "error", "pose"], ["c", "error", undefined]]);
  writeDraft(NEW_DRAFT);
  assert.equal(readDraft(NEW_DRAFT), undefined);
  assert.equal(readDraft("history").prompt, "雨");
});
