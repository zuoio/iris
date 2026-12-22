import { mkdirSync } from "node:fs";
import { readFile } from "node:fs/promises";
import path from "node:path";
import { DatabaseSync, type SQLInputValue } from "node:sqlite";
import { MAX_PROVIDER_TIMEOUT_SECONDS, type CreativeSettings } from "../shared/types";
import { MAX_CREATIVE_ITEMS } from "../shared/gallery";
import { migrateGalleryTemplate, upgradeGalleryDefaults } from "../shared/galleryDefaults";

export class IrisDatabase {
  readonly sql: DatabaseSync;

  constructor(dataDir: string) {
    mkdirSync(dataDir, { recursive: true });
    this.sql = new DatabaseSync(path.join(dataDir, "iris.sqlite"));
    this.sql.function("iris_lower", { deterministic: true }, (value) => String(value).toLowerCase());
    this.sql.exec("PRAGMA busy_timeout = 5000; PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;");
    this.transaction(() => {
      const version = this.get<{ user_version: number }>("PRAGMA user_version")?.user_version;
      if (version === undefined || version < 0 || version > 7) {
        throw new Error(`Unsupported Iris database schema version: ${version}. Use a compatible Iris build.`);
      }
      if (version === 0) this.sql.exec(schema);
      if (version < 2) {
        // Keep existing providers on API_TIMEOUT_MS until the user saves an override.
        this.sql.exec(`
          ALTER TABLE providers ADD COLUMN timeoutSeconds INTEGER
            CHECK (timeoutSeconds BETWEEN 1 AND ${MAX_PROVIDER_TIMEOUT_SECONDS});
          PRAGMA user_version = 2;
        `);
      }
      if (version < 3) {
        this.sql.exec(`
          CREATE TABLE gallery_materials (
            id TEXT PRIMARY KEY REFERENCES image_references(id),
            category TEXT NOT NULL CHECK (category IN ('person','pose','costume')),
            name TEXT NOT NULL, description TEXT NOT NULL
          );
          CREATE TABLE gallery_reference_cache (
            cacheKey TEXT PRIMARY KEY, referenceId TEXT NOT NULL REFERENCES image_references(id)
          );
          CREATE TABLE creative_settings (
            id INTEGER PRIMARY KEY CHECK (id = 1), revision INTEGER NOT NULL, config TEXT NOT NULL
          );
          PRAGMA user_version = 3;
        `);
      }
      if (version < 4) {
        // Schema 3 shipped with two cache-key layouts. Only the derived cache is disposable;
        // image_references and historical links must stay intact in either layout.
        const columns = this.all<{ name: string }>("PRAGMA table_info(gallery_reference_cache)");
        if (!columns.some(({ name }) => name === "cacheKey")) {
          this.sql.exec(`
            DROP TABLE IF EXISTS gallery_reference_cache;
            CREATE TABLE gallery_reference_cache (
              cacheKey TEXT PRIMARY KEY, referenceId TEXT NOT NULL REFERENCES image_references(id)
            );
          `);
        }
        const settings = this.get<{ config: string }>("SELECT config FROM creative_settings WHERE id = 1");
        if (settings) {
          const previous = JSON.parse(settings.config) as Omit<CreativeSettings, "revision">;
          const upgraded = upgradeGalleryDefaults(previous, MAX_CREATIVE_ITEMS);
          if (JSON.stringify(upgraded) !== JSON.stringify(previous)) {
            this.run("UPDATE creative_settings SET revision = revision + 1, config = ? WHERE id = 1", JSON.stringify(upgraded));
          }
        }
        this.sql.exec("PRAGMA user_version = 4");
      }
      // Check after the v3 migration, which can rebuild a missing derived cache.
      if (!this.get(`SELECT 1 FROM sqlite_schema WHERE type = 'table'
        AND name IN ('gallery_materials', 'gallery_reference_cache', 'creative_settings')
        GROUP BY type HAVING count(*) = 3`)) {
        throw new Error("Unsupported Iris database schema version: missing gallery tables");
      }
      if (version < 7) {
        const record = this.get<{ config: string }>("SELECT config FROM creative_settings WHERE id = 1");
        if (record) {
          const previous = JSON.parse(record.config) as Omit<CreativeSettings, "revision">;
          const templates = previous.templates.map((template) => migrateGalleryTemplate(template, version < 5));
          if (templates.some((template, index) => template.body !== previous.templates[index].body)) {
            this.run("UPDATE creative_settings SET revision = revision + 1, config = ? WHERE id = 1", JSON.stringify({ ...previous, templates }));
          }
        }
        this.sql.exec("PRAGMA user_version = 7");
      }
    });
  }

  get<T>(sql: string, ...values: SQLInputValue[]): T | undefined {
    return this.sql.prepare(sql).get(...values) as T | undefined;
  }

  all<T>(sql: string, ...values: SQLInputValue[]): T[] {
    return this.sql.prepare(sql).all(...values) as T[];
  }

  run(sql: string, ...values: SQLInputValue[]) {
    return this.sql.prepare(sql).run(...values);
  }

  // Keep this callback synchronous so no other request can interleave with the transaction.
  transaction<T>(write: () => T): T {
    this.sql.exec("BEGIN IMMEDIATE");
    try {
      const result = write();
      this.sql.exec("COMMIT");
      return result;
    } catch (error) {
      this.sql.exec("ROLLBACK");
      throw error;
    }
  }

  async importLegacy<T>(name: string, read: () => Promise<T>, write: (data: T) => void): Promise<void> {
    const imported = () => this.get("SELECT 1 FROM migrations WHERE name = ?", name);
    if (imported()) return;
    const data = await read();
    this.transaction(() => {
      if (imported()) return;
      write(data);
      this.run("INSERT INTO migrations (name) VALUES (?)", name);
    });
  }
}

