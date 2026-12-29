"""Zufällige Geländekacheln als Ressourcen: paket.py <anzahl>"""
import json, os, random, shutil, sys
n = int(sys.argv[1]); h = os.path.join(os.path.dirname(os.path.abspath(__file__)), "gen"); shutil.rmtree(h, ignore_errors=True)
os.makedirs(h + "/resources/g"); random.seed(1); Z = [chr(c) for c in range(35, 126) if c != 92]
for i in range(n): json.dump("".join(random.choices(Z, k=30000)), open("%s/resources/g/g%d.json" % (h, i), "w"))
open(h + "/resources/g.xml", "w").write("<resources>\n" + "".join('<jsonData id="g%d" filename="g/g%d.json"/>\n' % (i, i) for i in range(n)) + "</resources>\n")
m = ["import Toybox.Lang;", "module Paket {", "    const N = %d;" % n, "    function id(i as Number) as ResourceId? {", "        switch (i / 32) {"]
r = range((n + 31) // 32)
m += ["            case %d: return p%d(i);" % (k, k) for k in r] + ["        }", "        return null;", "    }"]
for k in r: m += ["    function p%d(i as Number) as ResourceId? {" % k, "        switch (i) {"] + ["            case %d: return Rez.JsonData.g%d;" % (i, i) for i in range(32 * k, min(n, 32 * k + 32))] + ["        }", "        return null;", "    }"]
open(h + "/Paket.mc", "w").write("\n".join(m + ["}", ""]))
