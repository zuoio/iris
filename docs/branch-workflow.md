# Iris 分支管理规范

Iris 只长期保留 `develop` 和 `main`。Web 与 Flutter 共用这两条分支，按端独立交付。**日常改动进 `develop`，阶段性成果稳定后由 `develop` 合入 `main`，实际交付版本以 Tag 为准。**

| 长期分支 | 用途 | 改动来源 |
| --- | --- | --- |
| `develop` | 日常开发、跨端集成和发布准备 | 日常提交、临时任务分支、`main` 回合并 |
| `main` | 稳定发布基线 | `develop` 阶段性 PR、基于 `main` 的紧急修复 PR |

两条长期分支都保留，不强推、不改写历史。禁止直接向 `main` 提交或推送。所有 PR 统一使用 **Create a merge commit**，保留原提交和合并边界，不使用 Squash 或 Rebase 合并。`main` 的保护规则应要求 PR 和两项 CI 通过，允许 Merge Commit，不开启线性历史要求。个人维护不强制额外审批。

## 日常开发

Web、Flutter 和仓库改动都直接在 `develop` 上做，不必为每个任务创建分支或 PR。先检查工作区和暂存区，保留无关改动；确认可以安全切换后执行：

```sh
git switch develop
git pull --ff-only origin develop
```

- 每次只暂存当前任务的文件。使用英文 Conventional Commits，单行不超过 72 字符，例如 `feat(web): add gallery filters`、`fix(mobile): preserve draft references`、`docs(repo): update branch workflow`。跨端功能可用 `shared`。
- 按影响范围完成本地检查，运行 `git diff --check` 和 `git diff --cached --check`。用户要求推送时，AI 先按下节维护日志，再执行 `git push origin develop`。若远端已前进，先核对差异，不强推。
- 只有大型实验、并行开发或需要隔离的工作才从最新 `origin/develop` 创建临时分支，如 `feature/studio-redesign`。首次推送用 `git push -u origin HEAD`，经 PR 合回 `develop`，确认合入且没有未推送工作后再删除临时分支。

## AI 推送前维护根目录 CHANGELOG.md

**只有用户明确要求推送时，AI 才启动这套推送流程。** 仅要求编辑、检查或提交不等于授权推送。推送授权不包含合并、打 Tag 或发布；若用户限定了文件范围、只允许推送已有提交或未授权必要的提交，先说明冲突并征求确认，不绕过记录步骤。

1. **确认范围。** 核对当前分支、推送目标、`git status --short`、已暂存和未暂存差异。更新远端引用后，用 `git log --oneline @{upstream}..HEAD`（PowerShell 中将 `@{upstream}..HEAD` 加单引号）核对待推送提交。首次创建远端 `develop` 时以 `origin/main` 为基线；临时分支没有跟踪分支时，用 `origin/develop...HEAD` 查看任务差异（紧急修复用 `origin/main...HEAD`），例如 `git diff --stat origin/develop...HEAD`。不要把合入的基线变化或他人未提交的工作算作本次改动。
2. **读取并归类。** 先读仓库根目录 `CHANGELOG.md` 的「未发布」和近期版本。文件不存在时按下方结构创建；已有文件则沿用其排版，保留历史。用中文概括实际变化和影响，不照抄提交信息，不写凭据、私有路径或未经验证的结论。按 `Web`、`Flutter`、`仓库` 分组，只保留有内容的组。两端表现不同则分别写，共用流程或仓库级变更只写一次。
3. **合并去重。** 对照整个任务的最终效果检查已有条目。同一功能多次推送、修订或补测时更新原条目，不按提交追加；撤销尚未发布的改动时删改对应条目。已发布的历史不重写，后续修复写入「未发布」。仅同步分支、整理日志或没有新增可记录变化时，不制造空条目或空提交。
4. **核对后再推送。** 检查日志差异和待提交文件清单。若日志有变化，在授权范围内随任务提交；任务已提交时另建 `docs(repo): update changelog` 提交，不 amend 已有提交。确认日志已包含在即将推送的提交中，再推送指定分支。无法确认范围、日志有冲突或检查失败时先停下报告。推送后说明目标分支、日志更新或无需改动的原因及验证情况。

新文件示例（条目仅示意）：

