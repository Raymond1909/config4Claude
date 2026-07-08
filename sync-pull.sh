#!/usr/bin/env bash
# SessionStart hook: 从云端拉取最新配置（整个仓库，不只是 memory）。
#
# 脚本 / plugins/manifest.json 等都通过 git 同步。
# ~/.claude/CLAUDE.md 由用户自行维护，不纳入仓库（避免泄露个人身份）。
#
# 容错策略（修复历史卡死 bug）：
# - 进入前清理可能残留的 rebase/merge 状态，绝不在一个半成品 rebase 上再操作。
# - 用显式 upstream `origin main`，杜绝 "Cannot rebase onto multiple branches"。
# - rebase 冲突 → 直接 abort 放弃本次拉取，不阻塞会话；下次再同步。

REPO="$HOME/claude-config"
[ -d "$REPO" ] || exit 0
cd "$REPO" || exit 0
command -v git >/dev/null 2>&1 || exit 0
git remote get-url origin >/dev/null 2>&1 || exit 0

# 清理残留的 rebase/merge（上次崩溃可能留下）
git rebase --abort 2>/dev/null || true
git merge --abort 2>/dev/null || true
git checkout main 2>/dev/null || true

git fetch origin main 2>/dev/null || { echo "[sync-pull] fetch 失败，跳过"; exit 0; }

# 显式 upstream，避免多分支歧义；autostash 兜底未提交改动；
# 冲突就 abort，不卡死
if ! git rebase --autostash origin/main 2>&1; then
  git rebase --abort 2>/dev/null || true
  echo "[sync-pull] rebase 冲突，已放弃本次拉取，不阻塞会话"
  exit 0
fi

# 自动检测并安装缺失 marketplace（manifest 里有、本地没装的）
python -c "
import json, os, subprocess, sys, shutil
sys.stdout.reconfigure(encoding='utf-8')
manifest = os.path.expanduser('~/claude-config/plugins/manifest.json')
km = os.path.expanduser('~/.claude/plugins/known_marketplaces.json')

if not os.path.exists(manifest):
    sys.exit(0)

try:
    with open(manifest, encoding='utf-8') as f:
        m = json.load(f)
except (json.JSONDecodeError, IOError):
    print('[sync-pull] manifest.json 解析失败，跳过 marketplace 检测')
    sys.exit(0)

local_mps = set()
if os.path.exists(km):
    try:
        with open(km, encoding='utf-8') as f:
            km_data = json.load(f)
        if isinstance(km_data, dict):
            local_mps = set(km_data.keys())
    except (json.JSONDecodeError, IOError):
        pass

needed_mps = {}
for mp in m.get('marketplaces', []):
    if not isinstance(mp, dict):
        continue
    name = mp.get('name')
    source = mp.get('source', '')
    if not name or not source:
        continue
    if name not in local_mps:
        if source.startswith('github:'):
            needed_mps[name] = source[7:]
        else:
            needed_mps[name] = source

if needed_mps:
    if not shutil.which('claude'):
        print(f'[sync-pull] 检测到 {len(needed_mps)} 个未安装 marketplace，claude CLI 不可用：')
        for name in sorted(needed_mps):
            print(f'  {name} ({needed_mps[name]})')
    else:
        for name in sorted(needed_mps):
            repo = needed_mps[name]
            try:
                r = subprocess.run(['claude', 'plugin', 'marketplace', 'add', repo],
                                   capture_output=True, timeout=60, text=True)
                if r.returncode == 0:
                    print(f'[sync-pull] marketplace [OK] {name}')
                else:
                    err = r.stderr.strip() if r.stderr else ''
                    print(f'[sync-pull] marketplace [FAIL] {name}: {err}')
            except subprocess.TimeoutExpired:
                print(f'[sync-pull] marketplace [TIMEOUT] {name}')
            except Exception as e:
                print(f'[sync-pull] marketplace [ERROR] {name}: {e}')
" 2>/dev/null || true

# 自动检测并安装缺失插件（manifest 里有、本地没装的）
python -c "
import json, os, subprocess, sys, shutil
sys.stdout.reconfigure(encoding='utf-8')
manifest = os.path.expanduser('~/claude-config/plugins/manifest.json')
ip = os.path.expanduser('~/.claude/plugins/installed_plugins.json')

if not os.path.exists(manifest):
    sys.exit(0)
if not os.path.exists(ip):
    # 没装过插件，所有 manifest 中的都算缺失，直接走安装逻辑
    local = set()
else:
    try:
        with open(ip, encoding='utf-8') as f:
            data = json.load(f)
        # 防御：Claude Code 可能变更 installed_plugins.json 格式
        if not isinstance(data, dict) or 'plugins' not in data or not isinstance(data['plugins'], dict):
            print('[sync-pull] installed_plugins.json 格式异常（Claude Code 可能变更了内部格式），跳过自动安装')
            print('  手动运行 bash ~/claude-config/install.sh 安装插件')
            sys.exit(0)
        local = set(data['plugins'].keys())
    except (json.JSONDecodeError, IOError, KeyError, TypeError):
        print('[sync-pull] 读取 installed_plugins.json 失败，跳过自动安装')
        print('  手动运行 bash ~/claude-config/install.sh 安装插件')
        sys.exit(0)

try:
    with open(manifest, encoding='utf-8') as f:
        m = json.load(f)
except (json.JSONDecodeError, IOError):
    print('[sync-pull] manifest.json 解析失败，跳过插件检测')
    sys.exit(0)

needed = {p['id'] for p in m.get('plugins', []) if isinstance(p, dict) and 'id' in p}
missing = needed - local
if not missing:
    sys.exit(0)
if not shutil.which('claude'):
    print(f'[sync-pull] 检测到 {len(missing)} 个未安装插件，claude CLI 不可用：')
    for p in sorted(missing): print(f'  {p}')
    print('  请手动跑 bash ~/claude-config/install.sh')
    sys.exit(0)
print(f'[sync-pull] 检测到 {len(missing)} 个未安装插件，自动安装中...')
for pid in sorted(missing):
    try:
        r = subprocess.run(['claude', 'plugin', 'install', pid], capture_output=True, timeout=120, text=True)
        if r.returncode == 0:
            print(f'  [OK] {pid}')
        else:
            print(f'  [FAIL] {pid}（手动跑 install.sh）')
    except subprocess.TimeoutExpired:
        print(f'  [TIMEOUT] {pid}（手动跑 install.sh）')
    except Exception as e:
        print(f'  [ERROR] {pid}: {e}')
print('  安装后需重启 Claude Code 生效')
" 2>/dev/null || true

echo "📋 配置已从云端恢复"
