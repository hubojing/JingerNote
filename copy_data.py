import shutil
import os

src = r"K:\JingerNote\data"
dst = r"K:\JingerNote\build_windows\runner\Release\data"

if os.path.exists(dst):
    shutil.rmtree(dst)
shutil.copytree(src, dst)
print("data directory copied successfully!")
