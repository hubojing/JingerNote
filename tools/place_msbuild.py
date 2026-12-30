import os, shutil

# 仅覆盖 amd64 根级文件（目录可写、允许覆盖），不创建/访问子目录（子目录无写权限）。
# 32 位 MSBuild 运行只需根级 MSBuild.exe + 同名 DLL，无需那些子目录。
SRC = r"K:/JingerNote/tools/msb"
DST = r"J:/vs2026/MSBuild/Current/Bin/amd64"

mb = os.path.join(SRC, "mb.exe")
if os.path.exists(mb):
    shutil.copy2(mb, os.path.join(DST, "MSBuild.exe"))
    print("placed 32-bit MSBuild.exe")
else:
    print("ERROR: mb.exe not found in src")

mbc = os.path.join(SRC, "mb.exe.config")
if os.path.exists(mbc):
    shutil.copy2(mbc, os.path.join(DST, "MSBuild.exe.config"))
    print("placed MSBuild.exe.config")

# 确保根级核心 32 位 DLL 已就位（tools/msb 与 amd64 同名的都覆盖为 32 位）
for name in ["Microsoft.Build.dll", "Microsoft.Build.Framework.dll",
             "Microsoft.Build.Tasks.Core.dll", "Microsoft.Build.Utilities.Core.dll"]:
    s = os.path.join(SRC, name)
    if os.path.exists(s):
        shutil.copy2(s, os.path.join(DST, name))
        print("synced", name)

exe = os.path.join(DST, "MSBuild.exe")
print("MSBuild.exe exists:", os.path.exists(exe),
      "size:", os.path.getsize(exe) if os.path.exists(exe) else 0)
print("DONE")