```markdown
# Iris 更新日志

## 未发布

### Web
- 修复单张生成失败后重试会重复提交整批任务的问题。

### Flutter
- 导出作品时保留原图分辨率。

### 仓库
- 补充分支合并与发布前的检查步骤。
```

## PR 与 CI

[Iris CI](../.github/workflows/ci.yml) 在推送到 `develop` 或 `main`、创建或更新以 `main` 为目标的 PR 时自动运行，也可用 `workflow_dispatch` 手动运行。推送临时分支或向 `develop` 提 PR 不自动触发 CI；需要合并前验证时手动选择来源分支运行。向 `main` 合并前必须确认最新提交的两项检查均通过，即使只改一端或文档也不例外：

| 必须通过的检查 | 检查内容 |
| --- | --- |
| `Web build` | 在 `apps/web` 运行 `npm ci`、`npm test`、`npm run build`（含类型检查） |
| `Flutter analysis and tests` | 在 `apps/flutter` 使用固定 SDK，运行 `flutter pub get --enforce-lockfile`、`flutter analyze`、`flutter test` |

未触发、跳过、取消或仍在运行都不算通过。若 `main` 的 PR 缺少必需检查，先修正触发配置，不绕过保护。合并后核对目标分支的 CI，失败时暂停发布。

## 阶段性合并与发布

阶段性成果稳定后即可开 `develop` → `main` PR，不要求两端同时有改动。列出各端变化和验证结果，两项 CI 通过后用 Merge Commit 合并并保留 `develop`。**合并不等于发布**：普通合并保留「未发布」，不改版本号、不打 Tag。需要发行版本时按以下步骤操作。

1. **确定范围。** 对比 `origin/main...origin/develop` 并核对各端上次发布的 Tag。发布 PR 会合入 `develop` 的全部差异；按端发布只决定交付哪些产物，不会自动过滤代码。存在不适合进入稳定分支的改动时，先在 `develop` 处理再发布。
2. **整理版本。** 直接在 `develop` 核对版本号和根日志。在「未发布」下方按新到旧插入版本标题，如 `## web-vX.Y.Z（YYYY-MM-DD）`，使用计划交付的 Tag 和实际发布日期，日期变化时在发布前校正。将本次交付条目**移动**到版本下，保留分组并合并重复项。只发 Web 时保留 Flutter 未发布条目；跨端条目按已交付范围拆分，仓库项只归档一次。保留「未发布」标题，不提前归档未交付内容。
3. **合入稳定分支。** 开 `develop` → `main` 的发布 PR，列明版本、产物、验证和回退方案。两项 CI 通过后用 Merge Commit 合入，核对 `main` 合并提交的 CI。保留 `develop`，仅当 `main` 有独有修复等实际改动时才回合并。
4. **构建并验收。** 从确定的 `main` 提交构建交付物，记录 SHA。Web 验证生产构建和启动；Android 在 `apps/flutter` 运行 `flutter build apk --release`，核对 APK 版本、包名、签名、启动及覆盖更新兼容性。Flutter CI 不构建 APK，也不能替代设备验收。
5. **标记交付。** 仅在明确授权发布且验收通过后，给实际构建并验证的提交打 Tag。Web 用 `web-vX.Y.Z`，Android 用 `android-vX.Y.Z`。两端同版本、同提交且同步交付时，可共用 `vX.Y.Z` 和一份 GitHub Release，附 Web 预构建包与 Android APK。发布说明取自对应版本日志。普通合并不打 Tag，不移动已发布的 Tag。

## 紧急修复与撤销

- 线上故障不能等待下次常规发布时，从最新 `origin/main` 切出临时分支，例如 `hotfix/startup-crash`。只带必要修复、测试和日志，向 `main` 提 PR，执行相同的 CI、Merge Commit 和发布验收。随后尽快通过 `main` → `develop` PR 回合并，核对日志不重复、不丢失 `develop` 上的未发布条目。
- 撤销整个合并时，从受影响的目标分支切出临时分支，先核对合并提交的父节点。确认第一父节点为合并前的目标分支后，执行 `git revert -m 1 <合并提交SHA>`，同步修正日志，再通过 PR 合回。不要重置或强推长期分支。涉及 SQLite 迁移时另行确认备份和数据恢复方案，撤销代码不等于回滚数据。
