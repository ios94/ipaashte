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
        print(f"ئاگاداری: فایلی {dylib_name} نەدۆزرایەوە!")
        continue

    binary = lief.parse(dylib_name)
    
    # گۆڕینی ناونیشانی سەرەکی هەر فایلێک بۆ فۆڵدەری Frameworks
    binary.dylib_command.name = f"@executable_path/Frameworks/{dylib_name}"
    
    # ئەگەر فایلەکە Julb.dylib بوو، ڕێڕەوی libsubstrateـەکەی ناوی چاک دەکەین
    if dylib_name == "Julb.dylib":
        for lib in binary.libraries:
            if "libsubstrate.dylib" in lib.name:
                lib.name = "@executable_path/Frameworks/libsubstrate.dylib"
                
    binary.write(dylib_name)
    print(f"چاککرا: {dylib_name}")
