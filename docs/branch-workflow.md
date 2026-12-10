# Iris 分支管理规范

Iris 只维护一条长期分支 `main`。日常改动使用短期任务分支，实际发布时按需打 Tag。Web 与 Flutter 共用主线，但可以独立发布；`main` 上的改动已通过合并检查，不代表两端都已发布。

## 分支命名

- 不直接在 `main` 上提交或向它推送改动。每个任务从最新的 `origin/main` 创建一个分支，合并后删除。
- 格式为 `<范围>/<任务>`，不加工具或人员前缀。范围用 `web`（包括 Web 前端和服务端）、`mobile`（Flutter）或 `repo`（仓库级、跨端改动）；任务用简短的小写英文，单词用连字符分隔。
- 示例：`web/retry-generation`、`mobile/fix-image-export`、`repo/update-readme`。用 Conventional Commits 区分 `feat`、`fix`、`docs` 等，不为它们另设分支类型。
- 不长期维护 `develop`、`release`、`hotfix` 或端专属分支。历史分支不必为启用这套流程而改名或删除。

## 日常流程

从仓库根目录开始。先用 `git status --short` 确认没有会被误带入新任务的改动，再从远端主线切出分支：

```sh
git fetch origin
git switch -c web/retry-generation origin/main
```

1. 做完本次改动并提交，只暂存本任务涉及的文件。用 `git push -u origin HEAD` 推送任务分支。
2. 开一个目标为 `main` 的 PR。一个 PR 只做一件事，描述写清「改了什么、怎么验证」。还未准备好合并时可先开 Draft PR。
3. 自查 PR 的差异，等 [Iris CI](../.github/workflows/ci.yml) 的 `Web build` 和 `Flutter analysis and tests` 都通过后再合并。Web 检查包含集成测试和构建；Flutter 检查包含静态分析和测试。个人维护无需额外审批。
4. 使用 **Squash and merge**，让 `main` 上一个提交对应一个完整改动。合并后删除任务分支。仓库设置支持时，建议为 `main` 要求通过 PR 合并和通过上述两项 CI 检查，不要求必需审批。

## 紧急修复与撤销

紧急修复仍从 `origin/main` 开短期分支，只提交必要的修复并走同样的 PR 检查。若要撤销刚合入的改动，在任务分支上用 `git revert <合并后的提交 SHA>` 创建反向提交，再通过 PR 合入；不要重置或强推 `main`。涉及 SQLite 数据迁移时，单独确认备份和数据回退方式，不能把撤销代码当成回滚数据。

## 发布

只在确实需要标记交付版本时打 Tag，指向已构建并验证的交付物对应的提交。Web 与 Android 可分别使用 `web-vX.Y.Z` 和 `android-vX.Y.Z`，不要求同步发布。Android 发布前另行构建并验证 APK；Flutter CI 通过不代表 APK 已构建。普通开发合并不必打 Tag，也不需要发布分支。

两端使用同一版本号且同步交付时，可用一个 `vX.Y.Z` Tag 和一份 GitHub Release，分别附上同一提交构建的 Web 预构建包和 Android APK。这不改变两端可以独立发布的规则。
