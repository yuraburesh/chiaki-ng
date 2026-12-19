#!/usr/bin/env python3
"""Швидкі оновлення програми AnyPlay для комп'ютера (з 188): вигляд і тексти без нової збірки.

Що робить: пакує gui/src/qml (усі файли з qml.qrc) і gui/res/i18n/*.json в один стиснений файл .rcc,
підписує опис ключем керівника (Ed25519, той самий, що для оновлень бота) і кладе в гілку anyplay-patch
цього репозиторію (desktop/<збірка>.json і desktop/AnyPlay-<збірка>-<N>.rcc). Цю гілку не збирає жоден
workflow. Програми раз на 30 хвилин (і при натиску на номер версії) беруть опис з raw.githubusercontent.com,
перевіряють підпис і SHA-256, завантажують файл і пропонують перезапуститись. Версія стає «188.1», «188.2»…

Коли МОЖНА: змінились лише QML і переклади (gui/src/qml/**, gui/res/i18n/**). Інструмент сам звіряє
файли зі збіркою, на якій стоять клієнти (коміт її релізу на GitHub), і відмовляє, якщо змінено C++,
ресурси чи бібліотеки: тоді потрібна звичайна збірка ([win][mac]).

Команди:
  python3 tools/anyplay_patch.py status                       — що опубліковано для найновішої збірки
  python3 tools/anyplay_patch.py push --notes "що змінилось"  — зібрати, підписати й надіслати
        [--base 188]  для якої збірки (типово найновіша збірка для комп'ютера з релізів GitHub)
        [--dry-run]   лише зібрати й перевірити, нічого не надсилати (ключ не потрібен)
        [--notes-en ".."] [--notes-ru ".."] … «Що нового» іншими мовами
  python3 tools/anyplay_patch.py revoke                       — відкликати: програми повернуться до вбудованого
                                                                вигляду з наступного запуску

Ключ керівника (секретний) НЕ в репозиторії. Шукаю його там само, де tools/publish_bot.py у anyplay-bot:
  $ANYPLAY_SIGN_KEY_FILE, /mnt/user-data/outputs/.службове/ключ керівника.txt, ~/.anyplay/ключ керівника.txt
Потрібні: git, rcc (Qt 6; або pip install PySide6), pip install pynacl.
"""
import argparse
import base64
import glob
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = "yuraburesh/chiaki-ng"
BRANCH = "anyplay-patch"
RAW = f"https://raw.githubusercontent.com/{REPO}/{BRANCH}/desktop/"
SIGN_CONTEXT = b"anyplay-app-patch-v1\n"
PUBLISHER_KEY = "QdZqwTPJNqp3Rs9kS7q7QhiYGhRmGxuZ9m3ZsqrTsKo="   # має збігатися з anyplaypatch.cpp
FIRST_BASE = 188                                                  # з цієї збірки програма вміє швидкі оновлення
KEY_PATHS = [os.environ.get("ANYPLAY_SIGN_KEY_FILE", ""),
             "/mnt/user-data/outputs/.службове/ключ керівника.txt",
             os.path.expanduser("~/.anyplay/ключ керівника.txt")]
# що можна міняти між збіркою і швидким оновленням (решта потрапляє в програму лише зі збіркою)
ALLOWED = (r"^gui/src/qml/", r"^gui/res/i18n/", r"^android/", r"^ios/", r"^tvos/", r"^tizen/", r"^webhost/",
           r"^tools/", r"^\.github/", r"^[^/]+\.md$", r"^anyplay-notes[^/]*\.txt$", r"^anyplay-build\.txt$")
LANGS = ("en", "de", "es", "pt", "pl", "ru")


def git(*args, cwd=ROOT, check=True) -> str:
    r = subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True)
    if check and r.returncode != 0:
        sys.exit(f"git {' '.join(args)}: {r.stderr.strip()}")
    return r.stdout.strip()


