import shutil
import os

# 源文件
source_dir = r"K:\JingerNote\flutter\bin\cache\artifacts\engine\windows-x64"
dest_dir = r"K:\JingerNote\build_windows\runner\Release"

# 需要复制的 DLL 文件
dlls = ["flutter_windows.dll", "libtessellator.dll", "path_ops.dll"]

for dll in dlls:
    src = os.path.join(source_dir, dll)
    dst = os.path.join(dest_dir, dll)
    if os.path.exists(src):
        shutil.copy2(src, dst)
        print(f"Copied: {dll}")
    else:
        print(f"Not found: {dll}")

print("\nAll DLLs copied successfully!")
