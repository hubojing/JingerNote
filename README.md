# JingerNote

JingerNote是一款跨平台的本地日记软件，提供Markdown格式支持、图片嵌入功能以及多设备同步功能，帮助用户轻松管理个人日记。

## 功能特点

- **Markdown支持**：支持Markdown格式的日记编写和实时预览
- **图片嵌入**：支持从本地选择图片并嵌入到日记中（使用base64编码）
- **导入导出功能**：
  - 导出单篇日记为Markdown文件
  - 导出所有日记为JSON备份文件
  - 导入单篇Markdown日记
  - 导入所有日记的JSON备份文件
- **实时预览**：支持分割视图，实时显示Markdown渲染效果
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

## 安装步骤

### 前提条件

- Flutter SDK 3.0+（[安装指南](https://flutter.dev/docs/get-started/install)）
- Dart SDK 3.0+（通常随Flutter一起安装）
- Chrome浏览器（Web版）
- Python 3（同步服务器）

### 安装

1. **克隆仓库**：
   ```bash
   git clone https://github.com/你的用户名/JingerNote.git
   cd JingerNote
   ```

2. **配置**：
   - 复制 `config.example.json` 为 `config.json`
   - 根据需要修改 `config.json` 中的 `data_directory` 为你想存储数据的路径

3. **安装依赖**：
   ```bash
   flutter pub get
   ```

4. **运行应用**：
   - **Web版本**：
     ```bash
     flutter run -d chrome
     ```
   - **或者运行已构建的Web版**：
     双击 `启动服务器.bat` 后访问显示的地址

## 数据存储

### 配置文件

项目使用 `config.json` 配置文件管理数据存储路径。

- **配置文件位置**：项目根目录下的 `config.json`
- **范例文件**：`config.example.json`（提交到 GitHub）
- **个人配置**：`config.json`（不会提交到 GitHub）

### 数据目录

所有个人数据默认存储在 `K:\JingerNote数据`，可通过 `config.json` 修改。

存储的文件包括：
- `diaries.json`：日记数据文件
- `sync_data.json`：手机到电脑的同步临时文件
- `web_sync_data.json`：电脑到手机的同步临时文件

### 安全说明

⚠️ 重要：个人数据不会提交到 GitHub！
- `config.json` 和所有数据文件已在 `.gitignore` 中
- 只提交 `config.example.json` 作为配置范例
- 请确保不要手动修改 `.gitignore` 移除这些规则

## 使用方法

### 基本使用

1. **创建日记**：点击右下角的"+"按钮创建新日记
2. **编辑日记**：点击列表中的日记项进行编辑
3. **Markdown预览**：
   - 点击顶部的分割视图图标切换到分割视图模式，实现实时预览
   - 点击顶部的眼睛图标切换到纯预览模式
   - 点击顶部的编辑图标切换到纯编辑模式
4. **添加图片**：点击"添加图片"按钮选择图片
5. **导出单篇日记**：点击日记项右侧的下载图标导出为Markdown文件
6. **导入导出功能**（点击右上角更多图标）：
   - **导出所有日记**：将所有日记导出为JSON备份文件
   - **导入单个日记**：导入单篇Markdown日记
   - **导入所有日记**：从JSON备份文件导入所有日记

### 多设备同步

#### 电脑端设置

1. 双击 `启动服务器.bat` 启动同步服务器
2. 在浏览器中访问显示的地址（如 `http://localhost:8080`）
3. 打开应用后，点击右上角的同步图标（或菜单中的"数据同步"）
4. 点击"打开二维码页面"，或直接访问 `http://localhost:8080/sync`
5. 点击"保存数据到服务器"，将电脑端日记发布供手机同步

#### 手机端同步

1. 打开手机应用，进入"数据同步"页面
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
│   │   ├── home_page.dart   # 主页
│   │   ├── edit_page.dart   # 编辑页面
│   │   ├── sync_page.dart   # 手机同步页面
│   │   └── web_sync_page.dart # Web端同步页面
│   └── services/            # 服务层
│       ├── diary_service.dart # 日记服务
│       ├── config_service.dart # 配置服务
│       └── sync_server.dart # 同步服务器
├── config.example.json      # 配置文件范例
├── config.json              # 个人配置文件（不提交）
├── server.py                # Python同步服务器
├── pubspec.yaml             # 依赖配置
└── README.md                # 项目说明
```

## 许可证

GPL-V3
