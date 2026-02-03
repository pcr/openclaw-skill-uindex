---
name: uindex
version: 1.2.0
description: UIndex 磁力链接搜索引擎。无需验证码，直接搜索影视资源，支持电影/电视剧分类过滤。
metadata: {"openclaw":{"emoji":"🔍","os":["darwin"],"requires":{"env":["TMDB_API_KEY"]},"primaryEnv":"TMDB_API_KEY"}}
---

# UIndex 磁力搜索

UIndex.org 磁力资源搜索工具，无需 Cloudflare 验证。

## 核心特性

- ⚡ **无需验证** - 直接访问，无验证码/登录要求
- 🎯 **分类过滤** - 支持电影/电视剧筛选
- 🔗 **磁力提取** - 自动解析搜索结果
- 🧠 **智能搜索** - 先查 TMDB 判断季是否完结
- 📥 **qBittorrent 集成** - 一键添加下载

## 使用场景

当用户说"搜索电影"、"找资源"、"下载XXX"时使用。

## 搜索参数

| 参数 | 值 | 说明 |
|------|-----|------|
| `c` | 0 | 不过滤（全部） |
| `c` | 1 | 电影 |
| `c` | 2 | 电视剧 |

## 命令

| 命令 | 说明 |
|------|------|
| `./scripts/uindex-search.sh <关键词> [分类]` | 基础搜索 |
| `./scripts/uindex-smart-search.sh <中文片名> [季数]` | 智能搜索（查 TMDB） |

## 基础搜索

```bash
# 搜索特定集数
./scripts/uindex-search.sh "Fallout S02E07" 2

# 搜索全部季（默认策略）
./scripts/uindex-search.sh "Fallout" 2

# 只搜索电影
./scripts/uindex-search.sh "Dune" 1

# 搜索全部类型
./scripts/uindex-search.sh "Fallout" 0
```

## 智能搜索（推荐用于剧集）

先查 TMDB 判断季是否完结，再决定搜索策略：

```bash
# 默认搜索第1季
./scripts/uindex-smart-search.sh "辐射"

# 搜索第2季
./scripts/uindex-smart-search.sh "辐射" 2

# 搜索第1季
./scripts/uindex-smart-search.sh "美国末日" 1
```

**智能搜索逻辑：**
- ✅ **季已完结** → 搜索完整季资源（关键词如 "Fallout"）
- ⏳ **季未完结** → 按集数顺序逐集搜索（S02E01 → S02E02 → S02E03...）

### 配置 TMDB API Key（可选）

TMDB 用于查询剧集是否完结，以决定搜索策略。

**方式一：在 WebUI 中配置（推荐）**
1. 打开 OpenClaw 控制 UI: http://localhost:18789/
2. 进入 **Agent → Skills** 页面
3. 找到 **uIndex** skill
4. 在 API Key 输入框中填写你的 TMDB API Key
5. 点击保存

**方式二：命令行配置**
```bash
openclaw config set skills.entries.uindex.apiKey "你的API密钥"
openclaw gateway restart
```

**方式三：编辑配置文件**
```bash
nano ~/.openclaw/openclaw.json

# 添加配置：
{
  "skills": {
    "entries": {
      "uindex": {
        "apiKey": "你的API密钥"
      }
    }
  }
}
```

**申请 API Key:** https://www.themoviedb.org/settings/api

**注意：** 即使不配置 TMDB API Key，智能搜索仍可正常工作，但会默认按"季已完结"处理。

## 输出格式

```
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
📁 Fallout 2024 S02E07 1080p WEB h264-ETHEL
📊 大小: 3.35 GB | 🟢 14,167 | 🔴 6,182
🔗 magnet:?xt=urn:btih:...
```

## 配合 qBittorrent 使用

```bash
# 搜索并保存结果
./scripts/uindex-search.sh "Fallout" 2 > /tmp/fallout.txt

# 复制磁力链接添加到下载
cd ../qbittorrent
./scripts/qbit-api.sh add "magnet:?xt=..." --category "TV"
```

## 搜索 URL 格式

```
https://uindex.org/search.php?search=关键词&c=分类
```

## 分类代码

| 代码 | 分类 |
|------|------|
| 0 | 全部 |
| 1 | 电影 |
| 2 | 电视剧 |
| 3 | 游戏 |
| 4 | 音乐 |
| 5 | 软件 |
| 6 | 成人 |
| 7 | 动漫 |
| 8 | 其他 |

## 与 SkrBT 对比

| 特性 | UIndex | SkrBT |
|------|--------|-------|
| 验证码 | ❌ 无需 | ⚠️ 需要 Cloudflare |
| 访问速度 | ⚡ 快 | ⚠️ 较慢 |
| 剧集策略 | 🧠 智能（需 TMDB） | 需手动 |
| 质量筛选 | 需手动 | ✅ 自动识别 |

## 建议

- **快速搜索** → UIndex（速度优先）
- **质量优先** → SkrBT（自动筛选 4K/H265）
- **剧集搜索** → UIndex 智能搜索（自动判断完结状态）
