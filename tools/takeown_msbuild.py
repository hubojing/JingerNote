import subprocess, getpass

target = r"J:\vs2026\MSBuild\Current\Bin\amd64\MSBuild.exe"

def run(args):
    r = subprocess.run(args, capture_output=True, encoding="gbk", errors="replace")
    return r.returncode, (r.stdout or r.stderr or "").strip().replace("\n", " ")

c, o = run(["takeown", "/f", target])
print("takeown:", c, o[:160])

user = getpass.getuser()
c, o = run(["icacls", target, "/grant", f"{user}:F"])
print(f"icacls user({user}):", c, o[:160])

c, o = run(["icacls", target, "/grant", "*S-1-5-32-544:F"])
print("icacls admins:", c, o[:160])

# 同时尝试对 amd64 目录取所有权（若用户是管理员，目录可写后覆盖更稳）
dir_t = r"J:\vs2026\MSBuild\Current\Bin\amd64"
c, o = run(["takeown", "/f", dir_t, "/r", "/d", "y"])
print("takeown dir:", c, o[:160])
c, o = run(["icacls", dir_t, "/grant", f"{user}:F", "/t"])
print(f"icacls dir user({user}):", c, o[:160])

print("DONE")
