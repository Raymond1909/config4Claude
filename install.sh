#!/usr/bin/env bash
# Claude Code 配置安装/同步脚本
# 在新电脑上运行此脚本，自动：
#   1. 把仓库里的 skills 链接到 ~/.claude/skills/（如有 skills/ 目录）
#   2. 按 plugins/manifest.json 安装插件
#   3. 部署 settings.local.template.json 到 ~/.claude/settings.local.json（ccswitch 不动它）
#   4. 合并 settings.template.json 到 ~/.claude/settings.json（保留本地 token）
#
# 注：全局指令文件 ~/.claude/CLAUDE.md 需自行创建（本仓库不含，避免泄露个人身份）。
#     Windows 下真软链需要管理员/开发者模式，改用硬链接（同分区才能用）。

set -e

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILLS_SRC="$REPO_DIR/skills"
SKILLS_DST="$HOME/.claude/skills"

echo "📦 Claude Config 安装脚本"
echo "仓库目录: $REPO_DIR"
echo ""

# ——— 1. 提示创建全局 CLAUDE.md（本仓库不含，避免泄露个人身份） ———
mkdir -p "$HOME/.claude"
if [ ! -f "$HOME/.claude/CLAUDE.md" ]; then
    echo "📝 未检测到 ~/.claude/CLAUDE.md"
    echo "   全局指令文件需自行创建：写入你的身份、回答风格偏好、项目背景等。"
    echo "   参考：https://docs.anthropic.com/en/docs/claude-code/memory"
else
    echo "📝 已检测到 ~/.claude/CLAUDE.md，保留不动"
fi
echo ""

# ——— 2. 部署 skills（软链，可选） ———
mkdir -p "$SKILLS_DST"
if [ ! -d "$SKILLS_SRC" ]; then
    echo "🧩 仓库无 skills/ 目录，跳过 skills 部署（如需使用，自行创建 skills/ 后重跑）"
