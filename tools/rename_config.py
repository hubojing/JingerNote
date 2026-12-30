import os
d = "K:/JingerNote/tools/msb"
src = os.path.join(d, "MSBuild.exe.config")
dst = os.path.join(d, "mb.exe.config")
if os.path.exists(src):
    os.replace(src, dst)
print("renamed mb.exe.config exists:", os.path.exists(dst))
