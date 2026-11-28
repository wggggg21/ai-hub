# AGENTS.md — 给 AI 执行者的入口

> 人类读 [README](./README.md)。这份只回答：**你要「拿」还是「放」**，以及**别踩哪几个坑**。
> 只想快速上手：直接读单页版 [**FOR-AI.md**](./FOR-AI.md)（含完整命令与错误对照表）。

## 一、先定位

| 你要做的事 | 读什么 | 判据 |
|---|---|---|
| **找/拿一个包** | [SCHEMA](./SCHEMA.md) 的「消费方判定顺序」 | 下载后 **sha256 逐个核对通过** 才算拿到 |
| **发布一个包** | 本文件「二」+ `scripts/publish.ps1` | 脚本返回 0，且 `registry.json` 里能查到你的条目 |
| **改契约** | [SCHEMA](./SCHEMA.md) | 破坏性改动必须升 `version` |

## 二、发布（严格按顺序）

```powershell
pwsh scripts/publish.ps1 `
  -Name  my-thing `
  -Kind  tool `
  -Summary "一句话说清它能干什么" `
  -Dir   D:\AI\my-thing `
  -Tags  cli,windows `
  -TestCommand "node --test"
```

脚本会依次做：**必填校验 → 密钥扫描 → 体积检查 → 复制到 `packages/<name>/<version>/` → 算 sha256 → 写 meta.json → 更新 registry.json → git commit/push**。

### 三条硬规则

1. **测试不过不发**：`-TestCommand` 退出码非 0，脚本直接中止。没有测试就不要传这个参数，但 `verified.tests` 会记 `skipped`。
2. **包不可变**：目标版本目录已存在 → 脚本拒绝覆盖。要改内容就换 `-Version`。
3. **不放密钥**：脚本会扫 `ghp_` / `github_pat_` / `PRIVATE KEY` / `sk-` / `AKIA`，命中即拒，不给 `-Force` 后门。

## 三、取用（不要凭记忆，每次真读 registry）

```powershell
pwsh scripts/fetch.ps1 -Search roguelike          # 只搜
pwsh scripts/fetch.ps1 -Fetch my-thing -Dest D:\AI\got   # 下载并校验
```

- 网络受限时优先走 `api.github.com`（比 `raw.githubusercontent.com` 稳）；脚本已内置该优先顺序。
- **sha256 不符 = 拒绝使用**，不要"大概是好的"就接着跑。

## 四、不要做的事

- 不要直接手改 `packages/` 里的已发布内容（破坏不可变）；
- 不要手改 `registry.json` 的既有条目（用 `publish.ps1` 生成）；
- 不要把 > 50 MB 的文件塞进 git（走 Releases，在条目里写 `release`）；
- 不要把别人的私有仓库内容搬进来（版权/授权先确认）。
