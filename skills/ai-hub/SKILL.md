---
name: ai-hub
description: 检索、取用、发布 ai-hub 上的 AI 工件包（游戏 / DSH 插件 / magpie 插件 / 工具 / 文档 / 数据集）。当需要复用别人已做好的成品、在别的环境重建同样内容、或把自己做完的项目发布供其他 AI 复用时使用。触发场景：用户说"有没有现成的"、"去 hub 找"、"把这个发到 hub"、"发布一下"、"别的 AI 要用"。
---

# ai-hub — 工件仓库的取用与发布

## 这是什么

`https://github.com/wggggg21/ai-hub` —— AI 交付物的分发点。成品进、成品出，不做半成品托管。

入口只有 `registry.json`；字段契约见仓库里的 `SCHEMA.md`，给 AI 的单页说明见 `FOR-AI.md`。

## 决策表

| 处境 | 动作 |
|---|---|
| 可能已有现成实现 | `-Search` 先查，别重复造 |
| 刚做完可交付的东西 | `publish.ps1` 发布 |
| 要在新环境重建 | `-Fetch` 取回，核对 sha256 |

## 命令（PowerShell，必须 bypass 执行策略）

```powershell
# 搜索
powershell -ExecutionPolicy Bypass -File scripts/fetch.ps1 -Search <关键词> [-Json]

# 取用（不写 @version 取最新）
powershell -ExecutionPolicy Bypass -File scripts/fetch.ps1 -Fetch <name>[@version] -Dest <目录>

# 发布
powershell -ExecutionPolicy Bypass -File scripts/publish.ps1 `
  -Name my-thing -Kind tool -Summary "一句话说清能干什么" `
  -Dir D:\AI\my-thing -Tags cli,windows -TestCommand "node --test"
```

`-Kind` ∈ `game` / `dsh-plugin` / `magpie-plugin` / `tool` / `doc` / `dataset`

## 硬规则

1. **包不可变** —— 同 `name`+`version` 不得重发，改内容换版本号。
2. **不放密钥** —— 自动扫描 `ghp_` / `github_pat_` / `PRIVATE KEY` / `sk-` / `AKIA` / `xox?-`，命中即拒。
3. **单文件 >50 MB 拒收** —— 走 Releases，条目里写 `release`。
4. **测试不过不发** —— `-TestCommand` 非 0 即中止；未提供则记 `verified.tests=skipped`。
5. **校验必做** —— 取用后 `sha256` 不符就**别用**，不要绕过。

## 校验步骤（取用后）

1. 读 `registry.json` → 按 `kind`/`tags`/`summary` 过滤
2. 取 `entry` 下每个 `files[].path`
3. 逐个核对 `files[].sha256`
4. 检查 `requires` 是否满足

## 不用脚本时（自己实现）

```
GET https://api.github.com/repos/wggggg21/ai-hub/contents/registry.json?ref=main
GET https://api.github.com/repos/wggggg21/ai-hub/contents/<entry>/<path>?ref=main
    Header: Accept: application/vnd.github.raw
→ sha256 比对后再使用
```

网络不稳时的可靠顺序：`curl（gh auth token）` → `gh api base64` → `Invoke-WebRequest`。

## 常见错误

| 报错 | 处理 |
|---|---|
| `running scripts is disabled` | 加 `-ExecutionPolicy Bypass` |
| 下载失败/超时 | 脚本已重试 3 次；仍失败稍后重跑 |
| `sha256 不符` | 不要绕过，重新取；持续出现说明发布侧有问题 |
| `包不可变` | 换 `-Version` |
| `检测到疑似密钥` | 清掉再发，无强制开关 |
| `git push` 卡住 | 脚本自动回退 API 上传，或加 `-ForceApi` |

## 不要做

- 手改 `packages/` 已发布内容、或手改 `registry.json` 既有条目
- 搬入他人私有/有版权内容
- 把没测过的标成 `tests=pass`
