#!/usr/bin/env bash
# 一键构建 Windows Release EXE（绕开 amd64 MSBuild 崩溃，用 32 位 MSBuild 接手）
#
# 背景：沙箱里 J:/vs2026/MSBuild/Current/Bin/amd64/MSBuild.exe 启动即 Access violation
# （.NET Framework 64 位运行时损坏），导致 `flutter build windows` 在最后的
# cmake --build 步骤必崩。但 32 位 MSBuild 正常，且 CMake 配置/生成阶段均成功。
# 因此：先让 flutter 完成 Dart AOT 编译 + CMake 配置（崩于 amd64 --build 时忽略），
# 再用 32 位 MSBuild（tools/msb/mb.exe）手动构建 INSTALL 目标。
set -e
cd "$(dirname "$0")/.."

# 1) flutter 完成 Dart AOT 编译 + CMake 配置（会崩于 amd64 --build，忽略其退出码）
flutter build windows --release || echo "（flutter 在 amd64 MSBuild 步骤崩溃，下面用 32 位 MSBuild 接手）"

# 2) 用 32 位 MSBuild 手动构建 INSTALL 目标
export MSBUILDDISABLENODEREUSE=1
export PATH="$PWD/tools:$PATH"
tools/msb/mb.exe build/windows/x64/INSTALL.vcxproj \
  /p:Configuration=Release /p:Platform=x64 /p:VisualStudioVersion=18.0 /nodeReuse:false

echo ""
echo "✅ EXE 构建完成：build/windows/x64/runner/Release/jingernote.exe"

# 同步到项目根 output/（扁平分发路径，避免深层嵌套）
OUT="$PWD/output"
mkdir -p "$OUT/apk" "$OUT/exe"
# APK 若本次一并构建了则同步；未构建则跳过（不影响 exe）
if [ -f build/app/outputs/flutter-apk/JingerNote.apk ]; then
  cp build/app/outputs/flutter-apk/JingerNote.apk "$OUT/apk/"
fi
# EXE 必须连同整个 Release 目录（含 data/、*.dll 等）；排除旧锁残留
SRC=build/windows/x64/runner/Release
for f in "$SRC"/* "$SRC"/.[!.]*; do
  [ -e "$f" ] || continue
  bn=$(basename "$f")
  [ "$bn" = "jingernote.bak.exe" ] && continue
  cp -r "$f" "$OUT/exe/"
done

echo ""
echo "📦 分发产物已生成（扁平结构）："
echo "   output/apk/JingerNote.apk"
echo "   output/exe/  (含 jingernote.exe 及全部依赖 dll、data/)"
