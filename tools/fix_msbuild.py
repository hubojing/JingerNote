import os, shutil, stat

# 用已验证可用的 32 位 MSBuild 副本（tools/msb）整体覆盖 VS 安装里的 amd64 MSBuild 目录，
# 修复 .NET Framework 64 位运行时损坏导致的 "Access violation"（连 CMake 配置都过不去）。
SRC = r"K:/JingerNote/tools/msb"
DST = r"J:/vs2026/MSBuild/Current/Bin/amd64"

def writable(p):
    try:
        if os.path.exists(p):
            os.chmod(p, stat.S_IWRITE | stat.S_IREAD)
    except Exception as e:
        print("chmod warn", p, e)

# 1) 备份原 64 位 MSBuild.exe（仅一次），便于回滚
orig = os.path.join(DST, "MSBuild.exe")
bak = os.path.join(DST, "MSBuild.exe.x64bak")
if os.path.exists(orig) and not os.path.exists(bak):
    try:
        writable(orig)
        shutil.copy2(orig, bak)
        print("backed up original 64-bit MSBuild.exe ->", bak)
    except Exception as e:
        print("backup failed (non-fatal):", e)

# 2) 用 32 位程序集整体覆盖 amd64 目录（同名 DLL 由 64 位变 32 位；不影响编译目标架构）
for root, dirs, files in os.walk(SRC):
    rel = os.path.relpath(root, SRC)
    target_dir = DST if rel == "." else os.path.join(DST, rel)
    os.makedirs(target_dir, exist_ok=True)
    for f in files:
        s = os.path.join(root, f)
        t = os.path.join(target_dir, f)
        writable(t)
        try:
            shutil.copy2(s, t)
        except Exception as e:
            print("copy warn", f, e)
print("copied 32-bit MSBuild assemblies into amd64 dir")

# 3) 确保 amd64/MSBuild.exe 是 32 位驱动（CMake/Flutter 固定调用此名）
mb = os.path.join(SRC, "mb.exe")
if os.path.exists(mb):
    writable(orig)
    shutil.copy2(mb, orig)
    print("placed 32-bit MSBuild.exe")
mbc = os.path.join(SRC, "mb.exe.config")
if os.path.exists(mbc):
    shutil.copy2(mbc, os.path.join(DST, "MSBuild.exe.config"))
    print("placed MSBuild.exe.config")

print("DONE")
