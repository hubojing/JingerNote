# mobile_scanner 本地 fork（5.1.1）

本目录是 `mobile_scanner 5.1.1` 的本地副本，仅用于本项目（JingerNote）。
通过根 `pubspec.yaml` 的 `dependency_overrides` 生效。

## 为什么 fork

1. **版本被 SDK 锁死**：`mobile_scanner ≥5.2.0` 要求 Dart `>=3.4.0`，而本项目
   Flutter 3.19.6 自带 Dart 3.3.4 → 无法使用官方修复了 Android 16 相机问题的
   7.4.x。
2. **5.1.1 有两个真实缺陷**（均已在官方 7.4.x 修复）：
   - `MobileScanner.start()` 里 `cameraProviderFuture.get()` **没有 try/catch**，
     CameraX 初始化失败时抛出的 `ExecutionException` 会逃逸出主线程回调，
     **直接崩掉宿主 App**（官方 7.4.2 的注释明确描述了这一点）。
   - 相机启动链路**没有任何埋点**，遇到「future 永不完成」的静默挂起时，
     Dart 侧收不到任何回调，无法判断卡在哪一步。

## 本 fork 的改动

`android/src/main/kotlin/dev/steenbakker/mobile_scanner/`

| 文件 | 改动 |
| --- | --- |
| `CameraDiag.kt`（新增） | 线程安全的启动链路埋点日志（带 `elapsedRealtime` 时间戳），上限 60 行 |
| `MobileScanner.kt` | ① 新增 `configureCameraProcessProvider()`：显式用 `Camera2Config` 配置 `ProcessCameraProvider` 并压低日志级别（对齐官方 7.4.x 做法）；② `start()` 各关键节点打点；③ `cameraProviderFuture.get()` 加 try/catch，失败改走 `mobileScannerErrorCallback(NoCamera())` 而不是崩 App；④ 10 秒看门狗：仅记录「future 从未回调」，帮助定位静默挂起 |
| `MobileScannerHandler.kt` | 新增 `diagnostics` method：把埋点日志回传 Dart；`state` / `request` / `start` 也打点 |

Dart 侧通过 `CameraDiagnostics`（`lib/services/camera_diagnostics.dart`）读取并
展示在扫码失败页上，用户可长按复制回传。

## 升级注意

将来升级 Flutter SDK（≥3.22，Dart ≥3.4）后，应删除本 fork 与
`dependency_overrides`，改用官方 `mobile_scanner ≥7.4.1`（其已修上述两个问题）。
