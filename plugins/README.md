# 插件同步

本目录只同步**插件清单**（`manifest.json`），不同步插件缓存（cache/marketplaces/data 目录体积大、含绝对路径）。

## 清单格式

```json
{
  "marketplaces": [{"name": "...", "source": "github:owner/repo"}],
  "plugins": [{"id": "plugin-name@marketplace-name"}]
}
```

## 新机器安装

跑 `bash ~/claude-config/install.sh` 会自动读清单并安装。如果 claude CLI 不可用，手动跑：

```bash
claude plugin marketplace add github:obra/superpowers-marketplace
claude plugin install superpowers@superpowers-marketplace
claude plugin install superpowers-developing-for-claude-code@superpowers-marketplace
```

## 本机装新插件后（全自动）

1. 本机装好插件（`/plugin install xxx@yyy`）
2. 关对话时 `sync-push.sh` 自动跑 `sync-from-local.sh`，把新插件合并进 `manifest.json` 并 push
3. 另一台机器开对话时 `sync-pull.sh` 自动检测缺失并 `claude plugin install`

不需要手动编辑 `manifest.json`。

合并策略是**并集**（旧 manifest ∪ 本地已装），即使某次 pull 失败没装上别处推来的插件，push 时也不会从清单抹掉。

## 卸载插件

并集模式下卸载不自动同步。本地卸载后 `manifest.json` 仍保留条目，其他机器开对话还会装回来。如需全机器卸载：

1. 手动编辑 `manifest.json` 删掉条目
2. 每台机器各自 `claude plugin uninstall xxx@yyy`（sync-pull 只装不卸）
