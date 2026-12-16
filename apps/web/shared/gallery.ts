import { MATERIAL_CATEGORIES, type GalleryFilterField, type GalleryMaterial, type MaterialCategory, type StylePreset } from "./types";
export { DEFAULT_CREATIVE_SETTINGS, DEFAULT_GALLERY_STYLE_ID } from "./galleryDefaults";

export const GALLERY_PAGE_SIZE = 35;
export const MAX_CREATIVE_ITEMS = 24;
export const TEMPLATE_LIMIT = 6000;
export const STYLE_LIMIT = 1200;
export const MATERIAL_DESCRIPTION_LIMIT = 600;

export const MATERIAL_LABELS = { person: "人物", pose: "姿势", costume: "服饰" } as const;
export const GALLERY_FACETS: Record<MaterialCategory, readonly GalleryFilterField[]> = {
  person: ["section", "hairLength", "hairStyle"],
  pose: ["system", "classification", "view"],
  costume: ["collection", "classification", "tag", "view"],
};
export const GALLERY_FACET_LABELS: Record<GalleryFilterField, string> = {
  section: "人像分区", hairLength: "发长", hairStyle: "发型", system: "姿势体系", classification: "分类",
  view: "视角", collection: "服饰来源", tag: "服饰标签",
};
export const DEFAULT_POSE_VIEW = "正面";
export const GALLERY_VIEW_ORDER = ["正面", "俯视", "仰视", "侧面", "斜侧", "背面"] as const;
export const TEMPLATE_FIELDS = {
  person: ["name", "description", "image", "instruction"],
  pose: ["name", "description", "image", "instruction"],
  costume: ["name", "description", "image", "instruction"],
  style: ["name", "description", "instruction"],
  recipe: ["intro", "faceless"],
} as const;

function placeholders(): RegExp {
  return /\$\{([^{}]*)\}|\$((?:person|pose|costume|style|recipe)(?:\.[A-Za-z_][A-Za-z_0-9]*)+)/g;
}

export function invalidPlaceholder(body: string): boolean {
  if (body.replace(placeholders(), "").includes("${")) return true;
  return [...body.matchAll(placeholders())].some(([, braced, bare]) => {
    const [owner, key, extra] = (braced ?? bare).trim().split(".");
    return extra !== undefined || !Object.hasOwn(TEMPLATE_FIELDS, owner)
      || !(TEMPLATE_FIELDS[owner as keyof typeof TEMPLATE_FIELDS] as readonly string[]).includes(key);
  });
}

/** Adapt the upstream recipe to Iris's reference order, including depth-map pose references. */
export function renderGalleryPrompt(body: string, materials: GalleryMaterial[], style: StylePreset | null): string {
  const values = new Map<string, string>();
  const indexOf = (category: MaterialCategory) => materials.findIndex((material) => material.category === category);
  const costumeIndex = indexOf("costume");
  const faceless = indexOf("person") < 0 && costumeIndex >= 0 && indexOf("pose") >= 0;
  const photo = style && ["portrait-photo", "editorial", "film"].includes(style.id);
  values.set("recipe.intro", `请根据提供的 ${materials.length} 张参考图，生成一张完整的${faceless ? "人物穿搭展示图" : photo ? "真实人物照片" : "人物图像"}：`);
  if (faceless) values.set("recipe.faceless", "• 无脸展示：生成一位穿着参考服装的成年展示人物，脸部保持无五官的自然肤色表面，不添加眼睛、鼻子、嘴巴或具体人物身份；全身裸露皮肤的颜色统一，不照搬服装图或姿势图的灰白人台材质。");

  materials.forEach((material, index) => {
    const { category, source, name, description, poseImage, hairDescription } = material;
    const image = `图${index + 1}`;
    values.set(`${category}.name`, name);
    values.set(`${category}.description`, description);
    values.set(`${category}.image`, image);
    const fragment = category === "person" ? hairDescription || description || name : category === "costume"
      ? (source === "local" ? description || name : `参考名称：${name}`)
      : (source === "local" ? description || name : `${name}${poseImage === "depth" ? " · 深度图" : ""}`);
    values.set(`${category}.instruction`, fragment);
  });
  let fallbackStyle = "";
  if (style) {
    values.set("style.name", style.name);
    values.set("style.description", style.description);
    const styleInstruction = style.description.trim();
    values.set("style.instruction", styleInstruction.replace(/[。！!？?；;.]+$/, "").trimEnd());
    const styleSentence = /[。！？.!?]$/.test(styleInstruction) ? styleInstruction : `${styleInstruction.replace(/[；;]$/, "")}。`;
    fallbackStyle = `• 风格：${styleSentence} ${faceless ? "人物比例协调，手部自然，脸部无五官，光影统一。" : "人物比例协调，手部与五官自然，光影统一。"}`;
  }
  const result = body.replace(placeholders(), (_match, braced: string | undefined, bare: string) => values.get((braced ?? bare).trim()) ?? "");
  const appendStyle = style && ![...body.matchAll(placeholders())].some(([, braced, bare]) => (braced ?? bare).trim().startsWith("style."));
  return [result, appendStyle ? fallbackStyle : ""].filter(Boolean).join("\n")
    .split("\n").map((line) => line.trimEnd()).filter((line) => line.trim()).join("\n").trim();
}

export function isMaterialCategory(value: unknown): value is MaterialCategory {
  return MATERIAL_CATEGORIES.some((category) => value === category);
}
