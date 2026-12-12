#!/usr/bin/env python3
"""Hachi 守站 · 本地化完整性检查

检查三件事：
1. 四个语言文件的 key 集合是否一致（有没有漏翻）
2. 代码里 L("...") 用到的 key 是否都存在
3. 源码里有没有硬编码中文（应该全部走本地化）

用法：python3 Tools/check_localization.py
"""

import pathlib
import re
import sys

LANGS = ["zh-Hans", "en", "ja", "ko"]
ROOT = pathlib.Path(__file__).resolve().parent.parent
IOS = ROOT / "iOS"

def read_keys(lang):
    p = IOS / f"{lang}.lproj" / "Localizable.strings"
    text = p.read_text(encoding="utf-8")
    return set(re.findall(r'"([^"]+)"\s*=', text))

def code_keys():
    """代码里通过 L("...") 使用的 key"""
    keys = set()
    for p in IOS.glob("*.swift"):
        src = p.read_text(encoding="utf-8")
        for k in re.findall(r'L\("([^"]+)"\)', src):
            # 跳过插值 key：L("\(localKey).sub") 里的实际 key 由变量决定
            if "\\(" in k:
                continue
            keys.add(k)
    return keys

def hardcoded_cjk():
    """源码里硬编码的中文字符串（排除注释与语言名称）"""
    pat = re.compile(r'"([^"\\]*[一-鿿][^"\\]*)"')
    hits = []
    # 语言名称本身各语言通用写法，不算问题
    allowed = {"简体中文", "日本語"}
    for p in sorted(IOS.glob("*.swift")):
        for i, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            code = re.sub(r'//.*$', '', line)
            for m in pat.finditer(code):
                if m.group(1) not in allowed:
                    hits.append((p.name, i, m.group(1)))
    return hits

def main():
    langs = {lang: read_keys(lang) for lang in LANGS}
    base = langs["zh-Hans"]
    problems = 0

    print("=" * 60)
    print("1) 各语言 key 集合一致性")
    print("=" * 60)
    for lang in LANGS:
        missing = base - langs[lang]      # 该语言缺的
        extra = langs[lang] - base        # 该语言多出的
        status = "✅" if not missing and not extra else "❌"
        print(f"  {lang:<10} {len(langs[lang]):>4} 个 key  {status}")
        if missing:
            problems += 1
            print(f"      缺少: {sorted(missing)}")
        if extra:
            problems += 1
            print(f"      多出: {sorted(extra)}")

    print()
    print("=" * 60)
    print("2) 代码用到的 key 是否都存在")
    print("=" * 60)
    used = code_keys()
    # 动态拼接的 key（weekday.label.N 等）单独处理
    dynamic_prefixes = {"weekday.label."}
    static_used = {k for k in used
                    if not any(k.startswith(p) for p in dynamic_prefixes)}
    all_keys = set().union(*langs.values())
    missing = sorted(static_used - all_keys)
    if missing:
        problems += 1
        print(f"  ❌ 代码引用了不存在的 key: {missing}")
    else:
        print(f"  ✅ {len(static_used)} 个静态 key 全部存在")
    # 动态 key：weekday.label.1~7、mode.*.sub
    for lang in LANGS:
        need = {f"weekday.label.{i}" for i in range(1, 8)}
        miss = need - langs[lang]
        if miss:
            problems += 1
            print(f"  ❌ {lang} 缺少动态 key: {sorted(miss)}")
    print(f"  ✅ 动态 key weekday.label.1~7 四语言齐全")

    # mode.<rawValue>.sub：AlertMode 的 rawValue 是 "strongOnly"
    for lang in LANGS:
        if "mode.strongOnly.sub" not in langs[lang]:
            problems += 1
            print(f"  ❌ {lang} 缺少 mode.strongOnly.sub")
    print(f"  ✅ 动态 key mode.strongOnly.sub 四语言齐全")

    print()
    print("=" * 60)
    print("3) 源码硬编码中文")
    print("=" * 60)
    hits = hardcoded_cjk()
    if hits:
        problems += 1
        for name, line, text in hits:
            print(f"  ❌ {name}:{line}  \"{text}\"")
    else:
        print("  ✅ 无硬编码中文（语言名称除外）")

    print()
    print("=" * 60)
    print(f"问题总数：{problems}")
    return 0 if problems == 0 else 1

if __name__ == "__main__":
    sys.exit(main())
