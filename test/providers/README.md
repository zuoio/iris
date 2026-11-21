# Provider integration notes

All tests use synthetic 3×2 tiles and loopback servers. No provider configuration, credentials or fixtures are imported from the Web app.

```dart
final store = await IrisStore.memory();
final providers = ProviderService(store, allowLoopbackHttp: true);
final saved = await providers.save(
  name: 'Loopback', baseUrl: 'http://127.0.0.1:18790/mock/v1',
  models: ['raw-model'], labels: {'raw-model': 'Mock Image'},
  apiKey: 'mock-only', // omit for a gateway without authentication
);
```

Use an on-device mock or `adb reverse tcp:18790 tcp:18790` for a host mock. The HTTP opt-in is for tests only, accepts loopback (not `10.0.2.2`), and is ignored in release. No global TLS override is needed. `ProviderVault` can be injected to isolate host tests; omitting it exercises platform secure storage. Call `cleanUnusedCredentials()` when opening an existing store to resume journaled cleanup.

- POST sends `Accept: application/json, image/*`; a nonempty key sends one Bearer header. JSON and multipart send raw `model`, `prompt`, `size`, and non-auto `quality`. No `n`. Uploads use neutral filenames and real content types. `editField` on `generate` overrides the current setting for historical snapshots.
- A manual `probe` only requests `/models`, without redirects. `probeListed` reports model-list evidence, not Images permission. Result GETs never use the provider client, cookies or Authorization, including on the same origin.
- Pass a **private per-item staging file** as `destination`. Success returns that exact file after bounded transfer, image validation and sibling temp-file rename. The media library owns final type/extension, dimensions and indexing. Current limits: 32 MiB result, 24 × 1,048,576 pixels with an edge cap of 16,384 pixels, 20 MiB per reference, four references, four download redirects. Result JSON is capped before decoding; large-image validations run one at a time.
- Use `providerMessage(context, failure.code)` for localized diagnostics and `failure.uncertain` to identify possible remote execution after transport failure. A received but unusable result is **not** a rejection: ask before another paid POST. Transient download/save failures with a signed URL expose `failure.download` (opaque, memory-only). Use `retryDownload(failure.download!, destination: file)` or `retryStagedDownload(destination: file)` for a GET-only retry. An expired/forbidden link returns `downloadExpired` without a handle. `canRetryDownload(file)` and `forgetDownload(file)` manage the bounded in-memory lookup. Never persist the token or URL.
- The AVIF fixture is valid, but preview/decode support is platform-dependent. The host test also checks safe rejection on a runtime without an AVIF decoder. Confirm successful AVIF ingest and export on the target Android device.
