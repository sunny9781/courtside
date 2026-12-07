#!/usr/bin/env python3
"""Runs Android's own grouping code on the sample names and writes what it gives, so check.yml can check that the
Apple apps give exactly the same (3.34, 3.35):
  expected.txt      EPG folders for samples.txt (Categories in Matcher.kt, CategoryGrouping in Guide.kt)
  vod-expected.txt  Movies folders for vod-samples.txt (VodGrouping.kt, SortingDictionary.kt, labels from Vod.kt)
  Shared/vod-world.json  every country and language name in English from Java's locale data (Android reads them from
                    the phone; the Apple apps read this file), and Shared/sorting.json = Android's assets/sorting.json.
Needs kotlinc (KOTLINC=/path/to/kotlinc), java and the org.json jar (ORGJSON=/path/to/json.jar).
    python3 scripts/grouping/make_expected.py
Run it after changing any of those Android files, the dictionary, or the samples."""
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
v = (src / "Vod.kt").read_text()
vodModels = v[v.index("enum class VodKind"):v.index("/** A film or a show, as listed")]
vg = (src / "VodGrouping.kt").read_text().replace("package ca.sunny9781.courtside", "")
sd = (src / "SortingDictionary.kt").read_text().replace("package ca.sunny9781.courtside", "").replace("import android.content.Context", "")
i = sd.index("    fun load(context: Context)")
sd = sd[:i] + sd[sd.index("    fun fromJson", i):]
sd = "\n".join(l for l in sd.splitlines() if not l.startswith("import "))
# Android's `world` is private: the harness reads it through reflection.
main = r'''
internal val NonWord = Regex("[^\\p{L}\\p{N}]+")
data class ChannelCategory(val id: String, val name: String)
fun dump(nodes: List<CategoryGrouping.Node>, path: String, out: MutableList<String>) {
    for (n in nodes) {
        if (n.isGroup) dump(n.children, if (path.isEmpty()) n.name else path + " > " + n.name, out)
        else out.add(path + " :: " + n.name + " [" + n.categories[0].id + "]")
    }
}
fun vdump(rows: List<VodGrouping.Row>, path: String, out: MutableList<String>) {
    for (r in rows) when (r) {
        is VodGrouping.Row.Folder -> vdump(r.rows, if (path.isEmpty()) r.name else path + " > " + r.name, out)
        is VodGrouping.Row.Cat -> out.add(path + " :: " + r.cat.label + " [" + r.cat.id + "]")
    }
}
fun main(args: Array<String>) {
    val names = java.io.File(args[0]).readLines().filter { it.isNotBlank() }
    val out = mutableListOf<String>()
    dump(CategoryGrouping.build(names.mapIndexed { i, n -> ChannelCategory("c" + i, n) }), "", out)
    val w = java.io.PrintStream(java.io.FileOutputStream(args[1]), true, "UTF-8")
    out.forEach { w.println(it) }
    SortingDictionary.fromJson(org.json.JSONObject(java.io.File(args[2]).readText()))
    val vnames = java.io.File(args[3]).readLines().filter { it.isNotBlank() }
    val cats = vnames.mapIndexed { i, n -> VodCategory("v" + i, n, VodKind.MOVIE) }
    val favs = cats.filter { VodGrouping.isNewReleases(it.name) }.map { it.key }.toSet()
    val res = VodGrouping.build(VodKind.MOVIE, cats, favs)
    val vout = mutableListOf<String>()
    res.top.forEach { vout.add("Favourites :: " + it.label + " [" + it.id + "]") }
    vdump(res.rows, "", vout)
    val vw = java.io.PrintStream(java.io.FileOutputStream(args[4]), true, "UTF-8")
    vout.forEach { vw.println(it) }
    val f = VodGrouping::class.java.getDeclaredField("world\$delegate"); f.isAccessible = true
    @Suppress("UNCHECKED_CAST")
    val world = (f.get(VodGrouping) as Lazy<Map<String, String>>).value
    java.io.File(args[5]).writeText(org.json.JSONObject(java.util.TreeMap(world) as Map<*, *>).toString())
}
'''
with tempfile.TemporaryDirectory() as tmp:
    kt = pathlib.Path(tmp) / "Harness.kt"
    kt.write_text("import org.json.JSONObject\nimport java.text.Normalizer\n" + cat.replace("package ca.sunny9781.courtside", "") + grp + natural + vodModels + vg + sd + main)
    jar = pathlib.Path(tmp) / "h.jar"
    orgjson = os.environ.get("ORGJSON", "json.jar")
    subprocess.run([os.environ.get("KOTLINC", "kotlinc"), str(kt), "-cp", orgjson, "-include-runtime", "-d", str(jar)], check=True)
    raw = pathlib.Path(tmp) / "out.txt"
    vraw = pathlib.Path(tmp) / "vout.txt"
    sorting = root / "android/app/src/main/assets/sorting.json"
    world = root / "Shared/vod-world.json"
    subprocess.run(["java", "-cp", f"{jar}:{orgjson}", "HarnessKt", str(here / "samples.txt"), str(raw), str(sorting),
                    str(here / "vod-samples.txt"), str(vraw), str(world)], check=True)
    (root / "Shared/sorting.json").write_bytes(sorting.read_bytes())
    for src_file, dest in [(raw, "expected.txt"), (vraw, "vod-expected.txt")]:
        lines = src_file.read_text(encoding="utf-8").splitlines()
        (here / dest).write_bytes(("\n".join(sorted(lines, key=lambda l: l.encode())) + "\n").encode())
print("wrote expected.txt, vod-expected.txt, Shared/vod-world.json, Shared/sorting.json")
