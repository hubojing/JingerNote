# JingerNote

JingerNote是一款跨平台的本地日记软件，支持Windows、Android、iOS、iPad和Web平台。它提供了Markdown格式支持、图片嵌入功能以及导入导出功能，帮助用户轻松管理个人日记。

## 功能特点

- **跨平台支持**：支持Windows、Android、iOS、iPad和Web平台
- **Markdown支持**：支持Markdown格式的日记编写和实时预览
- **图片嵌入**：支持从相册选择图片并嵌入到日记中
- **导入导出**：每篇日记导出为一个独立文件夹，包含文本和图片
- **实时预览**：支持分割视图，实时显示Markdown渲染效果
- **本地存储**：使用SQLite（移动和桌面平台）或内存存储（Web平台）

## 技术栈

- **框架**：Flutter
- **语言**：Dart
- **存储**：SQLite（移动和桌面平台）
- **UI**：Material Design
- **Markdown渲染**：flutter_markdown
- **文件操作**：file_picker
- **图片选择**：image_picker

## 安装步骤

### 前提条件

- Flutter SDK 3.0+（[安装指南](https://flutter.dev/docs/get-started/install)）
- Dart SDK 3.0+（通常随Flutter一起安装）
- 各平台开发环境：
  - Windows：Visual Studio 2019+ 或 Visual Studio Build Tools
  - Android：Android Studio
  - iOS：Xcode（仅Mac）
  - Web：Chrome浏览器

### 安装

1. **克隆仓库**：
   ```bash
   git clone https://github.com/你的用户名/JingerNote.git
   cd JingerNote
   ```

2. **安装依赖**：
   ```bash
   flutter pub get
   ```

3. **运行应用**：
   - Windows：
     ```bash
     flutter run -d windows
     ```
   - Android：
     ```bash
     flutter run -d android
     ```
   - iOS：
     ```bash
     flutter run -d ios
     ```
   - Web：
     ```bash
     flutter run -d chrome
     ```

## 使用方法

1. **创建日记**：点击右下角的"+"按钮创建新日记
2. **编辑日记**：点击列表中的日记项进行编辑
3. **Markdown预览**：
   - 点击顶部的分割视图图标（左右箭头）切换到分割视图模式，实现实时预览
   - 点击顶部的眼睛图标切换到纯预览模式
   - 点击顶部的编辑图标切换到纯编辑模式
4. **添加图片**：点击"添加图片"按钮选择图片
5. **导出日记**：点击日记项右侧的下载图标导出日记
6. **导入日记**：点击右上角的导入导出图标（仅在桌面/移动平台可用）

## 项目结构

```
JingerNote/
├── lib/
│   ├── main.dart            # 应用入口
│   ├── models/              # 数据模型
│   │   └── diary.dart       # 日记模型
│   ├── pages/               # 页面
│   │   ├── home_page.dart   # 主页
│   │   └── edit_page.dart   # 编辑页面
│   └── services/            # 服务层
│       └── diary_service.dart # 日记服务
├── pubspec.yaml             # 依赖配置
└── README.md                # 项目说明
```

## 导入导出格式

- **导出**：每篇日记导出为一个独立文件夹，包含：
  - `content.md`：日记内容（Markdown格式）
  - `images/`：图片文件夹（包含嵌入的图片）

- **导入**：选择包含`content.md`文件的文件夹进行导入

## 注意事项

- Web平台上的图片使用base64编码存储在Markdown文件中
- Web平台暂不支持导入功能
- 移动平台和桌面平台使用SQLite进行本地存储

## 贡献

欢迎提交Issue和Pull Request来改进JingerNote！

## 许可证

MIT License
