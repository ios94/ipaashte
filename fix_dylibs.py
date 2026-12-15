import os
import subprocess

dylibs = [
    "libsubstrate.dylib",
    "IGashtemobile.dylib",
    "IGCheck0ver.dylib",
    "AlertAshte.dylib"
]

for dylib_name in dylibs:
    if not os.path.exists(dylib_name):
        print(f"Skipping {dylib_name} (not found)")
        continue

    new_id = f"@executable_path/Frameworks/{dylib_name}"
    subprocess.run(["install_name_tool", "-id", new_id, dylib_name], check=False)

    if dylib_name == "IGashtemobile.dylib":
        out = subprocess.check_output(["otool", "-L", dylib_name]).decode("utf-8", errors="ignore")
        for line in out.splitlines()[1:]:
            dep = line.strip().split(" ")[0]
            if "substrate" in dep.lower():
                subprocess.run(
                    ["install_name_tool", "-change", dep, "@executable_path/Frameworks/libsubstrate.dylib", dylib_name],
                    check=False
                )

    print(f"Patched: {dylib_name}")