/** Leave old files untouched, and fail visibly instead of silently importing corrupt metadata. */
export async function readLegacyArray(file: string): Promise<unknown[] | undefined> {
  try {
    const raw: unknown = JSON.parse(await readFile(file, "utf8"));
    if (!Array.isArray(raw)) throw new Error("Expected an array");
    return raw;
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === "ENOENT") return undefined;
    throw new Error(`Cannot import ${path.basename(file)}. The original file was left untouched.`, { cause: error });
  }
}

const schema = `
  CREATE TABLE migrations (name TEXT PRIMARY KEY);
  CREATE TABLE providers (
    id TEXT PRIMARY KEY, name TEXT NOT NULL, baseUrl TEXT NOT NULL, apiFormat TEXT NOT NULL,
    enabled INTEGER NOT NULL, apiKey TEXT NOT NULL, rpm INTEGER NOT NULL CHECK (rpm BETWEEN 1 AND 600),
    createdAt TEXT NOT NULL, updatedAt TEXT NOT NULL
  );
  CREATE TABLE provider_models (
    providerId TEXT NOT NULL REFERENCES providers(id) ON DELETE CASCADE,
    id TEXT NOT NULL, label TEXT, position INTEGER NOT NULL, PRIMARY KEY (providerId, id)
  );
  CREATE TABLE image_references (
    id TEXT PRIMARY KEY, filename TEXT NOT NULL, mimeType TEXT NOT NULL,
    width INTEGER NOT NULL, height INTEGER NOT NULL, originalName TEXT, createdAt TEXT NOT NULL
  );
  CREATE TABLE images (
    id TEXT PRIMARY KEY, prompt TEXT NOT NULL, filename TEXT NOT NULL, thumbnailFilename TEXT,
    mimeType TEXT NOT NULL, bytes INTEGER NOT NULL, width INTEGER NOT NULL, height INTEGER NOT NULL,
    size TEXT NOT NULL, ratio TEXT NOT NULL, resolution TEXT NOT NULL, quality TEXT NOT NULL,
    model TEXT NOT NULL, providerId TEXT, providerName TEXT, favorite INTEGER NOT NULL,
    createdAt TEXT NOT NULL, revisedPrompt TEXT
  );
  CREATE INDEX images_created ON images(createdAt);
  CREATE TABLE image_reference_links (
    imageId TEXT NOT NULL REFERENCES images(id) ON DELETE CASCADE,
    referenceId TEXT NOT NULL REFERENCES image_references(id), position INTEGER NOT NULL,
    PRIMARY KEY (imageId, position)
  );
  CREATE TABLE chat_sessions (
    id TEXT PRIMARY KEY, title TEXT NOT NULL, createdAt TEXT NOT NULL, updatedAt TEXT NOT NULL,
    deleted INTEGER NOT NULL DEFAULT 0
  );
  CREATE TABLE chat_messages (
    sessionId TEXT NOT NULL REFERENCES chat_sessions(id), id TEXT NOT NULL,
    position INTEGER NOT NULL, role TEXT NOT NULL CHECK (role IN ('user','assistant')),
    createdAt TEXT NOT NULL, text TEXT NOT NULL, providerId TEXT, providerName TEXT,
    model TEXT, ratio TEXT, resolution TEXT, quality TEXT,
    PRIMARY KEY (sessionId, id), UNIQUE (sessionId, position)
  );
  CREATE TABLE message_reference_links (
    sessionId TEXT NOT NULL, messageId TEXT NOT NULL,
    position INTEGER NOT NULL, referenceId TEXT NOT NULL REFERENCES image_references(id),
    PRIMARY KEY (sessionId, messageId, position),
    FOREIGN KEY (sessionId, messageId) REFERENCES chat_messages(sessionId, id) ON DELETE CASCADE
  );
  CREATE TABLE generation_jobs (
    seq INTEGER PRIMARY KEY, id TEXT NOT NULL, sessionId TEXT NOT NULL, messageId TEXT NOT NULL,
    position INTEGER NOT NULL, queueOrder INTEGER NOT NULL, submittedAt TEXT NOT NULL, startedAt TEXT,
    status TEXT NOT NULL CHECK (status IN ('queued','generating','done','error')),
    imageId TEXT REFERENCES images(id) ON DELETE SET NULL, errorMessage TEXT, errorDetail TEXT,
    UNIQUE (sessionId, messageId, id), UNIQUE (sessionId, messageId, position),
    FOREIGN KEY (sessionId, messageId) REFERENCES chat_messages(sessionId, id) ON DELETE CASCADE
  );
  CREATE INDEX jobs_queue ON generation_jobs(status, queueOrder);
  CREATE INDEX jobs_queue_order ON generation_jobs(queueOrder);
  CREATE TABLE provider_dispatches (providerId TEXT NOT NULL, startedMs INTEGER NOT NULL);
  CREATE INDEX dispatch_window ON provider_dispatches(providerId, startedMs);
  CREATE TABLE studio_revision (id INTEGER PRIMARY KEY CHECK (id = 1), revision INTEGER NOT NULL,
    libraryRevision INTEGER NOT NULL);
  INSERT INTO studio_revision VALUES (1, 0, 0);
  ${["chat_sessions", "generation_jobs", "images"].flatMap((table) =>
    ["INSERT", "UPDATE", "DELETE"].map((action) => `
      CREATE TRIGGER ${table}_${action} AFTER ${action} ON ${table} BEGIN
        UPDATE studio_revision SET revision = revision + 1${table === "images" ? ", libraryRevision = libraryRevision + 1" : ""} WHERE id = 1;
      END;`)).join("\n")}
  PRAGMA user_version = 1;
`;
