import { MATERIAL_CATEGORIES, type CreativeSettings, type GalleryMaterial, type MaterialCategory, type StylePreset } from "./types";

export const GALLERY_PAGE_SIZE = 36;
export const MAX_CREATIVE_ITEMS = 24;
export const TEMPLATE_LIMIT = 6000;
export const STYLE_LIMIT = 1200;
export const MATERIAL_DESCRIPTION_LIMIT = 600;

export const MATERIAL_LABELS = { person: "人物", pose: "姿势", costume: "服饰" } as const;
export const TEMPLATE_FIELDS = {
  person: ["name", "description", "image", "instruction"],
  pose: ["name", "description", "image", "instruction"],
  costume: ["name", "description", "image", "instruction"],
  style: ["name", "description", "instruction"],
} as const;

export const DEFAULT_CREATIVE_SETTINGS: CreativeSettings = {
  revision: 0,
  activeTemplateId: "reference-scene",
  templates: [{
    id: "reference-scene",
    name: "按参考图创作",
    body: "请结合参考图创作一张构图自然、细节清晰的独立画面。\n${person.instruction}\n${pose.instruction}\n${costume.instruction}\n${style.instruction}",
  }],
  styles: [
    { id: "portrait-photo", name: "写实人像", description: "自然柔和的光线，真实的肌肤和织物纹理，85mm 人像摄影质感。" },
    { id: "editorial", name: "时装画报", description: "极简摄影棚，干净的色调，突出服装剪裁、面料与配饰。" },
    { id: "film", name: "复古胶片", description: "细微胶片颗粒、柔和暖调、自然环境光和电影静帧的氛围。" },
    { id: "illustration", name: "二次元插画", description: "干净利落的线条、层次清晰的赛璐璐光影和通透色彩。" },
    { id: "character-sheet", name: "角色设定立绘", description: "全身角色立绘，干净浅色背景，均匀光线，清晰展示服装结构。" },
  ],
};

function placeholders(): RegExp {
  return /\$\{([^{}]*)\}/g;
}

export function invalidPlaceholder(body: string): boolean {
  if (body.replace(placeholders(), "").includes("${")) return true;
  return [...body.matchAll(placeholders())].some(([, field]) => {
    const [owner, key, extra] = field.trim().split(".");
    return extra !== undefined || !Object.hasOwn(TEMPLATE_FIELDS, owner)
      || !(TEMPLATE_FIELDS[owner as keyof typeof TEMPLATE_FIELDS] as readonly string[]).includes(key);
  });
}

/** The caller supplies materials in the same order as the serialized image references. */
export function renderGalleryPrompt(body: string, materials: GalleryMaterial[], style: StylePreset | null): string {
  const values = new Map<string, string>();
  const roles = {
    person: "保留参考人物的脸型、五官、发型和肤色",
    pose: "参考身体动作和画面角度，不复制姿势图里的人物外观与服装",
    costume: "参考整套服装的颜色、材质、剪裁与配饰",
  };
  materials.forEach((material, index) => {
    const category = material.category;
    const image = `图${index + 1}`;
    values.set(`${category}.name`, material.name);
    values.set(`${category}.description`, material.description);
    values.set(`${category}.image`, image);
    values.set(`${category}.instruction`, `${MATERIAL_LABELS[category]}（${image}：${material.name}）：${roles[category]}。${material.description === material.name ? "" : material.description}`);
  });
  if (style) {
    values.set("style.name", style.name);
    values.set("style.description", style.description);
    values.set("style.instruction", `画风（${style.name}）：${style.description}`);
  }
  const result = body.replace(placeholders(), (_match, field: string) => values.get(field.trim()) ?? "");
  const appendStyle = style && ![...body.matchAll(placeholders())].some(([, field]) => field.trim().startsWith("style."));
  return [result, appendStyle ? values.get("style.instruction") : ""].filter(Boolean).join("\n")
    .split("\n").map((line) => line.trimEnd()).filter((line) => line.trim()).join("\n").trim();
}

export function isMaterialCategory(value: unknown): value is MaterialCategory {
  return MATERIAL_CATEGORIES.some((category) => value === category);
}
