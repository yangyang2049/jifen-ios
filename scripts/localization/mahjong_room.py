"""Build localized offline rooms from the current bundled client, preserving its engine and artwork.

Run after refreshing mahjong-room.html. Only literal UI strings in the bundled
source are translated. Stored games, player input and bridge payloads never
undergo text substitution. Table columns are English and Traditional Chinese.
"""
import argparse
import json
from pathlib import Path
import re

HERE = Path(__file__).resolve().parent
RESOURCES = HERE.parents[1] / "jifen" / "Resources"
LABELS = json.loads((HERE / "mahjong_room.json").read_text())
LITERAL = re.compile(r'"((?:[^"\\]|\\.)*)"')
HAN = re.compile(r'[一-鿿]')


def render(source, language, index):
    head, script = source.split("<script>")
    seen = set()

    def localize(match):
        # esbuild emits both Unicode and short hexadecimal escapes.
        token = re.sub(r'\\x([0-9a-fA-F]{2})', r'\\u00\1', match[0])
        if r'\u' not in token and not HAN.search(token):
            return match[0]
        label = json.loads(token)
        if not HAN.search(label):
            return match[0]
        seen.add(label)
        return json.dumps(LABELS[label][index]).replace("<", r"\u003c")

    script = LITERAL.sub(localize, script)
    if seen != set(LABELS):
        raise ValueError(f"Remove stale Mahjong labels: {set(LABELS) - seen}")
    title = ("Mahjong", "麻將計分")[index]
    head = head.replace('lang="zh-CN"', f'lang="{language}"').replace("<title>麻将计分</title>", f"<title>{title}</title>")
    return head + "<script>" + script


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    original = (RESOURCES / "mahjong-room.html").read_text()
    for index, language in enumerate(("en", "zh-Hant")):
        output = RESOURCES / f"mahjong-room-{language}.html"
        html = render(original, language, index)
        if args.check:
            if output.read_text() != html:
                raise SystemExit(f"Stale Mahjong room: {output.name}")
        else:
            output.write_text(html)
