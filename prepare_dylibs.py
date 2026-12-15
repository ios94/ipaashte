import lief
import os

dylibs = [
    "libsubstrate.dylib",
    "IGashtemobile.dylib",
    "IGCheck0ver.dylib",
    "AlertAshte.dylib"
]

for dylib_name in dylibs:
    if not os.path.exists(dylib_name):
        print(f"ئاگاداری: فایلی {dylib_name} نەدۆزرایەوە!")
        continue

    fat = lief.MachO.parse(dylib_name)
    if not fat:
        print(f"هەڵە لە خوێندنەوەی: {dylib_name}")
        continue

    for binary in fat:
        # گۆڕینی ناونیشانی سەرەکی هەر فایلێک بۆ فۆڵدەری Frameworks
        if binary.has_dylib_command:
            binary.dylib_command.name = f"@executable_path/Frameworks/{dylib_name}"
        
        # چاککردنی ڕێڕەوی libsubstrate لەناو IGashtemobile.dylib
        if dylib_name == "IGashtemobile.dylib":
            for lib in binary.libraries:
                if "libsubstrate.dylib" in lib.name or "CydiaSubstrate" in lib.name:
                    lib.name = "@executable_path/Frameworks/libsubstrate.dylib"

    fat.write(dylib_name)
    print(f"چاککرا: {dylib_name}")
