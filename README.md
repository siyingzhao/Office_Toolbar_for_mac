# Office Toolbar for Mac

Windows 版 Office 在选中文字后会在鼠标旁边弹出一个迷你工具栏（浮动工具栏），Mac 版一直没有。Office Toolbar 为 Mac 上的 **Word、PowerPoint、Excel** 补上这个功能。

<p align="center">
  <img src="docs/images/toolbar-word.png" width="393" alt="Word 中的浮动工具栏">
</p>

选中文字后工具栏出现在鼠标旁边，点按钮时 Office 窗口不会失去焦点。工具栏是一个独立的菜单栏小程序，不改动 Office 本身，也不需要安装 Office 加载项。

## 功能

| 应用 | 第一行 | 第二行 |
|---|---|---|
| **Word** | 字体、字号、增大/减小字号、格式刷、样式 | 加粗、倾斜、下划线、突出显示、字体颜色、项目符号、编号、新建批注、清除格式 |
| **PowerPoint** | 字体、字号、增大/减小字号、左/中/右对齐 | 加粗、倾斜、下划线、字体颜色、项目符号、编号 |
| **Excel** | 字体、字号、增大/减小字号、左/中/右对齐、合并后居中 | 加粗、倾斜、下划线、填充颜色、字体颜色、清除格式 |

<p align="center">
  <img src="docs/images/toolbar-powerpoint.png" width="354" alt="PowerPoint 中的浮动工具栏">
  <img src="docs/images/toolbar-excel.png" width="389" alt="Excel 中的浮动工具栏">
</p>

- **完整的字体列表**：列出系统字体和 Office 自带字体（宋体、仿宋、微软雅黑、等线、Calibri 等），中文字体显示中文名，并用该字体本身预览。最上面是主题字体和最近用过的字体。
- **和 Office 一样的颜色盘**：当前文档的 10 个主题色，每个带 5 档深浅，下面是标准色和最近使用的颜色，也可以打开系统取色器选任意颜色。
- **中文字号**：初号到八号，和磅值字号并列。

<p align="center">
  <img src="docs/images/font-list.png" width="304" alt="字体列表">
  <img src="docs/images/color-grid.png" width="254" alt="颜色盘">
</p>

### 什么时候出现、什么时候消失

- **出现**：在文档里拖选文字，或双击、三击选中文字，松开鼠标后出现。拖滚动条、拖窗口标题栏、点功能区按钮不会触发。
- **淡出**：还没碰过工具栏时，鼠标离它越远越透明，走远后消失，和 Windows 版一样。
- **固定**：点过工具栏上任何按钮或打开过下拉框后，它就固定住，不再随鼠标距离淡出。
- **消失**：在别处点鼠标、打字、滚动页面、按 Esc。
- **不消失**：按 ⌘B、⌘I 这类快捷键时工具栏留着，按钮状态会跟着更新。
- **切换应用**：切走时收起；切回来时如果选中的内容没变，在原位置重新出现。

### 自动启动和退出

打开任意一个 Word、PowerPoint 或 Excel 文档时，工具栏自动启动；所有文档都关闭后，工具栏完全退出，不留在后台。Office 只是在运行、没有打开文档时，工具栏不会启动。Office 本身不受影响。

负责这件事的是一个登录时启动的小监听程序。它不定时检查，只在 Office 打开或关闭窗口时被系统唤醒。

### 资源占用

在一台 Apple Silicon Mac 上实测（打开一个 Word 文档）：

| 进程 | 内存 | 空闲时 CPU |
|---|---|---|
| 后台监听程序 | 约 3.6 MB | 0 |
| 工具栏 | 约 13 MB | 0 |

工具栏不使用 AppleScript，而是在后台线程直接给 Office 发送 Apple Event，单次读写在 1 毫秒左右，不会卡住界面。

## 系统要求

- macOS 14 或更高版本（Apple Silicon 和 Intel 都可以）
- Microsoft Word / PowerPoint / Excel for Mac（在 16.90 版本上开发和测试）
- Xcode 或 Xcode 命令行工具（用于编译）

## 安装

目前需要从源码编译，大约一分钟。

```bash
# 没装过命令行工具的话先装一下
xcode-select --install

git clone https://github.com/siyingzhao/Office_Toolbar_for_mac.git
cd Office_Toolbar_for_mac
./build.sh
```

编译完成后，应用安装在 `~/Applications/Office Toolbar.app`。**第一次请手动打开一次**，它会：

