#!/usr/bin/env python3
"""Runs Android's own FourKTwin.kt (with Matcher.tokens taken from Matcher.kt) on fourk.txt / channels.txt and
writes expected.txt, so check.yml can check that the Apple apps' FourKTwin.swift gives exactly the same (3.121).
Needs kotlinc (KOTLINC=/path/to/kotlinc) and java.
    python3 scripts/fourk-twin/make_expected.py
Run it after changing FourKTwin.kt, Matcher.tokens or the samples."""
import os, subprocess, tempfile, pathlib, re

root = pathlib.Path(__file__).resolve().parents[2]
src = root / "android/app/src/main/java/ca/sunny9781/courtside"
here = pathlib.Path(__file__).resolve().parent

m = (src / "Matcher.kt").read_text()
i = m.index("    fun tokens(text: String): List<String> {")
tokens = m[i:m.index("\n    }\n", i) + 7]
twin = (src / "FourKTwin.kt").read_text().replace("package ca.sunny9781.courtside", "")
main = """
object Matcher {
%s}

fun lines(p: String) = java.io.File(p).readLines().filter { it.isNotEmpty() }

fun main(args: Array<String>) {
    val fourK = lines(args[0])
    val channels = lines(args[1])
    for (f in fourK) {
        val twins = FourKTwin.twins(f, channels).map { channels[it] }
        println("$f [${FourKTwin.key(f)}] (${FourKTwin.family(f)}) => ${twins.joinToString(" | ")}")
    }
}
""" % tokens

kotlinc = os.environ.get("KOTLINC", "kotlinc")
with tempfile.TemporaryDirectory() as d:
    (pathlib.Path(d) / "Main.kt").write_text(twin + main)
    jar = pathlib.Path(d) / "t.jar"
    subprocess.run([kotlinc, str(pathlib.Path(d) / "Main.kt"), "-include-runtime", "-d", str(jar)], check=True)
    out = subprocess.run(["java", "-jar", str(jar), str(here / "fourk.txt"), str(here / "channels.txt")],
                         check=True, capture_output=True, text=True).stdout
(here / "expected.txt").write_text(out)
print(out)
