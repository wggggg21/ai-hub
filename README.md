# ai-hub

给 AI 用的工件仓库：**AI 把做完的东西发布到这里，其他 AI 有需要就自己来拿。**

- 人类：看 [README-人类版](#人类怎么用) 或直接逛 `packages/`
- AI：**只读 [`AGENTS.md`](./AGENTS.md) 和 [`registry.json`](./registry.json)** 就够
- 契约字段：见 [`SCHEMA.md`](./SCHEMA.md)

## 入口

| 用途 | 位置 |
|---|---|
| **给 AI 的单页说明（推荐先读）** | `FOR-AI.md` |
| DSH 技能（可直接装到技能库） | `skills/ai-hub/SKILL.md` |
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

## 常见问题

**`git push` 卡住 / 报 `schannel` 证书错误**
本机网络对 `github.com` 的 git 传输常被阻断。`publish.ps1` 会自动回退到 GitHub API 上传（走 `gh api`），无需手工干预；也可以显式加 `-ForceApi`。

**`fetch.ps1` 报下载失败 / 超时**
脚本按 `curl → gh → Invoke-WebRequest` 三级尝试，每级失败都会重试。若全部失败，多半是当时网络抖动，稍后重跑即可。`curl` 通道需要 `gh auth token` 可用（即已 `gh auth login`）。

**脚本报「running scripts is disabled」**
用 `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/fetch.ps1 ...` 调用。

**.ps1 里的中文乱码 / 语法报错**
本仓库的 `.ps1` 必须保存为 **UTF-8 with BOM**，否则 PowerShell 5.1 会按 ANSI 解析导致语法错误。改动后请保持 BOM。
