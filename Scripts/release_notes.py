#!/usr/bin/env python3
# Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.
"""Prints the description of the newest version for its release on GitHub, from Resources/News.json.

The app shows the news from it, in its own language: it finds the three languages in TITLES by their headings and
all the others by the code at the end of theirs.
Usage: release_notes.py > notes.md
"""
import json
import os
import sys

TITLES = {"en": "What's new in %s", "ru": "Что нового в %s", "uk": "Що нового у %s"}
INSTALL = """### Install

1. Download **Square-Away-%(version)s.dmg** below, open it and drag Square Away to Applications.
2. Open Square Away. It is not notarized by Apple, so macOS will block the first launch. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
3. To arrange windows, add the ready-made shortcut: one button in Square Away and one in Shortcuts. Everything else works at once.

macOS 14.2 or later, Apple silicon and Intel.

Already have Square Away? Open About and click Check: the app updates itself.

### Установка

Скачай **Square-Away-%(version)s.dmg** ниже, открой его и перетащи Square Away в «Программы». При первом запуске зайди в **Системные настройки → Конфиденциальность и безопасность** и нажми **«Все равно открыть»**. Чтобы выравнивать окна, добавь готовую команду: одна кнопка в Square Away и одна в «Командах». Остальное работает сразу.

Square Away уже стоит? Открой «О программе» и нажми «Проверить»: программа обновится сама.

### Встановлення

Завантаж **Square-Away-%(version)s.dmg** нижче, відкрий його й перетягни Square Away у «Програми». Під час першого запуску зайди в **Системні параметри → Приватність і безпека** й натисни **«Усе одно відкрити»**. Щоб вирівнювати вікна, додай готову команду: одна кнопка у Square Away і одна у «Швидких командах». Решта працює одразу.

Square Away вже встановлено? Відкрий «Про програму» й натисни «Перевірити»: програма оновиться сама."""


def part(heading: str, story: dict) -> str:
    points = "\n".join("- **%s** %s" % (point["title"], point["text"]) for point in story["points"])
    return "### %s\n\n%s\n\n%s" % (heading, story["intro"], points)


def main() -> None:
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources", "News.json")
    with open(path, encoding="utf-8") as f:
        news = json.load(f)
    version, stories = news["versions"][0]["version"], news["versions"][0]["stories"]
    others = {code: name for code, name in news["languages"].items() if code not in TITLES}
    parts = [part(title % version, stories[code]) for code, title in TITLES.items()]
    parts.append(INSTALL % {"version": version})
    parts.append("<details><summary>In %d other languages</summary>" % len(others))
    parts += [part("%s (%s)" % (name, code), stories[code]) for code, name in others.items()]
    parts.append("</details>")
    sys.stdout.reconfigure(encoding="utf-8")
    print("\n\n".join(parts))


if __name__ == "__main__":
    main()
