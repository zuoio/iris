import {
  DEFAULT_CREATIVE_SETTINGS, DEFAULT_POSE_VIEW, GALLERY_FACETS, GALLERY_PAGE_SIZE, GALLERY_VIEW_ORDER, invalidPlaceholder, isMaterialCategory, MATERIAL_DESCRIPTION_LIMIT,
  MAX_CREATIVE_ITEMS, renderGalleryPrompt, STYLE_LIMIT, TEMPLATE_LIMIT,
} from "../shared/gallery";
import {
  MATERIAL_CATEGORIES, type CreativeSettings, type GalleryDraft, type GalleryDraftPlan, type GalleryMaterial,
  type GallerySearch, type GalleryFilterOptions, type GalleryFilters, type GalleryMaterialGroup, type GalleryMaterialsResponse,
  type ImageReference, type MaterialCategory, type PoseImageKind,
} from "../shared/types";
import type { IrisDatabase } from "./database";
import { AppError } from "./errors";
import { downloadGalleryImage, type BuiltinCatalog, type BuiltinMaterial, type CatalogMaterial } from "./galleryCatalog";
import type { LibraryStore } from "./store";

type LocalMaterial = Pick<GalleryMaterial, "id" | "category" | "name" | "description">;

function object(value: unknown): Record<string, unknown> {
  return value && typeof value === "object" && !Array.isArray(value) ? value as Record<string, unknown> : {};
}
function text(value: unknown): string {
  return typeof value === "string" ? value.trim() : "";
}

export class GalleryStore {
  private readonly downloads = new Map<string, Promise<ImageReference>>();

  constructor(private readonly db: IrisDatabase, private readonly library: LibraryStore,
    readonly catalog: BuiltinCatalog, private readonly maxUploadBytes: number, private readonly maxPromptChars: number) {}

  private localMaterial(row: LocalMaterial): GalleryMaterial | undefined {
    const reference = this.library.getReference(row.id);
    return reference && { ...row, source: "local", thumbnailUrl: reference.url, originalUrl: reference.url };
  }

  private restore(ids: string[], adult: boolean): GalleryMaterial[][] {
    const variants: GalleryMaterial[][] = [];
    for (const id of ids) {
      const entry = this.catalog.entries.get(id);
      if (entry) {
        if (adult || !entry.sensitive) variants.push([...this.catalog.entries.values()]
          .filter((other) => other.groupId === entry.groupId).map((other) => other.material));
      } else {
        const row = this.db.get<LocalMaterial>("SELECT * FROM gallery_materials WHERE id = ?", id);
        const local = row && this.localMaterial(row);
        if (local) variants.push([local]);
      }
    }
    return variants;
  }

  list({ category, q, localOnly, offset, filters, poseImage, pageSize = GALLERY_PAGE_SIZE, adult = false, favorites, restore }: GallerySearch & {
    pageSize?: number; adult?: boolean;
    category: MaterialCategory; q: string; localOnly: boolean; offset: number; filters: GalleryFilters; poseImage: PoseImageKind;
  }): GalleryMaterialsResponse {
    const rows = this.db.all<LocalMaterial>(`SELECT m.* FROM gallery_materials m JOIN image_references r ON r.id = m.id
      WHERE m.category = ? ORDER BY r.createdAt DESC, m.id`, category);
    const entries: CatalogMaterial[] = rows.flatMap((row) => {
      const material = this.localMaterial(row);
      return material ? [{ material, groupId: material.id, groupName: material.name, facets: {}, searchText: "" }] : [];
    });
    // Keep category pills available so users can switch directly from their uploads to a preset filter.
    const builtin = [...this.catalog.entries.values()].filter((entry) => entry.material.category === category && (adult || !entry.sensitive));
    if (!localOnly) entries.push(...builtin);

    const byGroup = new Map<string, CatalogMaterial[]>();
    for (const entry of entries) {
      const current = byGroup.get(entry.groupId);
      if (current) current.push(entry);
      else byGroup.set(entry.groupId, [entry]);
    }
    const viewRank = (name?: string) => {
      const index = (GALLERY_VIEW_ORDER as readonly string[]).indexOf(name ?? "");
      return index < 0 ? GALLERY_VIEW_ORDER.length : index;
    };
    const inMode = (entry: CatalogMaterial) => category !== "pose" || entry.material.source === "local" || entry.material.poseImage === poseImage;
    const view = category === "pose" ? filters.view || DEFAULT_POSE_VIEW : filters.view;
    const query = q.toLowerCase();
    const matches = (entry: CatalogMaterial) => inMode(entry)
      && GALLERY_FACETS[category].every((key) => {
        if (key === "view") return !view || (category === "pose" && entry.material.source === "local") || entry.facets.view?.includes(view);
        return !filters[key] || entry.facets[key]?.some((value) => value === filters[key]);
      })
      && `${entry.material.name} ${entry.material.description} ${entry.searchText}`.toLowerCase().includes(query);
    const options: GalleryFilterOptions = {};
    for (const key of GALLERY_FACETS[category]) {
      const values = [...new Set(builtin.filter(inMode).flatMap((entry) => entry.facets[key] ?? []).filter(Boolean))];
      values.sort((a, b) => (key === "view" ? viewRank(a) - viewRank(b) : 0) || a.localeCompare(b, "zh-CN"));
      options[key] = values;
    }
    const choices: GalleryMaterialGroup[] = [];
    const wanted = favorites && new Set(favorites);
    for (const [id, group] of byGroup) {
      if (wanted && !wanted.has(id)) continue;
      if (category === "pose") group.sort((a, b) => viewRank(a.material.view) - viewRank(b.material.view));
      const first = group.find(matches);
      if (first) {
        const details: GalleryFilterOptions = {};
        for (const key of GALLERY_FACETS[category]) {
          if (key === "view") continue;
          const values = first.facets[key]?.filter(Boolean);
          if (values?.length) details[key] = values;
        }
        choices.push({ id, name: first.groupName, defaultId: first.material.id, code: first.code || undefined,
          details, variants: group.map(({ material }) => material) });
      }
    }
    return { restored: restore && this.restore(restore, adult), groups: choices.slice(offset, offset + pageSize), total: choices.length, options, builtinStatus: this.catalog.status };
  }

