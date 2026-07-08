#!/usr/bin/env bash
# 把本机已装的插件合并进 plugins/manifest.json。
#
# 用途：在任意一台电脑上跑这个脚本，会把本地 ~/.claude/plugins/ 里的
# installed_plugins.json 和 known_marketplaces.json 合并进 manifest.json，
# 然后由 sync-push.sh commit + push。其他机器 sync-pull.sh 自动安装缺失插件。
#
# 合并策略：旧 manifest ∪ 本地已装（并集）。
# - 装插件永不丢失：即使上次 sync-pull 失败没装上别处推来的插件，
#   本次 sync-push 也不会把它从 manifest 抹掉。
# - 卸载插件不自动同步：本地卸载后 manifest 仍保留条目，
#   如需让其他机器也卸载，手动编辑 manifest.json 删条目。

set -e

python -c "
import json, os, sys
sys.stdout.reconfigure(encoding='utf-8')

ip = os.path.expanduser('~/.claude/plugins/installed_plugins.json')
km = os.path.expanduser('~/.claude/plugins/known_marketplaces.json')
manifest = os.path.expanduser('~/claude-config/plugins/manifest.json')

# ── 校验：Claude Code 内部文件可能随版本改变格式，出问题别炸 ──

def fail(msg):
    print(f'[SKIP] {msg}')
    print(f'  手动编辑 {manifest} 后 git commit 即可')
    sys.exit(0)

if not os.path.exists(ip):
    fail('未找到 installed_plugins.json（这台机器可能没装插件，或 Claude Code 改了插件目录结构）')
if not os.path.exists(km):
    fail('未找到 known_marketplaces.json（Claude Code 可能改了插件目录结构）')

try:
    with open(ip, encoding='utf-8') as f:
        installed = json.load(f)
    with open(km, encoding='utf-8') as f:
        marketplaces = json.load(f)
except (json.JSONDecodeError, IOError) as e:
    fail(f'读取 Claude Code 插件状态文件失败: {e}')

# 校验数据结构（版本升级后字段可能改名/消失）
if not isinstance(installed, dict) or not isinstance(marketplaces, dict):
    fail('installed_plugins.json 或 known_marketplaces.json 结构异常（非 dict），Claude Code 可能变更了格式')
if 'plugins' not in installed or not isinstance(installed['plugins'], dict):
    fail('installed_plugins.json 缺少 plugins 字段或类型异常，Claude Code 可能变更了格式')

# 读旧 manifest 做对比 + 合并
old = {'marketplaces': [], 'plugins': []}
if os.path.exists(manifest):
    try:
        with open(manifest, encoding='utf-8') as f:
            old = json.load(f)
    except (json.JSONDecodeError, IOError):
        print('[WARN] manifest.json 解析失败，将从头重建')
    if not isinstance(old, dict):
        old = {'marketplaces': [], 'plugins': []}

result = {'marketplaces': [], 'plugins': []}

# marketplaces：本地已知 ∪ 旧 manifest 里有但本地没记录的
local_mps_seen = set()
for name, info in marketplaces.items():
    if not isinstance(info, dict):
        continue  # 跳过格式异常的条目
    local_mps_seen.add(name)
    src = info.get('source', {})
    if isinstance(src, dict) and src.get('source') == 'github' and 'repo' in src:
        result['marketplaces'].append({'name': name, 'source': f\"github:{src['repo']}\"})
    elif isinstance(src, dict):
        result['marketplaces'].append({'name': name, 'source': src.get('source', str(src))})
    else:
        result['marketplaces'].append({'name': name, 'source': str(src)})
for m in old.get('marketplaces', []):
    if isinstance(m, dict) and m.get('name') and m['name'] not in local_mps_seen:
        result['marketplaces'].append(m)

# plugins：本地已装 ∪ 旧 manifest 条目（并集）
try:
    local_plugins = set(installed.get('plugins', {}).keys())
except AttributeError:
    fail('installed_plugins.json 中 plugins 字段类型异常，Claude Code 可能变更了格式')

old_plugins = {p['id'] for p in old.get('plugins', []) if isinstance(p, dict) and 'id' in p}
all_plugins = sorted(local_plugins | old_plugins)
result['plugins'] = [{'id': pid} for pid in all_plugins]

# 排序，保证稳定
result['marketplaces'].sort(key=lambda x: x['name'])

# 对比变化（相对旧 manifest）
old_mps = {m['name'] for m in old.get('marketplaces', []) if isinstance(m, dict)}
new_mps = {m['name'] for m in result['marketplaces']}
new_plugins = {p['id'] for p in result['plugins']}

added_mps = new_mps - old_mps
added_plugins = new_plugins - old_plugins
local_removed = old_plugins - local_plugins  # 本地卸载但 manifest 保留

with open(manifest, 'w', encoding='utf-8') as f:
    json.dump(result, f, indent=2, ensure_ascii=False)
    f.write('\n')

print(f'manifest.json 已更新：{len(result[\"marketplaces\"])} marketplace, {len(result[\"plugins\"])} 插件')
print()
print('当前插件：')
for p in result['plugins']:
    mark = ' (NEW)' if p['id'] in added_plugins else ''
    print(f'  {p[\"id\"]}{mark}')
if added_mps:
    print(f'新增 marketplace: {added_mps}')
if local_removed:
    print(f'本地已卸载但 manifest 保留（如需同步卸载，手动删 manifest.json 条目）: {local_removed}')
if not added_mps and not added_plugins and not local_removed:
    print('（无变化）')
print()
print('下一步：')
print('  cd ~/claude-config')
print('  git add plugins/manifest.json')
print('  git commit -m \"sync plugins from local\"')
print('  git push')
"
