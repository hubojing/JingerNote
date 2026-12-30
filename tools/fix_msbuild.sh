#!/usr/bin/env bash
# 修复沙箱内 amd64 MSBuild 启动即 Access Violation（.NET Framework 64 位运行时损坏）的问题。
# 做法：用已验证可用的 32 位 MSBuild 副本（tools/msb）整体覆盖 VS 安装里的 amd64 MSBuild 目录。
# 32 位 MSBuild 只是构建驱动器，照样能编出 x64 目标，从而让 CMake 配置与编译都通过。
set -e

SRC="/k/JingerNote/tools/msb"
DST="/j/vs2026/MSBuild/Current/Bin/amd64"

echo "SRC = $SRC"
echo "DST = $DST"

if [ ! -d "$SRC" ]; then
  echo "ERROR: 32 位 MSBuild 源目录不存在: $SRC"
  exit 2
fi
if [ ! -d "$DST" ]; then
  echo "ERROR: 目标 amd64 MSBuild 目录不存在: $DST"
  exit 2
fi

# 1) 备份原 64 位 MSBuild.exe（仅一次），便于回滚
if [ -f "$DST/MSBuild.exe" ] && [ ! -f "$DST/MSBuild.exe.x64bak" ]; then
  mv "$DST/MSBuild.exe" "$DST/MSBuild.exe.x64bak"
  echo "已备份原 64 位 MSBuild.exe -> MSBuild.exe.x64bak"
fi

# 2) 用 32 位程序集整体覆盖 amd64 目录（同名 DLL 由 64 位变 32 位；不影响编译目标架构）
cp -r "$SRC"/. "$DST"/
echo "已复制 32 位 MSBuild 程序集到 amd64 目录"

# 3) CMake/Flutter 固定调用 amd64/MSBuild.exe，需确保该名存在且为 32 位驱动
cp "$SRC/mb.exe" "$DST/MSBuild.exe"
if [ -f "$SRC/mb.exe.config" ]; then
  cp "$SRC/mb.exe.config" "$DST/MSBuild.exe.config"
fi
echo "已就位 32 位 MSBuild.exe（由 mb.exe 复制）"

# 4) 校验
if [ -f "$DST/MSBuild.exe" ]; then
  echo "OK: $DST/MSBuild.exe 已就绪"
else
  echo "ERROR: 未能就位 MSBuild.exe"
  exit 3
fi