  async upload(input: unknown, file: Express.Multer.File): Promise<GalleryMaterial> {
    const fields = object(input);
    if (!isMaterialCategory(fields.category)) throw new AppError(400, "INVALID_MATERIAL_CATEGORY", "请选择人物、姿势或服饰类别。");
    const category = fields.category;
    const name = text(fields.name) || file.originalname.replace(/\.[^.]+$/, "").slice(0, 60) || "我的素材";
    const description = text(fields.description);
    if (name.length > 60 || description.length > MATERIAL_DESCRIPTION_LIMIT) throw new AppError(400, "INVALID_MATERIAL_DETAILS", "名称或描述太长，请缩短后重试。");
    const [reference] = await this.library.addReferences([{ buffer: file.buffer, originalName: name }], ([item]) => {
      this.db.run("INSERT INTO gallery_materials VALUES (?, ?, ?, ?)", item.id, category, name, description);
    });
    return { id: reference.id, category, name, description, source: "local", thumbnailUrl: reference.url, originalUrl: reference.url };
  }

  settings(): CreativeSettings {
    const row = this.db.get<{ revision: number; config: string }>("SELECT revision, config FROM creative_settings WHERE id = 1");
    if (!row) return DEFAULT_CREATIVE_SETTINGS;
    const saved = JSON.parse(row.config) as Omit<CreativeSettings, "revision">;
    return { ...saved, revision: row.revision };
  }

  saveSettings(value: unknown): CreativeSettings {
    const { revision, activeTemplateId, templates, styles } = object(value);
    if (typeof revision !== "number" || !Number.isSafeInteger(revision) || revision < 0 || !Array.isArray(templates)
      || !templates.length || templates.length > MAX_CREATIVE_ITEMS || !Array.isArray(styles) || styles.length > MAX_CREATIVE_ITEMS) {
      throw new AppError(400, "INVALID_CREATIVE_SETTINGS", "请至少保留一个模板，并检查模板和预设数量。");
    }
    const entry = (value: unknown, key: "body" | "description", limit: number) => {
      const row = object(value);
      const id = text(row.id), name = text(row.name), content = text(row[key]);
      if (!/^[a-zA-Z0-9_-]{1,80}$/.test(id) || !name || name.length > 60 || !content || content.length > limit) {
        throw new AppError(400, "INVALID_CREATIVE_SETTINGS", "请填写有效的名称和内容，内容不能超过长度上限。");
      }
      return { id, name, content };
    };
    const nextTemplates = templates.map((value) => {
      const { id, name, content } = entry(value, "body", TEMPLATE_LIMIT);
      if (invalidPlaceholder(content)) throw new AppError(400, "INVALID_PROMPT_TEMPLATE", "模板包含未支持或未闭合的占位符，请参照设置中的字段说明修改。");
      return { id, name, body: content };
    });
    const nextStyles = styles.map((value) => {
      const { id, name, content } = entry(value, "description", STYLE_LIMIT);
      return { id, name, description: content };
    });
    if (typeof activeTemplateId !== "string" || !nextTemplates.some(({ id }) => id === activeTemplateId)
      || new Set(nextTemplates.map(({ id }) => id)).size !== nextTemplates.length
      || new Set(nextStyles.map(({ id }) => id)).size !== nextStyles.length) {
      throw new AppError(400, "INVALID_CREATIVE_SETTINGS", "请选择当前模板，并确保配置中没有重复条目。");
    }
    return this.db.transaction(() => {
      if (this.settings().revision !== revision) throw new AppError(409, "CREATIVE_SETTINGS_CHANGED", "设置已在其他页面更改，请重新打开设置后再编辑。");
      const config = { activeTemplateId, templates: nextTemplates, styles: nextStyles };
      this.db.run(`INSERT INTO creative_settings VALUES (1, ?, ?)
        ON CONFLICT(id) DO UPDATE SET revision = excluded.revision, config = excluded.config`, revision + 1, JSON.stringify(config));
      return { ...config, revision: revision + 1 };
    });
  }

