# config4Claude — Claude Code 配置多机同步框架

一套用 git 在多台电脑间同步 Claude Code 配置的方案：SessionStart 自动 pull、SessionEnd 自动 commit+push，附带插件清单同步、状态栏同步指示、ccswitch 切模型后自恢复。

> 本仓库只含**框架**（脚本 + 模板 + 插件清单）。全局指令文件 `CLAUDE.md` 和自定义 `skills/` 不含（涉及个人身份/隐私），需自行创建。

## 📦 包含内容

- **plugins/manifest.json** — 插件清单（记录装了哪些插件、从哪些 marketplace 装），跨机器同步
- **settings.template.json** — settings.json 的模板（不含敏感 token）
- **settings.local.template.json** — settings.local.json 的模板（statusLine、hooks 等持久配置，不会被 ccswitch 覆盖）
- **install.sh** — 一键安装脚本（软链 skills + 装插件 + 合并 settings + 部署 settings.local.json）
- **sync-pull.sh** — SessionStart 时跑：拉取云端最新配置（整个仓库）
- **sync-push.sh** — SessionEnd 时跑：把本地改动 commit 并 push 到云端（整个仓库）
- **statusline.py** — 状态栏脚本：显示目录 / 仓库同步状态 / 模型 / 上下文

## 🚀 在新电脑上使用

### 1. 克隆仓库（必须放到 `~/claude-config`）
```bash
git clone git@github.com:<你的GitHub用户名>/config4Claude.git ~/claude-config
```
脚本里硬编码了 `~/claude-config` 路径，所以必须 clone 到这个位置。

### 2. 运行安装脚本
```bash
cd ~/claude-config
bash install.sh
```
脚本会自动完成：
- 软链接 `skills/` 到 `~/.claude/skills/`（如有 skills/ 目录）
- 按 `plugins/manifest.json` 安装插件（需要 claude CLI；不可用则打印手动命令）
- 部署 `settings.local.json`（statusLine + hooks）
- 合并 `settings.template.json` 到 `~/.claude/settings.json`（保留本地 token）

### 3. 填入 API token（仅首次）
用你习惯的编辑器打开 `~/.claude/settings.json`，把 env 里的 `ANTHROPIC_AUTH_TOKEN` / `ANTHROPIC_BASE_URL` / 模型名改成你自己的。

```bash
# 任选其一：
code ~/.claude/settings.json      # VS Code
vim ~/.claude/settings.json       # Vim
nano ~/.claude/settings.json      # Nano
```

### 4. 自建全局 CLAUDE.md
本仓库不含 `CLAUDE.md`（避免泄露个人身份）。自行创建 `~/.claude/CLAUDE.md`，写入你的身份、回答风格偏好、项目背景等全局指令，所有项目生效。

参考：https://docs.anthropic.com/en/docs/claude-code/memory

### 5. 验证插件
```bash
claude plugin list
```
若未自动安装，手动跑（命令见 `plugins/README.md`）。

## 🔄 自动同步

配置由 `settings.local.json` 里的两个 hook 驱动，全自动：

- **开对话时（SessionStart）** — 跑 `sync-pull.sh`：`git fetch` + `git rebase --autostash origin/main` 拉取云端最新。
- **结束对话时（SessionEnd）** — 跑 `sync-push.sh`：先 commit 本地改动，再 rebase 到云端最新，最后 `git push`。

同步范围是**整个仓库**（脚本、模板、plugins/manifest.json 等）。`settings.json` 含 token 不会被同步（.gitignore 忽略）。

如需手动触发一次同步（不等对话结束）：
```bash
bash ~/claude-config/sync-push.sh
```

## 📊 状态栏同步指示

底部状态栏显示仓库同步状态，格式：`目录 | 📁标记 | 模型 | 上下文%`

- `📁` —— 本地干净，与云端一致
- `📁*` —— 有未提交改动（本次对话刚改过，等 SessionEnd 才 commit/push）
- `📁↑` —— 已 commit 但还没推送（上次 push 失败，或对话还没结束）

> `*` 在对话进行中出现是**正常的**——你刚改了配置，还没到 SessionEnd 推送。关对话时看到 `☁️ 配置已推送到云端`，下次开就变回干净的 `📁`。
>
> 一直挂 `↑` 不消说明 push 出问题了，手动跑 `! bash ~/claude-config/sync-push.sh` 看报错。

