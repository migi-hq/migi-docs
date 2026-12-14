# -*- coding: utf-8 -*-
"""擋下「一次把所有改過的檔案加進提交」的 git 指令（PreToolUse hook，管 PowerShell 與 Bash）。

為什麼要有（2026-12-14 使用者：「要怎麼避免? 因為現在會有多視窗工作」）：
  好幾個對話視窗共用同一個資料夾。管理後台的視窗用 `git add -u` 提交自己的改動，
  把門市 POS 視窗還沒提交的 Coupons.jsx 一起帶上正式站。當下沒有任何東西會提醒 ——
  寫進記憶與 CLAUDE.md 只是「記得」，而靠記性一定會再發生（同 cd_guard 的理由）。
  ⇒ 改成機制：這幾種寫法一律擋下，並列出目前改過的檔案，叫 Claude 一個一個寫檔名。

擋什麼：
  git add -u／--update／-A／--all／.／*／:/       （含 git stage）
  git commit -a／-am／--all                        （短旗標串裡有 a 就算，--amend 不算）
不擋：
  git add <檔名…>、git add <資料夾>（資料夾裡有沒有別人的檔案這裡判斷不了，自己看 git status）
⚠ 沒有逃生門：真的要全部加，就照下面列出來的清單把檔名寫出來 —— 寫的那一刻就會看到哪些不是自己的。
"""
import json
import re
import subprocess
import sys

try:
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
except Exception:
    pass

try:
    data = json.loads(sys.stdin.buffer.read().decode("utf-8", "replace") or "{}")
except Exception:
    sys.exit(0)  # 讀不到就放行，不能因為 hook 自己壞掉把所有指令擋死

cmd = ((data.get("tool_input") or {}).get("command") or "")
if "git" not in cmd:
    sys.exit(0)

# 引號裡的東西（路徑、提交訊息）先換成代號，裡面出現的「-a」「.」才不會被當成旗標
quoted = []


def _stash(m):
    quoted.append(m.group(0)[1:-1])
    return " \x00Q%d\x00 " % (len(quoted) - 1)


flat = re.sub(r'"(?:[^"\\]|\\.)*"|\'[^\']*\'', _stash, cmd)


def _unq(tok):
    m = re.fullmatch(r"\x00Q(\d+)\x00", tok)
    return quoted[int(m.group(1))] if m else tok


ADD_ALL = {"-u", "--update", "-A", "--all", ".", "./", "*", ":/", "--no-ignore-removal"}
hit = None      # (說明, 這個指令指定的 repo 路徑)

for seg in re.split(r"&&|\|\||[;|\n&]", flat):
    toks = seg.split()
    for i, t in enumerate(toks):
        if re.fullmatch(r"(?:.*[\\/])?git(?:\.exe)?", t, re.IGNORECASE):
            break
    else:
        continue
    j, repo = i + 1, None
    while j < len(toks) and toks[j].startswith("-"):       # git 自己的選項（-C 路徑、-c 設定…）
        if toks[j] in ("-C", "-c", "--git-dir", "--work-tree", "--namespace"):
            if toks[j] == "-C" and j + 1 < len(toks):
                repo = _unq(toks[j + 1])
            j += 2
        else:
            j += 1
    if j >= len(toks):
        continue
    sub, args = toks[j].lower(), toks[j + 1:]
    if sub in ("add", "stage"):
        for a in args:
            if a in ADD_ALL or re.fullmatch(r"-[a-zA-Z]*[uA][a-zA-Z]*", a):
                hit = ("git %s %s" % (sub, a), repo)
                break
    elif sub == "commit":
        for a in args:
            if a == "--all" or re.fullmatch(r"-[a-zA-Z]*a[a-zA-Z]*", a):
                hit = ("git commit %s" % a, repo)
                break
    if hit:
        break

if not hit:
    sys.exit(0)

what, repo = hit
listing = ""
try:
    r = subprocess.run(
        ["git", "-c", "core.quotepath=false", "-C", repo or data.get("cwd") or ".", "status", "--short"],
        capture_output=True, timeout=8,
    )
    lines = [l for l in r.stdout.decode("utf-8", "replace").splitlines() if l.strip()]
    if lines:
        more = "\n  …還有 %d 個" % (len(lines) - 40) if len(lines) > 40 else ""
        listing = "目前改過的檔案：\n  " + "\n  ".join(lines[:40]) + more + "\n"
except Exception:
    pass

sys.stderr.write(
    "【擋下 %s】好幾個對話視窗共用這個資料夾，一次全部加進去會把別的視窗改到一半的檔案一起提交。\n"
    "請只加這個對話自己改的檔案，一個一個寫檔名：\n"
    "  git -C \"<repo>\" add -- <檔案1> <檔案2> …\n"
    "  git -C \"<repo>\" commit -F <訊息檔>          （不要用 -a）\n"
    "%s"
    "不是這個對話改的就不要加；分不出來是誰改的，先問使用者。\n" % (what, listing)
)
sys.exit(2)
