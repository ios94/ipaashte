import lief
import os

dylibs = [
    "libsubstrate.dylib",
    "Julb.dylib",
    "IGCheck0ver.dylib",
    "AlertAshte.dylib"
]

for dylib_name in dylibs:
    if not os.path.exists(dylib_name):
        print(f"Skipping {dylib_name} (not found)")
        continue

    binary = lief.parse(dylib_name)
    binary.dylib_command.name = f"@executable_path/Frameworks/{dylib_name}"
    
    # چاککردنی ڕێڕەوی ناو Julb.dylib
    if dylib_name == "Julb.dylib":
        for lib in binary.libraries:
            if "libsubstrate" in lib.name or "CydiaSubstrate" in lib.name:
                lib.name = "@executable_path/Frameworks/libsubstrate.dylib"
                
    binary.write(dylib_name)
    print(f"Successfully patched: {dylib_name}")