  private async prepareBuiltin(entry: BuiltinMaterial): Promise<ImageReference> {
    // Distinct material roles may have identical bytes, but keep distinct reference IDs.
    const cacheKey = `${entry.material.id}@${entry.original.sha256}`;
    const cached = this.db.get<{ referenceId: string }>("SELECT referenceId FROM gallery_reference_cache WHERE cacheKey = ?", cacheKey);
    const reference = cached && this.library.getReference(cached.referenceId);
    if (reference) return reference;
    const pending = this.downloads.get(cacheKey);
    if (pending) return pending;
    const work = (async () => {
      const buffer = await downloadGalleryImage(entry, this.maxUploadBytes);
      const originalName = entry.material.poseImage === "depth" ? `${entry.material.name} · 深度图` : entry.material.name;
      const [saved] = await this.library.addReferences([{ buffer, originalName }], ([item]) => {
        this.db.run("INSERT INTO gallery_reference_cache VALUES (?, ?)", cacheKey, item.id);
      });
      return saved;
    })();
    this.downloads.set(cacheKey, work);
    try { return await work; }
    finally { this.downloads.delete(cacheKey); }
  }

  private findLocal(id: string): GalleryMaterial {
    const row = this.db.get<LocalMaterial>("SELECT * FROM gallery_materials WHERE id = ?", id);
    const material = row && this.localMaterial(row);
    if (!material) throw new AppError(404, "MATERIAL_NOT_FOUND", "所选素材不存在，请刷新图库后重选。");
    return material;
  }

  updateLocal(id: string, input: unknown): GalleryMaterial {
    const fields = object(input);
    const { name, description } = fields;
    if (Object.keys(fields).length !== 2 || typeof name !== "string" || typeof description !== "string"
      || !name.trim() || name.trim().length > 60 || description.trim().length > MATERIAL_DESCRIPTION_LIMIT) {
      throw new AppError(400, "INVALID_MATERIAL_DETAILS", "只能修改名称和描述。名称须为 1–60 字，描述最多 600 字。");
    }
    const material = this.findLocal(id);
    this.db.run("UPDATE gallery_materials SET name = ?, description = ? WHERE id = ?", name.trim(), description.trim(), id);
    return { ...material, name: name.trim(), description: description.trim() };
  }

  deleteLocal(id: string): void {
    this.findLocal(id);
    // Existing drafts and history may still reference the original bytes.
    this.db.run("DELETE FROM gallery_materials WHERE id = ?", id);
  }

  plan(value: unknown): GalleryDraftPlan {
    const { materialIds, styleId } = object(value);
    if (!Array.isArray(materialIds) || !materialIds.length || materialIds.length > MATERIAL_CATEGORIES.length
      || !materialIds.every((id): id is string => typeof id === "string" && id.length <= 360)
      || new Set(materialIds).size !== materialIds.length || (styleId !== null && typeof styleId !== "string")) {
      throw new AppError(400, "INVALID_GALLERY_SELECTION", "每类最多选择一张素材，请重新选择。");
    }
    const settings = this.settings();
    const style = settings.styles.find(({ id }) => id === styleId) ?? null;
    if (styleId !== null && !style) throw new AppError(409, "STYLE_NOT_FOUND", "画风预设已变更，请刷新图库后重新选择。");
    const template = settings.templates.find(({ id }) => id === settings.activeTemplateId);
    if (!template) throw new AppError(409, "TEMPLATE_NOT_FOUND", "请在设置中选择一个当前提示词模板。");
    const materials = materialIds.map((id) => this.catalog.entries.get(id)?.material ?? this.findLocal(id))
      .sort((a, b) => MATERIAL_CATEGORIES.indexOf(a.category) - MATERIAL_CATEGORIES.indexOf(b.category));
    if (new Set(materials.map(({ category }) => category)).size !== materials.length) {
      throw new AppError(400, "INVALID_GALLERY_SELECTION", "每类最多选择一张素材，请重新选择。");
    }
    const prompt = renderGalleryPrompt(template.body, materials, style);
    if (!prompt || prompt.length > this.maxPromptChars) throw new AppError(400, "INVALID_GALLERY_PROMPT", "模板生成的提示词为空或太长，请调整模板或选择其他素材。");
    return { prompt, materials };
  }

  async prepareReference(id: string): Promise<ImageReference> {
    const builtin = this.catalog.entries.get(id);
    if (builtin) return this.prepareBuiltin(builtin);
    const material = this.findLocal(id);
    const reference = this.library.getReference(material.id);
    if (!reference) throw new AppError(404, "MATERIAL_NOT_FOUND", "所选素材不存在，请刷新图库后重选。");
    return { ...reference, originalName: material.name };
  }

  async prepare(value: unknown): Promise<GalleryDraft> {
    const { prompt, materials } = this.plan(value);
    const references = await Promise.all(materials.map(({ id }) => this.prepareReference(id)));
    return { prompt, references };
  }
}
