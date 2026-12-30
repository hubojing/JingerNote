# JingerNote

JingerNote是一款跨平台的本地日记软件，提供Markdown格式支持、图片嵌入功能以及多设备同步功能，帮助用户轻松管理个人日记。

## 界面预览

以下预览与当前 Flutter 实现一致，均为**可点击交互**的 HTML 页面，用浏览器直接打开即可体验：

| 界面 | 预览文件 | 可体验内容 |
| --- | --- | --- |
| 主界面 | [日记 / 分类 / 我的](material_you_nav_preview.html) | 纯白通栏列表、文字分类 Tab、列表/日历切换、分类查看与批量移动、我的页同步入口 |
| 写日记 | [Markdown 编辑器](material_you_feishu_editor_preview.html) | 无框纸张、自动保存、`/` 与 `＋` 快捷插入、选中格式条、Ctrl/Cmd+V 图片粘贴 |

> 设计基调：Material You（`ColorScheme.fromSeed(#4F46E5)`），纯白通栏列表 + 1px 分隔线，层次由线、字阶与按压态建立，不使用圆角卡片色块。

## 功能特点

- **Markdown支持**：支持Markdown格式的日记编写和实时预览，输入 `/` 或 `＋` 快速插入常用块
- **自动保存**：编辑停止约 700ms 后自动落盘，无需手动点击保存；空标题显示为「无标题日记」
- **图片嵌入**：支持从本地选择或直接 Ctrl/Cmd+V 粘贴图片，保存到当前日记的 `images/` 目录并以 Markdown 引用
- **导入导出功能**：
  - 导出单篇日记为Markdown文件
  - 导出所有日记为JSON备份文件
  - 导入单篇Markdown日记
  - 导入所有日记的JSON备份文件
- **Markdown预览**：编辑页右上角一键切换到预览模式，实时查看渲染效果
- **本地存储**：使用内存存储（Web平台）和本地文件系统（桌面/移动）
- **多设备同步**：支持手机和电脑通过局域网同步数据
- **二维码连接**：手机扫描电脑二维码，轻松建立连接

## 技术栈

- **框架**：Flutter
- **语言**：Dart
- **UI**：Material Design
- **Markdown渲染**：flutter_markdown
- **图片选择**：image_picker
- **二维码**：mobile_scanner, qr_flutter

## 快速开始

按需选一种方式即可，不需要一次装齐所有环境。

### 手机端：直接装 APK（推荐）

下载现成的 `JingerNote.apk`（仓库 Releases，或本地构建产物 `output/apk/JingerNote.apk`），传到手机后打开安装即可。首次安装需允许「安装未知来源应用」；**覆盖安装不会清除已有日记**。

### 开发者：从源码运行

需要 Flutter 3.19.6+（[安装指南](https://flutter.dev/docs/get-started/install)）：

```bash
git clone https://github.com/hubojing/JingerNote.git
cd JingerNote
flutter pub get
flutter run
```

桌面端数据目录默认为 `K:\JingerNote数据`；如需更改，复制 `config.example.json` 为 `config.json` 并修改 `data_directory`（详见[数据存储](#数据存储)）。

需要重新打包 APK 时：

```bash
flutter build apk --release
```

## 数据存储

### 配置文件

项目使用 `config.json` 配置文件管理数据存储路径。

- **配置文件位置**：项目根目录下的 `config.json`
- **范例文件**：`config.example.json`（提交到 GitHub）
- **个人配置**：`config.json`（不会提交到 GitHub）

### 数据目录

所有个人数据默认存储在 `K:\JingerNote数据`，可通过 `config.json` 修改。

存储的文件包括：
- `diaries.json`：日记元数据索引（不含正文）
- `diaries/<uuid>/content.md`：每篇日记的 Markdown 正文，图片在同目录 `images/` 下
- `sync_data.json`：手机到电脑的同步临时文件
- `web_sync_data.json`：电脑到手机的同步临时文件

### 安全说明

⚠️ 重要：个人数据不会提交到 GitHub！
- `config.json` 和所有数据文件已在 `.gitignore` 中
- 只提交 `config.example.json` 作为配置范例
- 请确保不要手动修改 `.gitignore` 移除这些规则

## 使用方法

### 基本使用

1. **创建日记**：点击右下角的铅笔按钮创建新日记
2. **浏览与整理**：底部「日记 / 分类 / 我的」三栏；首页顶栏可就地搜索、切换列表与日历，分类 Tab 筛选；「分类」页可点开日记，也可勾选批量移动到其它文件夹
3. **编辑日记**：点击列表中的日记项进入无框 Markdown 编辑页，停止输入后自动保存；输入 `/` 或点击底部 `＋` 快速插入标题、列表、待办、引用、图片、表格，选中文字可弹出格式条
4. **Markdown预览**：点击编辑页右上角的眼睛图标切换到预览模式，再点铅笔图标返回编辑
5. **添加图片**：点击底部工具条的图片图标选择图片，或在编辑区直接 `Ctrl/Cmd + V` 粘贴剪贴板图片
6. **单篇操作**（点击日记行右侧的「···」）：移动到文件夹 / 导出为 Markdown / 删除
7. **导入导出功能**（我的页）：导出所有日记为 JSON 备份、导入单篇 Markdown 日记、从 JSON 备份导入所有日记

### 多设备同步

#### 电脑端设置

> 需要 Python 3（[下载地址](https://www.python.org/downloads/)）。

1. 双击 `启动服务器.bat` 启动同步服务器
2. 在浏览器中访问显示的地址（如 `http://localhost:8080`）
3. 打开应用后，进入「我的」页，点击顶部的「同步中心」
4. 点击"打开二维码页面"，或直接访问 `http://localhost:8080/sync`
5. 点击"保存数据到服务器"，将电脑端日记发布供手机同步

#### 手机端同步

1. 打开手机应用，进入「我的」→「同步中心」
2. 点击"扫描二维码"，扫描电脑上显示的二维码
3. 选择同步方向：
   - **手机→电脑**：点击"发送数据到电脑"，然后在电脑端点击"从手机导入数据"
   - **电脑→手机**：先在电脑端保存数据，然后在手机端点击"从电脑获取数据"

## 项目结构

```
JingerNote/
├── lib/
│   ├── main.dart            # 应用入口
│   ├── models/              # 数据模型
│   │   └── diary.dart       # 日记模型
│   ├── pages/               # 页面
│   │   ├── main_shell.dart  # 主框架（日记 / 分类 / 我的）
│   │   ├── home_page.dart   # 首页（通栏列表 / 日历 / 分类筛选）
│   │   ├── categories_page.dart # 分类管理与整理
│   │   ├── edit_page.dart   # Markdown 编辑器
│   │   ├── settings_page.dart # 我的
│   │   ├── sync_center_page.dart # 同步中心
│   │   ├── sync_page.dart   # 手机同步页面
│   │   └── web_sync_page.dart # Web端同步页面
│   ├── theme/               # Material You 主题
│   └── services/            # 服务层
│       ├── diary_service.dart # 日记服务
│       ├── config_service.dart # 配置服务
│       └── sync_server.dart # 同步服务器
├── material_you_nav_preview.html          # 主界面交互预览（权威版）
├── material_you_feishu_editor_preview.html # 编辑器交互预览（权威版）
├── config.example.json      # 配置文件范例
├── config.json              # 个人配置文件（不提交）
├── server.py                # Python同步服务器
├── pubspec.yaml             # 依赖配置
└── README.md                # 项目说明
```

## 许可证

GPL-V3
