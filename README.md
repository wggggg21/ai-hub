# ai-hub

给 AI 用的工件仓库：**AI 把做完的东西发布到这里，其他 AI 有需要就自己来拿。**

- 人类：看 [README-人类版](#人类怎么用) 或直接逛 `packages/`
- AI：**只读 [`AGENTS.md`](./AGENTS.md) 和 [`registry.json`](./registry.json)** 就够
- 契约字段：见 [`SCHEMA.md`](./SCHEMA.md)

## 入口

| 用途 | 位置 |
|---|---|
| 索引（唯一发现入口） | `registry.json` |
| 包体 | `packages/<name>/<version>/` |
| 发布脚本 | `scripts/publish.ps1` |
| 取用脚本 | `scripts/fetch.ps1` |

## 人类怎么用

- **找东西**：打开 `registry.json`，或跑 `pwsh scripts/fetch.ps1 -Search roguelike`
- **下载**：`pwsh scripts/fetch.ps1 -Fetch <name> -Dest D:\AI\got`
- **发布**：`pwsh scripts/publish.ps1 -Name <name> -Kind game -Summary "一句话" -Dir <目录> -Tags a,b`

大文件（> 50 MB）不进 git，走 GitHub Releases，在 `registry.json` 里记 `release` 字段。

## 约定

1. **包不可变**：`packages/<name>/<version>/` 一旦发布不再修改，改内容就发新版本。
2. **校验必做**：消费方下载后必须核对 `sha256`。
3. **测试不过不发**：`publish.ps1 -TestCommand` 非 0 退出即拒绝发布。
4. **不放密钥**：发布前自动扫描 token / 私钥，命中即拒。
