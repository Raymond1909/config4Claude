#!/usr/bin/env bash
# SessionEnd hook: 把本次对话产生的配置变化提交并推送到云端。
#
# 同步范围：整个仓库（脚本、模板、plugins/manifest.json 等）。
# .gitignore 负责过滤敏感文件（settings.json、.money-state.json 等）。
#
# 容错策略（修复历史卡死 bug）：
# - 进入前清理残留 rebase/merge，绝不在半成品 rebase 里再 commit。
# - 先 commit 本地改动，再 rebase 到 origin/main；冲突 → abort 保留本地 commit，
#   下次重试，而不是把垃圾推上去。
# - 用显式 upstream `origin main`，避免 "Cannot rebase onto multiple branches"。
# - commit 前安全检查：暂存区若混入 settings.json / .money-state.json 则跳过本次推送。

REPO="$HOME/claude-config"
[ -d "$REPO" ] || exit 0
cd "$REPO" || exit 0
command -v git >/dev/null 2>&1 || exit 0
git remote get-url origin >/dev/null 2>&1 || exit 0

# 清理残留 rebase/merge
git rebase --abort 2>/dev/null || true
git merge --abort 2>/dev/null || true
git checkout main 2>/dev/null || true

# 0. 自动同步本机插件到 manifest（静默；有变化才被 git add 捕获）
bash "$REPO/plugins/sync-from-local.sh" >/dev/null 2>&1 || true

# 1. 暂存所有改动（.gitignore 会过滤掉 settings.json 等敏感文件）
git add -A

# 2. 安全检查：防止 .gitignore 失效时误提交敏感文件
LEAKED=$(git diff --cached --name-only | grep -E '^(settings\.json|\.money-state\.json)$' || true)
if [ -n "$LEAKED" ]; then
  echo "[sync-push] ⚠️ 检测到敏感文件被暂存，跳过本次推送："
  echo "$LEAKED"
  git reset HEAD -- settings.json .money-state.json 2>/dev/null || true
fi

# 3. 有改动才 commit
if ! git diff --cached --quiet; then
  git commit -m "auto: sync config ($(date +%Y-%m-%d))" >/dev/null
fi

# 4. 拉云端最新，把本地 commit rebase 到 origin/main 之上
git fetch origin main 2>/dev/null || { echo "[sync-push] fetch 失败"; exit 0; }
if ! git rebase --autostash origin/main 2>&1; then
  git rebase --abort 2>/dev/null || true
  echo "[sync-push] rebase 冲突，已放弃本次推送（本地 commit 保留，下次重试）"
  exit 0
fi

# 5. 推送
git push origin main 2>&1 || { echo "[sync-push] push 失败"; exit 0; }
echo "☁️  配置已推送到云端"
