---
name: build-markitdown-embed
description: >-
  重建 QuickLook.Plugin.Markitdown 所需的便携 Python embed 运行时目录
  build/bin（下载 Python 3.14.4 embed-amd64、启用 site/pip、安装
  markitdown[all]==0.1.10，并按需从 pandoc-*.zip 仅解压 pandoc.exe 到
  build/bin/Scripts）。在用户要求生成/下载/恢复 markitdown embed、
  markitdown-v0.1.10、python-3.14.4-embed-amd64、build/bin markitdown
  二进制，或运行 /build-markitdown-embed 时使用。
---

# build-markitdown-embed

把已从仓库历史移除的便携 MarkItDown 运行时重新生成到本仓库 `build/bin/`（直接平铺，不再套版本子目录）。

## 默认产物

| 项 | 值 |
|----|----|
| 输出目录 | `<repo>/build/bin` |
| Python | 3.14.4 Windows embeddable amd64 |
| 包 | `markitdown[all]==0.1.10` |
| 入口 | `Scripts\markitdown.exe`、`Scripts\pandoc.exe`（若存在 `pandoc-*.zip`）及根目录 `python.exe` |

## 硬性规则

1. 调用后**直接执行**本 skill 的构建脚本，不要只口头描述步骤。
2. 默认输出路径固定为仓库 `build/bin`；用户给出其他路径时再覆盖。
3. **不要**把该目录重新 `git add` / commit，除非用户明确要求；它体积大，应留在本地/打包产物中。
4. 目标目录已存在运行时文件且用户未要求强制重建时：先说明已存在，再问是否 `-Force` 覆盖（`-Force` 会保留 `pandoc-*.zip`）。
5. 构建完成后确认 `markitdown` 版本与 `Scripts\markitdown.exe`（及 `Scripts\pandoc.exe` 若有）存在，并向用户汇报输出路径与验证结果。

## 工作流

在仓库根目录执行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "docs\skills\build-markitdown-embed\scripts\Build-MarkitdownEmbed.ps1"
```

强制覆盖已有目录（保留 `pandoc-*.zip`）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "docs\skills\build-markitdown-embed\scripts\Build-MarkitdownEmbed.ps1" -Force
```

自定义版本/路径（少见）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "docs\skills\build-markitdown-embed\scripts\Build-MarkitdownEmbed.ps1" `
  -PythonVersion 3.14.4 `
  -MarkitdownVersion 0.1.10 `
  -OutputDir "D:\GitHub\QuickLook.Plugin.Markitdown\build\bin" `
  -Force
```

## 脚本内部步骤（勿手搓，除非脚本失败）

1. 下载 `https://www.python.org/ftp/python/<ver>/python-<ver>-embed-amd64.zip`
2. 解压到输出目录（`build/bin`）
3. 改写 `python314._pth`：加入 `Lib\site-packages` 并启用 `import site`
4. 下载 `https://bootstrap.pypa.io/get-pip.py` 并安装 pip
5. 安装 `markitdown[all]==<ver>`
6. 将 `Scripts\*.exe` 的 shebang 改为相对路径 `#!<launcher_dir>\..\python.exe`（保证目录迁移后仍可运行）
7. 若输出目录中存在 `pandoc-*.zip`（或指定 `-PandocZip`），仅提取其中的 `pandoc.exe` 到 `Scripts\pandoc.exe`
8. 删除 `__pycache__`（调用仓库已有 `build/remove_pycache.py`，若存在）
9. 冒烟：校验已安装版本与 CLI 文件

## 失败处理

- 下载失败：检查网络/代理后重试同一脚本；不要改用系统已安装的 Python 冒充 embed。
- pip/安装失败：保留半成品目录并报错；需要干净重来时加 `-Force`。
- 校验失败：不要声称成功。

## 脚本

- `scripts/Build-MarkitdownEmbed.ps1` — 下载、解压、启用 site、装 pip、装 markitdown、清理、验证
