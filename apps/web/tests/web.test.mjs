import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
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

  async function start() {
    server = spawn(process.execPath, ["dist-server/index.js"], {
      env: { ...process.env, HOST: host, PORT: String(port), DATA_DIR: dir, OPENAI_API_KEY: "",
        OPENAI_IMAGE_EDIT_FIELD: "image[]", API_TIMEOUT_MS: "20000" },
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
  const { providers: [a] } = await api("/api/providers", 200);
  assert.equal(a.rpm, 3);
  assert.equal(a.timeoutSeconds, null);
  await stop();
  const v1 = new DatabaseSync(path.join(dir, "iris.sqlite"));
  // Recreate the previous schema with populated provider and media tables.
  v1.exec("ALTER TABLE providers DROP COLUMN timeoutSeconds; PRAGMA user_version = 1");
  v1.close();
  await start();
  assert.deepEqual((await api("/api/providers", 200)).providers, [a]);
  await stop();
  const gallery = new DatabaseSync(path.join(dir, "iris.sqlite"));
  assert.equal(gallery.prepare("PRAGMA user_version").get().user_version, 2);
  gallery.exec(`
    CREATE TABLE gallery_materials (id TEXT PRIMARY KEY REFERENCES image_references(id),
      category TEXT NOT NULL, name TEXT NOT NULL, description TEXT NOT NULL);
    CREATE TABLE gallery_reference_cache (cacheKey TEXT PRIMARY KEY, referenceId TEXT NOT NULL REFERENCES image_references(id));
    CREATE TABLE creative_settings (id INTEGER PRIMARY KEY, revision INTEGER NOT NULL, config TEXT NOT NULL);
    INSERT INTO creative_settings VALUES (1, 42, '{"templates":[]}');
    PRAGMA user_version = 7;
  `);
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
  await submit("three", b.id, { prompt: "hold-three" });
  await until(() => held.has("hold-three"), "B starts while A is saturated");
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
  await submit("edited", b.id, { referenceIds: [ref.id] });
  await waitStatus("edited", "done");
  const edit = calls.find((call) => call.text === "edit");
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
    { revision: 42, config: '{"templates":[]}' });
  reopened.exec("PRAGMA user_version = 8");
  reopened.close();
  const future = spawnSync(process.execPath, ["dist-server/index.js"], {
    env: { ...process.env, HOST: host, PORT: String(port), DATA_DIR: dir, OPENAI_API_KEY: "" },
    encoding: "utf8", timeout: 3000,
  });
  assert.equal(future.status, 1);
  assert.match(future.stderr, /Unsupported Iris database schema version: 8/);
});
