# 拾贴（PasteShelf）

极简、零广告、纯原生 Swift / AppKit 编写的 macOS 底部横排剪贴板管理工具，支持 **macOS 13.0+**（Apple Silicon M 系列 & Intel 双架构通用）。

## 立即下载

👉 **[点击前往 Releases 下载最新 macOS 安装包（.dmg，仅 2.1 MB）](https://github.com/codemaster17611/20PasteShelf/releases/latest)**

> 下载后打开 `.dmg`，将 **拾贴.app** 拖入 `Applications（应用程序）` 文件夹即可使用。首次打开如提示“无法验证开发者”，请看下方「首次打开说明」。

## 核心特点

- **底部横排极速唤出**：按下 `⌘⇧V` 瞬间滑出，支持浅色 / 深色模式自适应。
- **多类型记录与筛选**：自动记录文本、截图/图片、链接、代码片段与路径，支持 `全部 / 已钉 / 文本 / 图片 / 链接` 分类筛选与实时搜索。
- **单击直接粘贴到光标**：授权 macOS 辅助功能后，单击卡片或按 `↵` / `⌘1~9` 直接贴入当前输入框。
- **空格快速预览**：搜索框为空时按 `空格` 弹出大图或完整可滚动全文，支持 `←` / `→` 切换。
- **「已钉」收藏分组**：悬停点击图钉或按 `⌘P` 钉住常用内容，历史满额淘汰与清空时自动保护。
- **纯本地隐私安全**：不联网、不上传云端，历史数据保存在 `~/Library/Application Support/PasteShelf/`（权限 `600`），自动忽略密码管理器敏感内容及常见 `sk-` API Key / 私钥。

## 快捷键一览

| 快捷键 | 功能 |
| :--- | :--- |
| `⌘⇧V` | 呼出 / 收起拾贴面板 |
| `空格` | 大图 / 全文快速预览 |
| `⌘P` | 钉住 / 取消钉住当前卡片 |
| `单击` / `↵` | 直接粘贴到当前光标 |
| `⌘1` ~ `⌘9` | 极速粘贴前 9 条记录 |
| `←` / `→` | 切换选中卡片 |
| `⌘C` | 仅复制到剪贴板（不自动粘贴） |
| `⌘⌫` | 删除选中记录 |
| `Esc` | 关闭预览或收起面板 |

## 首次打开说明（免费未公证版）

将 `拾贴.app` 拖入「应用程序（Applications）」后，如果首次打开提示“无法验证开发者”或“已损坏”，在终端执行一次：

```bash
xattr -cr /Applications/拾贴.app
```

随后在「系统设置 → 隐私与安全性 → 辅助功能」中勾选「拾贴」，即可开启单击直接粘贴到光标。

## 从源码编译

需要 Xcode 或 Command Line Tools，无任何第三方依赖：

```bash
# 本地开发构建（双架构 Universal）
bash build.sh

# 构建公开分发版 Universal .dmg（输出到 release/）
bash build.sh --release

# 运行历史存储单元测试
swiftc Sources/History.swift Tests/main.swift -o /tmp/pasteshelf-history-tests && /tmp/pasteshelf-history-tests
```
