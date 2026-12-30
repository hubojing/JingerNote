import subprocess

names = ["MSBuild.exe", "msbuild.exe", "devenv.exe", "cl.exe", "link.exe",
         "cmake.exe", "flutter.exe", "flutter.bat", "dotnet.exe", "conhost.exe"]
for n in names:
    r = subprocess.run(["taskkill", "/f", "/im", n],
                       capture_output=True, text=True)
    out = (r.stdout or r.stderr or "").strip().replace("\n", " ")
    if r.returncode == 0 or "success" in out.lower():
        print("killed", n, "->", out[:90])
    else:
        print("skip  ", n, "(no process)")
print("DONE")
