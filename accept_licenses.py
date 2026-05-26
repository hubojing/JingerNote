import subprocess
import os

env = os.environ.copy()
env['JAVA_HOME'] = 'K:\\androidstudio\\as\\jbr'
env['ANDROID_HOME'] = 'K:\\JingerNote\\android-sdk'
env['ANDROID_SDK_ROOT'] = 'K:\\JingerNote\\android-sdk'

flutter_exe = 'K:\\JingerNote\\flutter\\bin\\flutter.bat'

proc = subprocess.Popen(
    [flutter_exe, 'doctor', '--android-licenses'],
    env=env,
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
    text=True,
    cwd='K:\\JingerNote'
)

for _ in range(20):
    proc.stdin.write('y\n')
    proc.stdin.flush()

stdout, _ = proc.communicate(timeout=90)
print(stdout)