else
    echo "🧩 部署 skills..."
    linked=0
    skipped=0
    for skill_dir in "$SKILLS_SRC"/*; do
        [ -d "$skill_dir" ] || continue
        skill_name="$(basename "$skill_dir")"
        target="$SKILLS_DST/$skill_name"

        if [ -L "$target" ]; then
            echo "  ⏭  跳过（已是软链接）: $skill_name"
            skipped=$((skipped + 1))
        elif [ -d "$target" ]; then
            echo "  ⚠️  目标已存在实文件夹: $skill_name（如需替换请先手动删除）"
            skipped=$((skipped + 1))
        else
            ln -s "$skill_dir" "$target"
            echo "  ✅ 已链接: $skill_name"
            linked=$((linked + 1))
        fi
    done
    echo "完成！共链接 $linked 个，跳过 $skipped 个"
fi
echo ""

# ——— 3. 安装插件 ———
MANIFEST="$REPO_DIR/plugins/manifest.json"
if [ -f "$MANIFEST" ]; then
    echo "🔌 安装插件..."
    if ! command -v claude >/dev/null 2>&1; then
        echo "  ⚠️  claude CLI 不可用，请手动安装以下插件："
        python -c "
import json, os
with open(os.path.join(os.path.expanduser('~'), 'claude-config', 'plugins', 'manifest.json')) as f:
    m = json.load(f)
for mp in m.get('marketplaces', []):
    print(f\"  claude plugin marketplace add {mp['source']}\")
for p in m.get('plugins', []):
    print(f\"  claude plugin install {p['id']}\")
"
    else
        python -c "
import json, os
with open(os.path.join(os.path.expanduser('~'), 'claude-config', 'plugins', 'manifest.json')) as f:
    m = json.load(f)
for mp in m.get('marketplaces', []):
    print(f\"{mp['name']}|{mp['source']}\")
" | while IFS='|' read -r name source; do
            if claude plugin marketplace list 2>/dev/null | grep -q "$name"; then
                echo "  ⏭  marketplace 已存在: $name"
            else
                claude plugin marketplace add "$source" 2>/dev/null && \
                    echo "  ✅ marketplace 已添加: $name" || \
                    echo "  ⚠️  marketplace 添加失败: $name"
            fi
        done
        python -c "
import json, os
with open(os.path.join(os.path.expanduser('~'), 'claude-config', 'plugins', 'manifest.json')) as f:
    m = json.load(f)
for p in m.get('plugins', []):
    print(p['id'])
" | while IFS= read -r plugin_id; do
            if claude plugin list 2>/dev/null | grep -q "$plugin_id"; then
                echo "  ⏭  插件已安装: $plugin_id"
            else
                claude plugin install "$plugin_id" 2>/dev/null && \
                    echo "  ✅ 插件已安装: $plugin_id" || \
                    echo "  ⚠️  插件安装失败: $plugin_id（重启 Claude Code 后重试）"
            fi
        done
    fi
else
    echo "🔌 未找到 plugins/manifest.json，跳过插件安装"
fi
echo ""

# ——— 4. 部署 settings.local.json（持久配置：不会被 ccswitch 覆盖） ———
echo "🔒 部署 settings.local.json..."
python -c "
import json, os, sys
sys.stdout.reconfigure(encoding='utf-8')
tf = os.path.join(os.path.expanduser('~'), 'claude-config', 'settings.local.template.json')
sf = os.path.join(os.path.expanduser('~'), '.claude', 'settings.local.json')

if not os.path.exists(tf):
    print('  [WARN] 未找到 settings.local.template.json，跳过')
    sys.exit(0)

with open(tf, 'r', encoding='utf-8') as f:
    template = json.load(f)

local = {}
if os.path.exists(sf):
    with open(sf, 'r', encoding='utf-8') as f:
        local = json.load(f)

# permissions: 保留已有的（用户手动加的规则）
# statusLine, hooks, hasCompletedOnboarding: 始终用模板的
for k, v in template.items():
    if k == 'permissions' and k in local:
        continue  # 保留本地 permissions
    local[k] = v

with open(sf, 'w', encoding='utf-8') as f:
    json.dump(local, f, indent=2, ensure_ascii=False)
    f.write('\n')

print('  [OK] settings.local.json 已部署（ccswitch 不会覆盖此文件）')
"
echo ""

# ——— 5. 合并 settings 配置 ———
echo "🔧 合并 settings 配置..."
python -c "
import json, os, sys
sys.stdout.reconfigure(encoding='utf-8')
sf = os.path.join(os.path.expanduser('~'), '.claude', 'settings.json')
tf = os.path.join(os.path.expanduser('~'), 'claude-config', 'settings.template.json')

if not os.path.exists(tf):
    print('  [WARN] 未找到 settings.template.json，跳过')
    sys.exit(0)

with open(tf, 'r', encoding='utf-8') as f:
    template = json.load(f)

if os.path.exists(sf):
    with open(sf, 'r', encoding='utf-8') as f:
        local = json.load(f)
    # env: 保留本地（含真实 token），模板仅补全缺失字段
    local_env = local.get('env', {})
    for k, v in template.get('env', {}).items():
        if k not in local_env:
            local_env[k] = v
    local['env'] = local_env
    # 其他顶层字段: 模板补全缺失
    # 注：hooks、statusLine、hasCompletedOnboarding 已迁至 settings.local.json
    for k, v in template.items():
        if k == 'env':
            continue
        if k not in local:
            local[k] = v
    with open(sf, 'w', encoding='utf-8') as f:
        json.dump(local, f, indent=2, ensure_ascii=False)
    print('  [OK] settings.json 已合并（token 未变）')
else:
    import shutil
    shutil.copy2(tf, sf)
    print('  [OK] 已从模板创建 settings.json')
    print('  [WARN] 请编辑 ' + sf + ' 填入你的 API token')
"

echo ""
echo "下一步："
echo "  1. 如果还没配置 GitHub SSH key，请先完成 SSH 配置"
echo "  2. 填入 API token：编辑 ~/.claude/settings.json 的 env（参考 README）"
echo "  3. 自建 ~/.claude/CLAUDE.md 写入你的全局指令（身份/回答风格/项目背景）"
echo "  4. 重启 Claude Code 即可使用"