1. 在菜单栏显示图标（不出现在程序坞）；
2. 设置为打开 Office 文档时自动启动；
3. 请求辅助功能权限（见下面）。

### 权限

| 权限 | 什么时候请求 | 用途 |
|---|---|---|
| **自动化**（控制 Word / PowerPoint / Excel） | 第一次对某个应用使用工具栏时，系统弹窗询问 | 读取选中内容的格式、执行格式命令。**必需** |
| **辅助功能** | 第一次启动时 | 识别拖动是从滚动条或标题栏开始的；Word 新建批注时把光标直接放进批注框；即时感知 Office 窗口的打开和关闭。**建议开启**，不开也能用 |

在“系统设置 → 隐私与安全性 → 辅助功能”里打开 **Office Toolbar** 即可。

> 应用使用本地 ad-hoc 签名，没有经过 Apple 公证。每次重新编译后，系统可能会把之前的辅助功能授权作废，需要在设置里关掉再打开一次。

## 使用

点菜单栏图标可以：

- 暂时停用浮动工具栏；
- 切换外观：浅色（默认）、深色、跟随系统；
- 开关“打开 Office 文档时自动启动”；
- 查看辅助功能权限状态；
- 退出。在有文档打开时手动退出，本次就不会再自动启动，直到所有文档关闭。

**格式刷**（Word）：选中有格式的文字，点刷子，再拖选目标文字，格式就会应用过去。按 Esc 取消。

## 已知限制

- **Excel 字号只能是整数**：Excel 的脚本接口不接受 10.5 这样的字号，所以 Excel 的字号列表里没有五号、小五这类半磅字号。
- **Excel 合并有内容的单元格**：Excel 会先弹出“只保留左上角的值”确认框，点了之后才生效。
- **PowerPoint**：脚本接口不支持高亮、样式、格式刷和批注，所以这些按钮没有放进 PowerPoint 的工具栏。
- **不支持**：Office 的网页版，以及从 Mac App Store 安装的 Office（沙盒版本，未测试）。

## 卸载

```bash
./uninstall.sh
```

脚本会删除应用、后台监听、缓存和设置，不会动 Office 和你的文档。系统里的权限记录可以在“系统设置 → 隐私与安全性”里手动删除。

## 工作原理

```
Sources/
├── main.swift               入口：工具栏 / 后台监听（--agent）/ 字体缓存子进程（--build-font-cache）
├── ToolbarController.swift  出现和消失的判断
├── ToolbarView.swift        三个应用各自的按钮布局、下拉面板
├── OfficeLink.swift         后台串行队列，所有 Apple Event 都在这里发出
├── AppleEvents.swift        对象说明符和 Apple Event 的轻量封装
├── WordAdapter.swift        各应用的格式命令（四字符码取自应用的 .sdef 脚本字典）
├── PowerPointAdapter.swift
├── ExcelAdapter.swift
├── OfficeWatcher.swift      统计三个应用的文档数
├── HitTester.swift          判断拖动是从文档内容区还是滚动条、标题栏开始的
├── FontCatalog.swift        字体目录和预渲染的字体预览
└── ...
```

- **不用 AppleScript**：每个格式命令都直接构造 Apple Event 发给 Office，在后台串行队列上执行。和 NSAppleScript 相比快 10 倍以上，也不用加载 Office 将近 1 MB 的脚本字典。
- **字体预览不加载字体**：把 400 多个字体都打开一遍要占 20 到 30 MB 内存，而且释放不掉。所以字体目录和预览图在一个临时子进程里生成，存到 `~/Library/Caches/io.github.siyingzhao.officetoolbar/`，子进程随后退出。工具栏只读取这些小图。安装新字体或升级 Office 后缓存会自动重建。
- **同一个可执行文件，三种模式**：后台监听模式不初始化界面框架，所以只占 3 MB 左右。

## 参与贡献

欢迎提 Issue 和 Pull Request。如果遇到工具栏没出现、某个按钮没反应，或者消失得不对，请在 Issue 里写明：

- macOS 版本和 Office 版本；
- 在哪个应用里、做了什么操作；
- 菜单栏图标里显示的辅助功能权限状态。

改完代码后运行 `./build.sh` 即可重新编译安装。

## 许可证

[MIT](LICENSE)

本项目与 Microsoft 没有关联。Microsoft、Word、PowerPoint、Excel 是 Microsoft Corporation 的商标。
