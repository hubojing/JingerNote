import subprocess
import os
import sys

env = os.environ.copy()
env['JAVA_HOME'] = 'K:\\androidstudio\\as\\jbr'
env['ANDROID_HOME'] = 'K:\\JingerNote\\android-sdk'
env['ANDROID_SDK_ROOT'] = 'K:\\JingerNote\\android-sdk'
env['PATH'] = 'K:\\androidstudio\\as\\jbr\\bin;' + env.get('PATH', '')

flutter_exe = 'K:\\JingerNote\\flutter\\bin\\flutter.bat'

proc = subprocess.Popen(
    [flutter_exe, 'build', 'apk', '--debug', '-v'],
    env=env,
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
    text=True,
    cwd='K:\\JingerNote'
)

for line in proc.stdout:
    print(line, end='')
    sys.stdout.flush()

proc.wait()
print(f"\nExit code: {proc.returncode}")
