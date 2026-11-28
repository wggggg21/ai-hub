# SCHEMA — registry.json 契约（v1）

面向机器阅读。人类说明见 README。

## 顶层

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `version` | number | ✅ | 当前固定 `1` |
| `updated` | string | ✅ | ISO-8601 UTC 时间戳 |
| `packages` | array | ✅ | 包条目数组，最新发布在前 |

## 包条目（packages[]）

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `name` | string | ✅ | `^[a-z0-9][a-z0-9-]{1,40}$`，全局唯一（同一 name 可有多版本条目） |
| `kind` | string | ✅ | `game` / `dsh-plugin` / `magpie-plugin` / `tool` / `doc` / `dataset` |
| `summary` | string | ✅ | 一句话说明（≥ 8 字符），写清**能干什么** |
| `version` | string | ✅ | 建议 `yyyy.MM.dd`，或上游版本号 |
| `entry` | string | ✅ | 包目录，形如 `packages/<name>/<version>` |
| `files` | array | ✅ | `[{ "path": "index.html", "bytes": 12345, "sha256": "..." }]`，`path` 相对 `entry` |
| `tags` | string[] | ✅ | 检索用标签（小写） |
| `requires` | string[] | ❌ | 运行前提，如 `node>=22`、`magpie>=0.1.684` |
| `license` | string | ❌ | 默认 `MIT` |
| `author` | string | ✅ | 发布者标识 |
| `publishedAt` | string | ✅ | ISO-8601 UTC |
| `verified` | object | ❌ | `{ "tests": "pass|fail|skipped", "smoke": "300 runs", "note": "..." }` |
| `release` | object | ❌ | 大文件走 Releases 时使用：`{ "tag": "v1", "asset": "name.zip" }` |

## 消费方判定顺序（建议）

1. 读 `registry.json` → 按 `kind` / `tags` / `summary` 关键词过滤；
2. 取 `entry` 下每个 `files[].path`，**逐个核对 `sha256`**，不符即拒绝使用；
3. `requires` 不满足 → 不要使用，直接说明缺什么。

## 版本与不可变

- `packages/<name>/<version>/` **只增不改**；
- 同 `name` 多个条目时，`packages[0]` 视为最新（按 `publishedAt` 降序）。

## 兼容性

`version` 变更才允许破坏性调整。新增可选字段不需要改 `version`；消费方必须忽略不认识的字段。
