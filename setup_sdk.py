import zipfile
import os
import shutil

zip_path = 'K:/JingerNote/cmdline-tools.zip'
extract_base = 'K:/JingerNote/android-sdk'

if os.path.exists(extract_base):
    shutil.rmtree(extract_base)

os.makedirs(extract_base)

with zipfile.ZipFile(zip_path, 'r') as zip_ref:
    zip_ref.extractall(extract_base)

inner_cmdline = os.path.join(extract_base, 'cmdline-tools')
if os.path.exists(inner_cmdline):
    final_path = os.path.join(extract_base, 'cmdline-tools', 'latest')
    os.makedirs(final_path, exist_ok=True)
    for item in os.listdir(inner_cmdline):
        if item != 'latest':
            src = os.path.join(inner_cmdline, item)
            dst = os.path.join(final_path, item)
            shutil.move(src, dst)

    nested_latest = os.path.join(final_path, 'latest')
    if os.path.exists(nested_latest):
        for item in os.listdir(nested_latest):
            shutil.move(os.path.join(nested_latest, item), os.path.join(final_path, item))
        shutil.rmtree(nested_latest)

print("SDK structure:")
for root, dirs, files in os.walk(os.path.join(extract_base, 'cmdline-tools')):
    level = root.replace(extract_base, '').count(os.sep) - 1
    indent = ' ' * 2 * level
    print(f"{indent}{os.path.basename(root)}/")

sdkmanager = os.path.join(extract_base, 'cmdline-tools', 'latest', 'bin', 'sdkmanager.bat')
print(f"\n sdkmanager exists: {os.path.exists(sdkmanager)}")
