#!/usr/bin/env python3
"""Makes Shared/l10n/{en,fr,es}.lproj/Localizable.strings from translations.tsv. Run after changing the .tsv.
A `{}` becomes both %@ and %lld, since SwiftUI's key depends on what's put there."""
import itertools, pathlib

here = pathlib.Path(__file__).resolve().parent.parent / "Shared" / "l10n"
rows = [l.split("|") for l in (here / "translations.tsv").read_text().splitlines() if l and not l.startswith("#")]
rows = [[c.replace("{#}", "{}") for c in r] for r in rows]


def quoted(s):
    return '"' + s.replace('"', '\\"') + '"'  # "\n" is already written as \n


def fill(s, kinds):
    if not kinds:
        return s
    s = s.replace("%", "%%")
    for i, k in enumerate(kinds):
        s = s.replace("{%d}" % (i + 1), "%%%d$%s" % (i + 1, k))
    for i, k in enumerate(kinds):
        if "{}" in s:
            s = s.replace("{}", "%%%d$%s" % (i + 1, k), 1)
    return s


for column, code in ((0, "en"), (1, "fr"), (2, "es")):
    out = ["/* Made by scripts/l10n-apple.py from translations.tsv. Don't edit. */"]
    for row in rows if code != "en" else []:
        english, text = row[0], row[column]
        n = english.count("{}")
        if n == 0:
            out.append(f"{quoted(english)} = {quoted(text)};")
        elif n <= 4:
            for kinds in itertools.product(("@", "lld"), repeat=n):
                key = english.replace("%", "%%")
                for k in kinds:
                    key = key.replace("{}", "%" + k, 1)
                out.append(f"{quoted(key)} = {quoted(fill(text, kinds))};")
    folder = here / f"{code}.lproj"
    folder.mkdir(exist_ok=True)
    (folder / "Localizable.strings").write_text("\n".join(out) + "\n")
    print(code, len(out) - 1)
