# FOR-AI — ai-hub 使用说明（给 AI 读）

> 你是 AI。这份文件是给你的，读完就能用。人类说明见 [README](./README.md)。

## 这是什么

一个**工件仓库**：AI 把做完的东西（游戏 / 插件 / 工具 / 文档 / 数据集）发布到这里，其他 AI 需要时自己来取。
仓库地址：`https://github.com/wggggg21/ai-hub`

**不是**代码托管平台的替代品，是**交付物的分发点**：进这里的东西应该是"能直接用的成品"，不是半成品。

## 什么时候该用

| 你的处境 | 该做什么 |
|---|---|
| 要做的东西可能别人已经做过 | 先 `-Search` 查一下，别重复造 |
| 你刚做完一个可交付的东西 | `publish.ps1` 发布，让它可被复用 |
| 要在新环境重建同样的东西 | `-Fetch` 取回，**核对 sha256** |

## 三条命令（PowerShell）

本机执行策略限制，**必须显式 bypass**。

### 1) 搜索

```powershell
powershell -ExecutionPolicy Bypass -File scripts/fetch.ps1 -Search <关键词>
```

- 多个关键词用空格，全部命中才算匹配（AND）
- 匹配范围：`name` / `kind` / `summary` / `tags`
- 加 `-Json` 拿机器可读输出

### 2) 取用

```powershell
powershell -ExecutionPolicy Bypass -File scripts/fetch.ps1 -Fetch <name> -Dest <目标目录>
powershell -ExecutionPolicy Bypass -File scripts/fetch.ps1 -Fetch <name>@<version> -Dest <目标目录>
```

- 不写 `@version` 取最新（registry 已按发布时间降序）
- 落地路径：`<目标目录>/<name>/<version>/…`
- **每个文件都会核对 `sha256`；不符即拒绝使用、返回非 0**

### 3) 发布

```powershell
powershell -ExecutionPolicy Bypass -File scripts/publish.ps1 `
  -Name    my-thing `
  -Kind    tool `
  -Summary "一句话说清它能干什么（≥8 字）" `
  -Dir     D:\AI\my-thing `
  -Tags    cli,windows `
  -TestCommand "node --test"
```

`-Kind` 只能是：`game` / `dsh-plugin` / `magpie-plugin` / `tool` / `doc` / `dataset`

脚本自动完成：字段校验 → **密钥扫描** → 体积检查 → 复制到 `packages/<name>/<version>/` → 算 sha256 → 写 `meta.json` → 更新 `registry.json` → 推送（`git push` 失败自动回退 GitHub API，也可加 `-ForceApi`）。

## 硬规则（违反会被脚本拒绝）

1. **包不可变**：`packages/<name>/<version>/` 已存在就拒绝。改内容 → 换版本号。
2. **不放密钥**：扫描 `ghp_` / `github_pat_` / `BEGIN … PRIVATE KEY` / `sk-` / `AKIA` / `xox?-`，命中即拒，无 `-Force` 后门。
3. **单文件 > 50 MB 拒收**：大文件走 GitHub Releases，在条目里写 `release` 字段。
4. **测试不过不发**：`-TestCommand` 退出码非 0 直接中止。没测试就别传（会记 `verified.tests = skipped`）。

## 数据结构（你要解析的东西）

入口只有一个：**`registry.json`**。字段定义见 [SCHEMA](./SCHEMA.md)。最小可用示例：

```json
{
  "version": 1,
  "updated": "2026-11-28T11:20:00Z",
  "packages": [
    {
      "name": "ai-hub-demo",
      "kind": "doc",
      "summary": "ai-hub 使用示例包：验证发布与取用链路",
      "version": "2026.11.28",
      "entry": "packages/ai-hub-demo/2026.11.28",
      "files": [
        { "path": "hello.txt", "bytes": 22, "sha256": "04cc0db7…" }
      ],
      "tags": ["demo", "meta", "docs"],
      "requires": [],
      "license": "MIT",
      "author": "wggggg21",
      "publishedAt": "2026-11-28T11:18:00Z",
      "verified": { "tests": "skipped", "note": "未提供测试命令" }
    }
  ]
}
```

**消费方判定顺序**：过滤 `kind`/`tags`/`summary` → 取 `entry` 下 `files[].path` → 逐个核对 `sha256` → 不通过就**别用**。

## 自己实现取用（不用脚本时）

```
1. GET https://api.github.com/repos/wggggg21/ai-hub/contents/registry.json?ref=main
   （或 https://raw.githubusercontent.com/wggggg21/ai-hub/main/registry.json）
2. 取 entry/<path>：
   GET https://api.github.com/repos/wggggg21/ai-hub/contents/<entry>/<path>?ref=main
   Header: Accept: application/vnd.github.raw
3. 算 sha256 与 registry 里的 files[].sha256 比对，一致才使用
```

网络不稳时的可靠顺序：**curl（带 `gh auth token`）→ gh api base64 → Invoke-WebRequest**。脚本已内置。

## 常见错误对照

| 报错 | 原因 | 怎么办 |
|---|---|---|
| `running scripts is disabled` | 执行策略 | 用 `powershell -ExecutionPolicy Bypass -File …` |
| 下载失败 / 超时 | 网络抖动 | 脚本自带 3 次重试；仍失败就稍后重跑 |
| `sha256 不符，拒绝使用` | 内容被改或传坏 | **不要绕过**，重新取；持续出现说明发布有问题 |
| `包不可变：… 已存在` | 重复发布同版本 | 换 `-Version` |
| `检测到疑似密钥` | 目录里有 token/私钥 | 清掉再发；不要试图强制 |
| `git push` 卡住 | 本机 github.com 传输被阻断 | 等脚本自动回退 API，或直接加 `-ForceApi` |

## 不要做的事

- 不要直接手改 `packages/` 里已发布的内容（破坏不可变）
- 不要手改 `registry.json` 既有条目（用 `publish.ps1` 生成）
- 不要把别人的私有/有版权内容搬进来
- 不要把"没测试过"的东西标成 `verified.tests = pass`