## 🔌 插件同步

本仓库同步插件**清单**（`plugins/manifest.json`），包含插件 ID 和 marketplace 信息。不同步插件缓存（体积大、含绝对路径）。

- **新机器**：跑 `install.sh` 自动按清单安装市场 + 插件
- **本机装新插件后**：关对话时 `sync-push.sh` 自动更新清单并 push（不用手动编辑 manifest）
- **另一台机器**：开对话时 `sync-pull.sh` 先检测缺失 **marketplace** 并 `claude plugin marketplace add`，再检测缺失**插件**并 `claude plugin install`。全程无需手动干预

合并策略是**并集**（旧 manifest ∪ 本地已装），永不丢失插件条目。卸载插件需手动编辑 `manifest.json`。详见 `plugins/README.md`。

## 🛠️ 同步脚本的容错

脚本是吃过亏后加固的，主要防"rebase 卡死导致同步静默失效"：

- 每次进入先 `git rebase --abort` / `git merge --abort` 清理上次可能残留的半成品状态。
- 用显式 upstream `origin main`，避免 `Cannot rebase onto multiple branches`。
- rebase 冲突就 `--abort` 放弃本次，**绝不把冲突标记 commit 进去**。
- `--autostash` 兜底未提交改动。
- `sync-push.sh` 在 commit 前检查暂存区，防止 `.gitignore` 失效时误提交 `settings.json`（token 泄露）。

## 🔍 怎么看 hook 输出 / 排查

开/关 Claude 对话时，hook 输出会直接显示在界面里：
```
SessionStart:resume hook success: 📋 配置已从云端恢复
```
正常会看到：
- 开对话：`📋 配置已从云端恢复`
- 关对话：`☁️  配置已推送到云端`

出现 `[sync-pull] rebase 冲突` 或 `[sync-push] push 失败` 说明这次没同步成功，直接跑脚本看完整输出：
```
! bash ~/claude-config/sync-pull.sh
! bash ~/claude-config/sync-push.sh
```

## 🔒 安全说明

**API token 等敏感信息不会同步到本仓库**。
- `settings.json` 在 `.gitignore` 里显式忽略
- `sync-push.sh` commit 前会检查暂存区，防止误提交
- 每台电脑单独配置 `~/.claude/settings.json` 的 env

## 🔄 模型切换（ccswitch）后恢复配置

如果你用 **ccswitch** 等第三方工具切换 API / 模型，它会把 `settings.json` 重置为只含 `env` 的最小文件，**状态栏和自动同步 hooks 会消失**。

不用担心——`statusLine`、`hooks`、`hasCompletedOnboarding` 这些持久配置存在 `~/.claude/settings.local.json` 里，ccswitch 不会碰它。

切完模型后如果状态栏没了，跑：
```bash
bash ~/claude-config/install.sh
```
会重新部署 `settings.local.json` 并补全 `settings.json` 的缺失 env 字段。重启 Claude Code 即恢复。

> **原理**：Claude Code 会合并 `settings.json` + `settings.local.json`。ccswitch 只覆写前者，后者不动。把与 API 无关的配置放在 `.local.json` 里，切模型不受影响。

---

## 📝 手动操作示例

修改了任何文件后（不想等 SessionEnd）：
```bash
cd ~/claude-config
git add .
git commit -m "描述你改了什么"
git push
```

## 📝 后记

本人 2020 年上大学，2024 年本科直博。上大学那会儿还没有当前意义上的 AI，本科毕业那年 AI 才开始冒头，那时候又贵又难用。到了现在，花个几十块钱，不需要什么 coding plan，就能靠 AI 做出一个像模像样的项目，甚至发到 GitHub 上。

高考完第一次知道 GitHub，觉得这东西真酷。但点进去全是看不懂的词——就说这次做这个项目，add、commit、push 三个最基础的命令，我之前完全不知道什么意思，是边做边查、跟 AI 来回磨才搞明白的。一点点翻资料，终于把这个项目怼上线了。姑且能用了吧……应该。

欢迎大家批评指正。

还记得以前刷知乎的时候，看别人说什么"GitHub 要刷 star""要经营主页"之类的，当时觉得离自己特别远。没想到几年后，我也发了一个上去。

## 📄 License

[MITNC-1.1](LICENSE)
