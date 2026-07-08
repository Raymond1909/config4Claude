#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Claude Code 状态栏。

显示：目录 | 📁(同步状态) | 模型 | 上下文剩余%

同步状态符号（只读 git，绝不 push/pull）：
  无符号 —— 本地干净，与云端一致
  *      —— 仓库有未提交改动（本次对话刚改过，还没 commit）
  ↑      —— 有本地 commit 还没推送到云端

statusLine 每次刷新都会跑本脚本，所以只做只读操作、带超时兜底。
"""
import sys, os, json, subprocess


def repo_status(repo):
    """返回同步状态符号。失败返回 ''。"""
    flag = ''
    try:
        # 未提交改动（工作区或暂存区）
        r = subprocess.run(
            ['git', '-C', repo, 'status', '--porcelain'],
            capture_output=True, text=True, timeout=2)
        if r.stdout.strip():
            flag = '*'
        else:
            # 有本地 commit 未推送到 origin/main
            r2 = subprocess.run(
                ['git', '-C', repo, 'log', 'origin/main..HEAD', '--oneline'],
                capture_output=True, text=True, timeout=2)
            if r2.stdout.strip():
                flag = '↑'
    except Exception:
        pass
    return flag


def main():
    try:
        d = json.loads(sys.stdin.read())
    except Exception:
        d = {}

    cwd = os.path.basename(d.get('workspace', {}).get('current_dir', '') or '')
    model = d.get('model', {}).get('display_name', '') or ''
    ctx = d.get('context_window', {}).get('remaining_percentage')

    parts = []
    if cwd:
        parts.append(cwd)

    repo = os.path.expanduser('~/claude-config')
    if os.path.isdir(repo):
        flag = repo_status(repo)
        parts.append(f'📁{flag}')

    if model:
        parts.append(model)
    if ctx is not None:
        parts.append(f'{ctx}%')

    print(' | '.join(parts))


if __name__ == '__main__':
    main()
