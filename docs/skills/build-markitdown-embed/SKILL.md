---
name: build-markitdown-embed
description: >-
  重建 QuickLook.Plugin.Markitdown 所需的便携 Python embed 运行时目录
  build/bin/markitdown-v0.1.5-python-3.14.4-embed-amd64（下载 Python 3.14.4
  embed-amd64、启用 site/pip、安装 markitdown[all]==0.1.5）。在用户要求生成/
  下载/恢复 markitdown embed、markitdown-v0.1.5、python-3.14.4-embed-amd64、
  build/bin markitdown 二进制，或运行 /build-markitdown-embed 时使用。
---

# build-markitdown-embed

把已从仓库历史移除的便携 MarkItDown 运行时重新生成到本仓库 `build/bin/`。

## 默认产物

| 项 | 值 |
|----|----|
| 输出目录 | `<repo>/build/bin/markitdown-v0.1.5-python-3.14.4-embed-amd64` |
| Python | 3.14.4 Windows embeddable amd64 |
| 包 | `markitdown[all]==0.1.5` |
| 入口 | `Scripts\markitdown.exe`（以及根目录 `python.exe`） |

## 硬性规则

1. 调用后**直接执行**本 skill 的构建脚本，不要只口头描述步骤。
2. 默认输出路径固定为仓库 `build/bin/markitdown-v0.1.5-python-3.14.4-embed-amd64`；用户给出其他路径时再覆盖。
3. **不要**把该目录重新 `git add` / commit，除非用户明确要求；它体积大，应留在本地/打包产物中。
4. 目标目录已存在且用户未要求强制重建时：先说明已存在，再问是否 `-Force` 覆盖。
5. 构建完成后确认 `markitdown` 版本与 `Scripts\markitdown.exe` 存在，并向用户汇报输出路径与验证结果。

## 工作流

在仓库根目录执行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "docs\skills\build-markitdown-embed\scripts\Build-MarkitdownEmbed.ps1"
```

强制覆盖已有目录：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "docs\skills\build-markitdown-embed\scripts\Build-MarkitdownEmbed.ps1" -Force
```

自定义版本/路径（少见）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "docs\skills\build-markitdown-embed\scripts\Build-MarkitdownEmbed.ps1" `
  -PythonVersion 3.14.4 `
  -MarkitdownVersion 0.1.5 `
  -OutputDir "D:\GitHub\QuickLook.Plugin.Markitdown\build\bin\markitdown-v0.1.5-python-3.14.4-embed-amd64" `
  -Force
```

## 脚本内部步骤（勿手搓，除非脚本失败）

1. 下载 `https://www.python.org/ftp/python/<ver>/python-<ver>-embed-amd64.zip`
2. 解压到输出目录
3. 改写 `python314._pth`：加入 `Lib\site-packages` 并启用 `import site`
4. 下载 `https://bootstrap.pypa.io/get-pip.py` 并安装 pip
5. 安装 `markitdown==<ver>`，再单独安装 `[all]` 扩展依赖  
   （注意：官方 `markitdown[all]==0.1.5` 固定 `youtube-transcript-api~=1.0.0`，与 Python 3.14 不兼容；脚本改用 `youtube-transcript-api>=1.2.3`，与历史产物一致）
6. 删除 `__pycache__`（调用仓库已有 `build/remove_pycache.py`，若存在）
7. 冒烟：校验已安装版本与 CLI 文件

## 失败处理

- 下载失败：检查网络/代理后重试同一脚本；不要改用系统已安装的 Python 冒充 embed。
- pip/安装失败：保留半成品目录并报错；需要干净重来时加 `-Force`。
- 校验失败：不要声称成功。

## 脚本

- `scripts/Build-MarkitdownEmbed.ps1` — 下载、解压、启用 site、装 pip、装 markitdown、清理、验证
