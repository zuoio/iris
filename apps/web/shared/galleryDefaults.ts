// Style text and recipe wording adapted from ai-pose-gallery-zh-main/src/services/aiGenerator.ts.
// Copyright (c) 2026 Anhao. See apps/web/public/third-party-notices.txt (MIT).
import type { CreativeSettings, PromptTemplate, StylePreset } from "./types";

export const DEFAULT_GALLERY_STYLE_ID = "portrait-photo";

const promptIntro = "请根据提供的 3 张参考图，生成一张完整的真实人物照片：";

const templateLines = {
  person: "• 人物：保持${person.image}中人物的脸型、五官、发型和发色一致，所有裸露皮肤与脸部肤色统一。",
  costume: "• 服装：穿上${costume.image}中的整套服装和配饰（${costume.instruction}），颜色、款式和面料以参考图为准。",
  pose: "• 姿势：按照${pose.image}中的动作和镜头角度摆姿势（${pose.instruction}），不复制姿势图中人物或模型的外观。",
  style: "• 风格：${style.instruction}。人物比例协调，手部与五官自然，光影统一。",
};

const sourceTemplate: PromptTemplate = {
  id: "reference-scene",
  name: "按参考图创作",
  body: [promptIntro, templateLines.person, templateLines.costume,
    templateLines.pose, templateLines.style, "画面中没有任何文字、标志或水印。"].join("\n"),
};

const previousSourceBody = ["${recipe.intro}", "${person.line}", "${costume.line}", "${pose.line}",
  "${recipe.faceless}", "${style.line}", "画面中没有任何文字、标志或水印。"].join("\n");

export const DEFAULT_CREATIVE_SETTINGS: CreativeSettings = {
  revision: 0,
  activeTemplateId: sourceTemplate.id,
  templates: [sourceTemplate],
  styles: [
    { id: DEFAULT_GALLERY_STYLE_ID, name: "写实人像写真", description: "写实商业摄影级质感，85mm 人像镜头，自然柔和光影，真实肌肤纹理与织物细节，8k 高清画质。" },
    { id: "editorial", name: "日韩杂志画报", description: "日韩时尚穿搭杂志画报风格，干净极简摄影棚背景，高级色调，突出人物颜值与服装剪裁。" },
    { id: "film", name: "复古胶片写真", description: "35mm 富士胶片摄影质感，轻微胶片颗粒，柔和复古暖调，自然街拍光影与电影呼吸感。" },
    { id: "semi_real", name: "2.5D 游戏原画立绘", description: "2.5D 半写实高精度游戏角色原画，唯美厚涂光影，精致五官与华丽布料金属质感。" },
    { id: "illustration", name: "日系二次元插画", description: "日系精致二次元插画风格，细腻赛璐璐与厚涂光影过渡，动漫角色立绘质感，色彩通透干净。" },
    { id: "cel_anime", name: "新海诚感动画电影", description: "动画电影级画面质感，清澈高饱和光影，细腻体积光与发丝高光，干净唯美的动漫色彩。" },
    { id: "manga", name: "日式黑白漫画网点", description: "日本黑白漫画原稿风格，利落精准的G笔线稿，细腻漫画网点纸阴影与层次对比。" },
    { id: "render3d", name: "3D 次世代角色渲染", description: "Unreal Engine 5 / Octane Render 次世代 3D 角色渲染，细腻次表面散射肌肤材质，电影级布光。" },
    { id: "chibi_box", name: "3D 潮玩手办质感", description: "高品质 PVC 涂装完成品手办质感，柔和摄影棚柔光箱布光，精致材质高光与微距景深。" },
    { id: "cyberpunk", name: "赛博朋克霓虹", description: "赛博朋克科幻视觉风格，雨夜霓虹冷暖双色轮廓光，未来感材质反光与电影级氛围。" },
    { id: "character-sheet", name: "角色设定集立绘（纯白底）", description: "标准角色设定集全身立绘，纯白干净无杂物背景，均匀漫反射布光，清晰展示全身服装结构与配饰细节。" },
  ],
};

const legacyTemplate: PromptTemplate = {
  id: sourceTemplate.id, name: sourceTemplate.name,
  body: "请结合参考图创作一张构图自然、细节清晰的独立画面。\n${person.instruction}\n${pose.instruction}\n${costume.instruction}\n${style.instruction}",
};
const legacyStyles: StylePreset[] = [
  { id: "portrait-photo", name: "写实人像", description: "自然柔和的光线，真实的肌肤和织物纹理，85mm 人像摄影质感。" },
  { id: "editorial", name: "时装画报", description: "极简摄影棚，干净的色调，突出服装剪裁、面料与配饰。" },
  { id: "film", name: "复古胶片", description: "细微胶片颗粒、柔和暖调、自然环境光和电影静帧的氛围。" },
  { id: "illustration", name: "二次元插画", description: "干净利落的线条、层次清晰的赛璐璐光影和通透色彩。" },
  { id: "character-sheet", name: "角色设定立绘", description: "全身角色立绘，干净浅色背景，均匀光线，清晰展示服装结构。" },
];

export function upgradeGalleryDefaults(settings: Omit<CreativeSettings, "revision">, maxStyles: number) {
  const defaults = DEFAULT_CREATIVE_SETTINGS;
  const existing = new Map(settings.styles.map((style) => [style.id, style]));
  for (const original of defaults.styles) {
    const legacy = legacyStyles.find(({ id }) => id === original.id);
    const saved = existing.get(original.id);
    if (legacy && saved?.name === legacy.name && saved.description === legacy.description) existing.set(original.id, original);
    else if (!legacy && !saved && existing.size < maxStyles) existing.set(original.id, original);
  }
  return {
    activeTemplateId: settings.activeTemplateId,
    templates: settings.templates.map((template) => template.id === legacyTemplate.id && template.name === legacyTemplate.name
      && template.body === legacyTemplate.body ? sourceTemplate : template),
    styles: [...existing.values()],
  };
}

export function migrateGalleryTemplate(template: PromptTemplate, legacyInstructions: boolean): PromptTemplate {
  const normalized = template.body.replace(/\r\n/g, "\n");
  if (template.id === sourceTemplate.id && (normalized === previousSourceBody
    || (legacyInstructions && normalized === previousSourceBody.replaceAll(".line}", ".instruction}")))) {
    return { ...template, body: sourceTemplate.body };
  }
  // Expand deprecated tokens to editable text without replacing the user’s surrounding prose.
  type Role = keyof typeof templateLines;
  const body = template.body
    .replace(/\$\{\s*recipe\.intro\s*\}|\$recipe\.intro(?!\w|\.[A-Za-z_])/g, promptIntro)
    .replace(/\$\{\s*(person|pose|costume|style)\.line\s*\}|\$(person|pose|costume|style)\.line(?!\w|\.[A-Za-z_])/g,
      (_match, braced: Role | undefined, bare: Role) => templateLines[braced ?? bare]);
  const migrated = legacyInstructions ? body.replace(/^([ \t]*)\$\{[ \t]*(person|pose|costume|style)\.instruction[ \t]*\}([ \t]*)(?=\r?$)/gm,
    (_match, before: string, role: Role, after: string) => before + templateLines[role] + after) : body;
  return migrated === template.body ? template : { ...template, body: migrated };
}
