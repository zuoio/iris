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
  person: ["name", "description", "image", "instruction", "line"],
  pose: ["name", "description", "image", "instruction", "line"],
  costume: ["name", "description", "image", "instruction", "line"],
  style: ["name", "description", "instruction", "line"],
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
    const { category, source, name, description, view, poseImage, hairDescription } = material;
    const image = `图${index + 1}`;
    values.set(`${category}.name`, name);
    values.set(`${category}.description`, description);
    values.set(`${category}.image`, image);
    let instruction: string;
    if (category === "person") {
      const hair = hairDescription ? `（${hairDescription}）` : "";
      const outfit = costumeIndex < 0 ? `保留${image}人物原有可见服装与配饰，不复制姿势参考图的服装或白模外观。` : "";
      instruction = `• 人物：${image}中的人物，保持其脸型、五官、发型${hair}和发色一致。人物的肤色必须与${image}人物一致，所有裸露皮肤（包括服装镂空处露出的皮肤）必须与脸部肤色统一，统一后的肤色与质感按风格要求呈现。${outfit}`;
    } else if (category === "costume") {
      const title = source === "builtin" ? `（参考名称：${name}）` : "";
      instruction = `• 服装：让人物穿上${image}中展示的整套服装和配饰${title}，每件单品的颜色、款式、面料与配饰都以${image}为准${title ? "，名称仅作辅助说明" : ""}。`;
    } else {
      const wear = costumeIndex >= 0 ? `，穿着图${costumeIndex + 1}的服装` : "";
      const appearance = `${photo ? "最终画面中的人物是真人，皮肤真实自然" : "人物的肤色与质感按风格要求呈现"}${wear}`;
      const angle = view ? `（${view}）` : "";
      instruction = poseImage === "depth"
        ? `• 姿势：按照${image}深度图中的身体动作、镜头角度和前后空间关系摆姿势${angle}；深度图只是构图示意，不复制灰度图外观，${appearance}。`
        : source === "local"
          ? `• 姿势：按照${image}中的人物动作和镜头角度摆姿势；仅参考姿势与构图，不复制${image}人物的外观与服装，${appearance}。`
          : `• 姿势：按照${image}中人体模型的动作和镜头角度摆姿势（${name}）；${image}只是动作示意，${appearance}。`;
    }
    const fragment = category === "person" ? hairDescription || description || name : category === "costume"
      ? (source === "local" ? description || name : `参考名称：${name}`)
      : (source === "local" ? description || name : `${name}${poseImage === "depth" ? " · 深度图" : ""}`);
    values.set(`${category}.instruction`, fragment);
    values.set(`${category}.line`, instruction + (source === "local" && description ? description : ""));
  });
  if (style) {
    values.set("style.name", style.name);
    values.set("style.description", style.description);
    const styleInstruction = style.description.trim();
    values.set("style.instruction", styleInstruction.replace(/[。！!？?；;.]+$/, "").trimEnd());
    const styleSentence = /[。！？.!?]$/.test(styleInstruction) ? styleInstruction : `${styleInstruction.replace(/[；;]$/, "")}。`;
    values.set("style.line", `• 风格：${styleSentence} ${faceless ? "人物比例协调，手部自然，脸部无五官，光影统一。" : "人物比例协调，手部与五官自然，光影统一。"}`);
  }
  const result = body.replace(placeholders(), (_match, braced: string | undefined, bare: string) => values.get((braced ?? bare).trim()) ?? "");
  const appendStyle = style && ![...body.matchAll(placeholders())].some(([, braced, bare]) => (braced ?? bare).trim().startsWith("style."));
  return [result, appendStyle ? values.get("style.line") : ""].filter(Boolean).join("\n")
    .split("\n").map((line) => line.trimEnd()).filter((line) => line.trim()).join("\n").trim();
}

export function isMaterialCategory(value: unknown): value is MaterialCategory {
  return MATERIAL_CATEGORIES.some((category) => value === category);
}
