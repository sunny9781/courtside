#!/usr/bin/env python3
"""Writes expected.txt: how Android groups samples.txt (3.34). check.yml then checks that the Apple apps'
CategoryGrouping gives exactly the same folders. Needs kotlinc (KOTLINC=/path/to/kotlinc) and java.
    python3 scripts/grouping/make_expected.py
Run it after changing Android's Categories (Matcher.kt) or CategoryGrouping (Guide.kt), or samples.txt."""
import os, subprocess, tempfile, pathlib

root = pathlib.Path(__file__).resolve().parents[2]
src = root / "android/app/src/main/java/ca/sunny9781/courtside"
here = pathlib.Path(__file__).resolve().parent

m = (src / "Matcher.kt").read_text()
cat = m[:m.index("/** Ties games to channels")]
g = (src / "Guide.kt").read_text()
grp = g[:g.index("/**\n * One search box")].replace("package ca.sunny9781.courtside", "")
s = (src / "Settings.kt").read_text()
i = s.index("object NaturalOrder")
natural = s[i:s.index("\n}\n", i) + 3]
main = r'''
internal val NonWord = Regex("[^\\p{L}\\p{N}]+")
data class ChannelCategory(val id: String, val name: String)
fun dump(nodes: List<CategoryGrouping.Node>, path: String, out: MutableList<String>) {
    for (n in nodes) {
        if (n.isGroup) dump(n.children, if (path.isEmpty()) n.name else path + " > " + n.name, out)
        else out.add(path + " :: " + n.name + " [" + n.categories[0].id + "]")
    }
}
fun main(args: Array<String>) {
    val names = java.io.File(args[0]).readLines().filter { it.isNotBlank() }
    val out = mutableListOf<String>()
    dump(CategoryGrouping.build(names.mapIndexed { i, n -> ChannelCategory("c" + i, n) }), "", out)
    val w = java.io.PrintStream(java.io.FileOutputStream(args[1]), true, "UTF-8")
    out.forEach { w.println(it) }
}
'''
with tempfile.TemporaryDirectory() as tmp:
    kt = pathlib.Path(tmp) / "Harness.kt"
    kt.write_text(cat + grp + natural + main)
    jar = pathlib.Path(tmp) / "h.jar"
    subprocess.run([os.environ.get("KOTLINC", "kotlinc"), str(kt), "-include-runtime", "-d", str(jar)], check=True)
    raw = pathlib.Path(tmp) / "out.txt"
    subprocess.run(["java", "-jar", str(jar), str(here / "samples.txt"), str(raw)], check=True)
    lines = raw.read_text(encoding="utf-8").splitlines()
    (here / "expected.txt").write_bytes(("\n".join(sorted(lines, key=lambda l: l.encode())) + "\n").encode())
print("wrote", here / "expected.txt")
