#!/usr/bin/env python3
"""화면 문구 번역 검사: 소스의 한국어 원문과 Resources/en.lproj/Localizable.strings를 비교한다.

  scripts/check-localization.py            검사 (문제가 있으면 종료 코드 1)
  scripts/check-localization.py --missing  번역이 빠진 원문만 출력
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TABLE = ROOT / "Resources/en.lproj/Localizable.strings"
HANGUL = re.compile("[가-힣]")
# 통신사에 보내는 신고 문구와 보고서는 한국어로만 쓴다. 화면에도 나오는 두 함수만 번역한다.
REPORT_FUNCTIONS = {"label", "durationText"}


def parse_string(s, i):
    """s[i]의 문자열을 읽어 (끝 위치, 조각 목록)을 돌려준다. 조각은 (글자인지, 시작, 끝)."""
    quote = '"""' if s.startswith('"""', i) else '"'
    j = start = i + len(quote)
    parts = []
    while True:
        if s.startswith(quote, j):
            parts.append((True, start, j))
            return j + len(quote), parts
        if s[j] == "\\":
            if s[j + 1] == "(":
                end = skip_parens(s, j + 1)
                parts += [(True, start, j), (False, j + 2, end - 1)]
                j = start = end
            else:
                j += 2
            continue
        j += 1


def skip_parens(s, i):
    depth = 0
    while True:
        if s[i] == '"':
            i = parse_string(s, i)[0]
            continue
        depth += {"(": 1, ")": -1}.get(s[i], 0)
        i += 1
        if depth == 0:
            return i


def literals(s, i=0, end=None):
    end = len(s) if end is None else end
    while i < end:
        if s.startswith("//", i):
            i = s.find("\n", i)
            if i < 0:
                return
        elif s.startswith("/*", i):
            i = s.index("*/", i) + 2
        elif m := re.match(r'(#+)"', s[i:i + 6]):
            i = s.index('"' + m[1], i + len(m[0])) + 1 + len(m[1])
        elif s[i] == '"':
            stop, parts = parse_string(s, i)
            yield i, parts
            for text, a, b in parts:
                if not text:
                    yield from literals(s, a, b)
            i = stop
        else:
            i += 1


def unescape(s):
    s = re.sub(r"\\u\{([0-9a-fA-F]+)\}", lambda m: chr(int(m[1], 16)), s)
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m[1], m[1]), s)


def source_keys():
    keys, bare = {}, []
    for folder in ("App", "Shared", "Internet", "Cleanup", "Daemon"):
        for path in sorted((ROOT / "Sources" / folder).glob("*.swift")):
            s = path.read_text(encoding="utf-8")
            for pos, parts in literals(s):
                if not any(t and HANGUL.search(s[a:b]) for t, a, b in parts):
                    continue
                line = s[s.rfind("\n", 0, pos) + 1:pos]
                if folder == "Daemon" and "print(" in line:
                    continue                          # 로그는 한국어로만 남긴다
                if path.name == "ReportBuilder.swift":
                    names = re.findall(r"(?:func|var|static let) (\w+)", s[:pos])
                    if names[-1] not in REPORT_FUNCTIONS:
                        continue
                n, key = 0, ""
                for text, a, b in parts:
                    if text:
                        key += unescape(s[a:b])
                    else:
                        n += 1
                        key += "{%d}" % n
                if s[:pos].endswith("String(format: "):
                    count = iter(range(1, 20))
                    key = re.sub(r"%(?:\.\d+f|d|%)", lambda m: "%" if m[0] == "%%" else "{%d}" % next(count), key) \
                        if folder != "App" else key
                where = f"{path.relative_to(ROOT)}:{s.count(chr(10), 0, pos) + 1}"
                keys.setdefault(key, where)
                if folder == "App" and not s[:pos].endswith("L(") and "enum Kind: String" not in line:
                    bare.append(f"{where}: {key}")
    for carrier in json.loads((ROOT / "Resources/carriers.json").read_text(encoding="utf-8")):
        if HANGUL.search(carrier["name"]):
            keys.setdefault(carrier["name"], "Resources/carriers.json")
    return keys, bare


def load_strings(path):
    out, repeated = {}, []
    for m in re.finditer(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";\s*$', path.read_text(encoding="utf-8"), re.M):
        key = unescape(m[1])
        if key in out:
            repeated.append(key)
        out[key] = unescape(m[2])
    return out, repeated


def marks(s):
    return sorted(re.findall(r"\{\d+\}|%(?:\.\d+f|d|%)", s))


def main():
    keys, bare = source_keys()
    table, repeated = load_strings(TABLE) if TABLE.exists() else ({}, [])
    missing = [k for k in keys if not table.get(k)]
    if sys.argv[1:] == ["--missing"]:
        print("\n".join(json.dumps(k, ensure_ascii=False) for k in missing))
        return 0
    problems = [f"L()로 감싸지 않은 문구  {b}" for b in bare]
    problems += [f"빠짐  {k!r}  ({keys[k]})" for k in missing]
    problems += [f"쓰지 않음  {k!r}" for k in table if k not in keys]
    problems += [f"중복  {k!r}" for k in repeated]
    problems += [f"값 자리 불일치  {k!r} → {v!r}" for k, v in table.items() if marks(k) != marks(v)]
    problems += [f"한글이 남음  {v!r}" for v in table.values() if HANGUL.search(v)]
    print("\n".join(problems) or f"문구 {len(keys)}개: 빠진 번역 없음")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
