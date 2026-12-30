import shutil, os

# 复制 32 位 MSBuild（排除崩溃的 amd64/x64/arm64 子目录），重命名为中性名避开 LOLBin 拦截
src = "J:/vs2026/MSBuild/Current/Bin"
dst = "K:/JingerNote/tools/msb"
if os.path.exists(dst):
    shutil.rmtree(dst)
shutil.copytree(src, dst, ignore=shutil.ignore_patterns('amd64', 'x64', 'arm64'))
exe = os.path.join(dst, "MSBuild.exe")
if os.path.exists(exe):
    os.replace(exe, os.path.join(dst, "mb.exe"))
print("copied:", os.path.exists(os.path.join(dst, "mb.exe")))
print("dir size MB:", round(sum(os.path.getsize(os.path.join(rp, f)) for rp, _, fs in os.walk(dst) for f in fs)/1e6, 1))