def gh_json(path: str):
    if shutil.which("gh"):
        r = subprocess.run(["gh", "api", path], capture_output=True, text=True)
        if r.returncode == 0:
            return json.loads(r.stdout)
    req = urllib.request.Request("https://api.github.com/" + path, headers={"Accept": "application/vnd.github+json"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read())


def desktop_releases() -> dict:
    """{збірка: тег релізу anyplay-rNNN} для релізів, де є файли програми для комп'ютера."""
    out = {}
    for page in (1, 2):
        for rel in gh_json(f"repos/{REPO}/releases?per_page=100&page={page}"):
            for a in rel.get("assets", []):
                m = re.fullmatch(r"AnyPlay-(Windows|Mac|Mac-Intel)-(\d+)\.(exe|zip)", a["name"])
                if m and re.fullmatch(r"anyplay-r\d+", rel["tag_name"]):
                    out.setdefault(int(m.group(2)), rel["tag_name"])
    return out


def build_commit(tag: str) -> str:
    """Коміт, з якого зібрано реліз. Тег і target_commitish релізу на нього НЕ вказують (там main), тому беремо
    коміт запуску anyplay.yml з тим самим номером (anyplay-r215 — запуск №215)."""
    run_no = int(tag.rsplit("r", 1)[1])
    for page in range(1, 6):
        runs = gh_json(f"repos/{REPO}/actions/workflows/anyplay.yml/runs?per_page=100&page={page}").get("workflow_runs", [])
        for run in runs:
            if run.get("run_number") == run_no:
                return run["head_sha"]
        if not runs:
            break
    sys.exit(f"Не знайшов запуск збірки №{run_no} ({tag}), щоб дізнатися її коміт.")


def find_rcc() -> str:
    cands = [os.environ.get("RCC", ""), shutil.which("rcc") or "", "/usr/lib/qt6/libexec/rcc",
             "/usr/lib/x86_64-linux-gnu/qt6/libexec/rcc"]
    try:
        import PySide6
        cands.append(os.path.join(os.path.dirname(PySide6.__file__), "Qt", "libexec", "rcc"))
        cands.append(os.path.join(os.path.dirname(PySide6.__file__), "rcc.exe"))
    except ImportError:
        pass
    for c in cands:
        if c and os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    sys.exit("Немає rcc (Qt 6). Постав: pip install PySide6, або вкажи шлях у змінній RCC.")


def signing_key():
    import nacl.signing
    for p in KEY_PATHS:
        if p and os.path.exists(p):
            k = nacl.signing.SigningKey(base64.b64decode(open(p).read().strip()))
            if base64.b64encode(bytes(k.verify_key)).decode() != PUBLISHER_KEY:
                sys.exit(f"Ключ у {p} не той: його публічна частина не збігається з вбудованою в програму.")
            return k
    sys.exit("Немає ключа керівника (див. початок файлу tools/anyplay_patch.py).")


def published(base: int) -> dict | None:
    """Поточний опис з гілки (свіжий, через git, а не кеш raw)."""
    r = subprocess.run(["git", "fetch", "-q", "origin", BRANCH], cwd=ROOT, capture_output=True, text=True)
    if r.returncode != 0:
        return None
    r = subprocess.run(["git", "show", f"FETCH_HEAD:desktop/{base}.json"], cwd=ROOT, capture_output=True, text=True)
    if r.returncode != 0:
        return None
    env = json.loads(r.stdout)
    return json.loads(base64.b64decode(env["manifest"]))


def check_changes(base_commit: str):
    """Між збіркою і поточними файлами змінились лише QML і переклади?"""
    subprocess.run(["git", "fetch", "-q", "origin", base_commit], cwd=ROOT, capture_output=True)
    if subprocess.run(["git", "cat-file", "-e", base_commit], cwd=ROOT).returncode != 0:
        sys.exit(f"Немає коміту збірки {base_commit} (git fetch origin не допоміг).")
    changed = set(git("diff", "--name-only", base_commit).splitlines())
    changed |= set(git("ls-files", "--others", "--exclude-standard").splitlines())
    bad = sorted(f for f in changed if f and not any(re.search(a, f) for a in ALLOWED))
    if bad:
        sys.exit("Після збірки змінено не лише вигляд і тексти, тож швидке оновлення не підійде — потрібна збірка:\n  "
                 + "\n  ".join(bad[:30]))
    return sorted(f for f in changed if f.startswith(("gui/src/qml/", "gui/res/i18n/")))


def build_rcc(out: str):
    qml_dir = os.path.join(ROOT, "gui", "src", "qml")
    files = []
    for f in ET.parse(os.path.join(qml_dir, "qml.qrc")).getroot().iter("file"):
        files.append((f.get("alias") or f.text.strip(), os.path.join(qml_dir, f.text.strip())))
    names = {a for a, _ in files}
    for p in sorted(glob.glob(os.path.join(qml_dir, "**", "*.qml"), recursive=True)):
        rel = os.path.relpath(p, qml_dir).replace(os.sep, "/")
        if rel not in names:
            sys.exit(f"{rel} немає в gui/src/qml/qml.qrc — додай його туди (інакше і збірка його не побачить).")
    for p in sorted(glob.glob(os.path.join(ROOT, "gui", "res", "i18n", "*.json"))):
        files.append(("i18n/" + os.path.basename(p), p))
    if "Main.qml" not in {a for a, _ in files}:
        sys.exit("У qml.qrc немає Main.qml")
    with tempfile.TemporaryDirectory() as tmp:
        qrc = os.path.join(tmp, "patch.qrc")
        with open(qrc, "w", encoding="utf-8") as f:
            f.write('<RCC>\n  <qresource prefix="/">\n')
            for alias, path in files:
                f.write(f'    <file alias="{alias}">{os.path.abspath(path)}</file>\n')
            f.write("  </qresource>\n</RCC>\n")
        cmd = [find_rcc(), "--binary", "--format-version", "3", "--compress-algo", "zlib", "-o", out, qrc]
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode != 0:
            sys.exit("rcc: " + (r.stderr or r.stdout))
    return len(files)


def envelope(manifest: dict, key) -> dict:
    m = json.dumps(manifest, ensure_ascii=False, sort_keys=True).encode()
    sig = key.sign(SIGN_CONTEXT + m).signature
    return {"manifest": base64.b64encode(m).decode(), "signature": base64.b64encode(sig).decode()}


def commit_to_branch(files: dict, message: str):
    """files: {шлях у гілці: байти}. Комітить у гілку anyplay-patch через окрему робочу копію."""
    with tempfile.TemporaryDirectory() as tmp:
        wt = os.path.join(tmp, "wt")
        exists = subprocess.run(["git", "fetch", "-q", "origin", BRANCH], cwd=ROOT, capture_output=True).returncode == 0
        if exists:
            git("worktree", "add", "-q", "--detach", wt, "FETCH_HEAD")
        else:
            git("worktree", "add", "-q", "--detach", wt, "HEAD")
            git("checkout", "-q", "--orphan", "anyplay-patch-new", cwd=wt)
            git("rm", "-rqf", ".", cwd=wt)
            with open(os.path.join(wt, "README.md"), "w", encoding="utf-8") as f:
                f.write("# Швидкі оновлення AnyPlay\n\nФайли кладе tools/anyplay_patch.py з гілки anyplay. Вручну не міняти.\n")
        try:
            for rel, data in files.items():
                p = os.path.join(wt, rel)
                os.makedirs(os.path.dirname(p), exist_ok=True)
                with open(p, "wb") as f:
                    f.write(data)
            # старі файли .rcc тієї ж збірки прибираємо (у програм вони вже завантажені або більше не потрібні)
            for rel in files:
                m = re.fullmatch(r"desktop/AnyPlay-(\d+)-(\d+)\.rcc", rel)
                if m:
                    for old in glob.glob(os.path.join(wt, "desktop", f"AnyPlay-{m.group(1)}-*.rcc")):
                        if os.path.basename(old) != os.path.basename(rel):
                            os.remove(old)
            git("add", "-A", cwd=wt)
            git("commit", "-q", "-m", message, cwd=wt)
            for attempt in range(4):
                r = subprocess.run(["git", "push", "-q", "origin", f"HEAD:refs/heads/{BRANCH}"], cwd=wt,
                                   capture_output=True, text=True)
                if r.returncode == 0:
                    break
                time.sleep(2 ** attempt * 2)
            else:
                sys.exit("git push: " + r.stderr)
        finally:
            git("worktree", "remove", "--force", wt, check=False)


def pick_base(args) -> tuple[int, str]:
    rel = desktop_releases()
    base = args.base or max(rel)
    if base not in rel:
        sys.exit(f"Немає релізу збірки {base} для комп'ютера на GitHub. Є: {', '.join(map(str, sorted(rel)[-5:]))}")
    if base < FIRST_BASE:
        sys.exit(f"Збірка {base} ще не вміє швидких оновлень (з {FIRST_BASE}). Потрібна звичайна збірка.")
    return base, build_commit(rel[base])


def cmd_status(args):
    rel = desktop_releases()
    base = args.base or max(rel)
    m = published(base)
    print(f"Найновіша збірка для комп'ютера: {max(rel)}; дивлюсь {base}")
    if not m:
        print("Швидких оновлень для неї ще не було.")
    elif m["level"] == 0:
        print(f"Швидкі оновлення відкликано ({m.get('date', '')}).")
    else:
        print(f"Опубліковано {base}.{m['level']} ({m.get('date', '')}, {m['size'] // 1024} КБ): {m.get('notes', '')}")


def cmd_push(args):
    base, commit = pick_base(args)
    changed = check_changes(commit)
    if not changed and not args.force:
        sys.exit(f"Вигляд і тексти не змінювались після збірки {base}: оновлювати нічого.")
    with tempfile.TemporaryDirectory() as tmp:
        out = os.path.join(tmp, "patch.rcc")
        n = build_rcc(out)
        data = open(out, "rb").read()
    prev = published(base) or {}
    level = int(prev.get("level") or 0) + 1
    if prev.get("level") == 0:
        level = int(prev.get("last") or 0) + 1
    name = f"AnyPlay-{base}-{level}.rcc"
    manifest = {"base": base, "level": level, "url": RAW + name, "sha256": hashlib.sha256(data).hexdigest(),
                "size": len(data), "notes": args.notes.strip(), "date": time.strftime("%Y-%m-%d %H:%M"),
                "commit": git("rev-parse", "HEAD")}
    for lang in LANGS:
        v = getattr(args, f"notes_{lang}")
        if v:
            manifest[f"notes_{lang}"] = v.strip()
    print(f"Збірка {base} (коміт {commit[:8]}), швидке оновлення {base}.{level}: {n} файлів, {len(data) // 1024} КБ")
    print("Змінено після збірки:\n  " + "\n  ".join(changed or ["(нічого)"]))
    if args.dry_run:
        print("Перевірка без надсилання: усе гаразд.")
        return
    env = envelope(manifest, signing_key())
    commit_to_branch({f"desktop/{name}": data,
                      f"desktop/{base}.json": json.dumps(env, ensure_ascii=False, indent=1).encode()},
                     f"Швидке оновлення {base}.{level}: {args.notes.strip()}")
    print(f"Надіслано {base}.{level}. Програми побачать його протягом 30 хвилин (або одразу — натиском на номер версії).")


def cmd_revoke(args):
    base, _ = pick_base(args)
    prev = published(base) or {}
    manifest = {"base": base, "level": 0, "last": int(prev.get("level") or 0), "date": time.strftime("%Y-%m-%d %H:%M")}
    env = envelope(manifest, signing_key())
    commit_to_branch({f"desktop/{base}.json": json.dumps(env, ensure_ascii=False, indent=1).encode()},
                     f"Швидкі оновлення збірки {base} відкликано")
    print(f"Відкликано: програми {base} з наступного запуску працюватимуть з вбудованим виглядом.")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("status")
    s.add_argument("--base", type=int, default=0)
    s.set_defaults(fn=cmd_status)
    p = sub.add_parser("push")
    p.add_argument("--notes", required=True)
    for lang in LANGS:
        p.add_argument(f"--notes-{lang}", default="")
    p.add_argument("--base", type=int, default=0)
    p.add_argument("--dry-run", action="store_true")
    p.add_argument("--force", action="store_true", help="надіслати, навіть якщо QML не змінювались")
    p.set_defaults(fn=cmd_push)
    r = sub.add_parser("revoke")
    r.add_argument("--base", type=int, default=0)
    r.set_defaults(fn=cmd_revoke)
    a = ap.parse_args()
    a.fn(a)


if __name__ == "__main__":
    main()
