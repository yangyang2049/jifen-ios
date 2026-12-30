#!/usr/bin/env python3
"""Enforce the shared native theme in iPhone setup views and the bundled Mahjong sheet."""
import re
from theme_tokens import ROOT, blank_comments_only, count_metrics

features = ROOT / "jifen/Features"
home = features / "Home/Components"
views = sorted(home.glob("*Setup*.swift")) + [
    home / "NineBallPenaltySettingsView.swift",
    home / "NewGameDialogView.swift",
    home / "EightBallRulesHelpView.swift",
    home / "NineBallRulesView.swift",
    features / "Scoreboard/MultiScore/MultiScoreboardStyle.swift",
    features / "Groups/GroupMatchSetupSection.swift",
    features / "Timer/DualTimerSetupView.swift",
]
# Shared files also contain unrelated screens. Limit the audit to setup components.
partials = {
    features / "Scoreboard/Cards/RankCardLaunch.swift": "RankCardLaunchToggle",
    features / "Groups/GroupSupportViews.swift": "GroupSetupSeatField",
}
checks = re.compile(
    r"\bUIFont\.systemFont\(ofSize: \d|\.system\(size: \d|\.font\(\.|\.fontWeight\(\.|\.bold\(\)|"
    r"\.(?:padding|offset|lineSpacing|cornerRadius|minimumScaleFactor)\((?:\.\w+, |[xy]: )?-?\d|"
    r"\b(?:spacing|cornerRadius|lineWidth|iconFontSize|horizontalPadding): [1-9]|"
    r"\.frame\([^)]*\b(?:width|height|m(?:in|ax)(?:Width|Height)): [1-9]|"
    r"\.(?:foregroundStyle|foregroundColor|tint|background)\(\.(?:white|black|red|blue|green|gray|secondary)\b|"
    r"\bColor\.(?:white|black|red|green|blue|gray|orange)\b"
)


def switch_labels(code):
    """Check the visible text, including sibling labels on help + switch rows."""
    for toggle in re.finditer(r"^( *)Toggle\(", code, re.M):
        # Follow the label closure and chained modifiers, not the following control.
        end = re.search(r"\n {0,%d}(?=[A-Za-z@])" % len(toggle[1]), code[toggle.end():])
        row = code[toggle.start():toggle.end() + end.start()] if end else code[toggle.start():]
        if ".labelsHidden()" in row:
            # These switches have a separate title so the help button stays tappable.
            titles = re.split(r"\bText\(", code[:toggle.start()])
            row = titles[-1] if len(titles) > 1 else ""
        yield code.count("\n", 0, toggle.start()) + 1, row


problems = []
switch_count = confirm_count = 0
for file in [*views, *partials]:
    code = blank_comments_only(file.read_text())
    if file in partials:
        start = code.index(f"struct {partials[file]}:")
        code = "\n" * code.count("\n", 0, start) + code[start:code.index("\n}", start)]
    for line, label in switch_labels(code):
        switch_count += 1
        if ".setupFieldLabel()" not in label:
            problems.append(f"{file.name}:{line} Switch title must use setupFieldLabel()")
    # The SwiftUI default can produce a black foreground on a green action.
    for action in re.finditer(r"\.font\(SetupDialogActionMetrics\.confirmFont\)", code):
        confirm_count += 1
        if not re.match(r"\s*\.foreground(?:Style|Color)\([^)]*Theme\.textOnPrimary\b", code[action.end():]):
            number = code.count("\n", 0, action.start()) + 1
            problems.append(f"{file.name}:{number} Active confirmation text must use Theme.textOnPrimary")
    for n, line in enumerate(code.splitlines(), 1):
        if checks.search(line):
            problems.append(f"{file.name}:{n} {line.strip()}")
    if file in partials:
        continue
    for rule, count in count_metrics(file).items():
        if count:
            problems.append(f"{file.name}: {rule} = {count}")

# Read the actual asset shipped to WKWebView, independently of the generator checkout.
css = (ROOT / "jifen/Resources/mahjong-room.html").read_text().split("</style>", 1)[0]
for selector, declarations in re.findall(r"([^{}]+)\{([^{}]+)\}", css):
    if ".mj-setup" not in selector and ".mj-style" not in selector:
        continue
    if re.search(r"#[0-9a-fA-F]{3,8}\b|\b\d+(?:\.\d+)?px|font-weight:\s*(?:\d+|bold)|(?:color|background):\s*(?:black|white)", declarations):
        problems.append(f"Mahjong setup has a local style in {selector.strip()}")
    if ".mj-setup .row button.summary" in selector and "::" not in selector and "var(--setup-secondary)" not in declarations:
        problems.append("Mahjong setup summaries must use the field label color")
if "var(--setup-label)" not in css or "var(--setup-secondary)" not in css:
    problems.append("Missing Mahjong setup label tokens")
if problems:
    raise SystemExit("\n".join(problems))
print(f"PASS {len(views) + len(partials)} Swift files, {switch_count} switch titles, {confirm_count} primary actions and the bundled Mahjong setup sheet")
