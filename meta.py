#!/usr/bin/env python3
"""Build webapp/meta.json (genres, year, overview, rating) from Radarr + Sonarr on the tower.

Reads the *arr SQLite databases read-only over ssh, so no API keys are needed.
Keys are normalised titles; the web app matches them against folder names.
Usage: python meta.py            (writes webapp/meta.json next to this script)
"""
import json, re, subprocess, sys, os

HERE = os.path.dirname(os.path.abspath(__file__))
CONF = {}
for line in open(os.path.join(HERE, "tesflix.conf"), encoding="utf-8"):
    m = re.match(r"\s*([A-Z_]+)=(.*)$", line)
    if m:
        CONF[m.group(1)] = re.sub(r"\s+#.*$", "", m.group(2)).strip().strip("'\"")
TOWER = CONF["TOWER_SSH"]
RADARR = CONF["RADARR_DB"]
SONARR = CONF["SONARR_DB"]
OUT = os.path.join(HERE, "webapp", "meta.json")
PC_MEDIA = re.sub(r"^/([a-z])/", r"\1:/", CONF["PC_MEDIA"])
HAVE = os.path.join(PC_MEDIA, "_state", "have.txt")   # everything converted for the SSD
ROUTER = CONF.get("ROUTER_SSH", "router")

Q_MOVIES = ("select mm.Title t, mm.OriginalTitle ot, mm.Year y, mm.Genres g, mm.Overview o, "
            "mm.Certification c, mm.Runtime r, mm.YouTubeTrailerId yt "
            "from Movies m join MovieMetadata mm on mm.Id = m.MovieMetadataId")
Q_SHOWS = "select Title t, Year y, Genres g, Overview o, Certification c, Runtime r from Series"


def query(db, sql):
    out = subprocess.run(["ssh", "-n", TOWER, f"sqlite3 -readonly -json '{db}' \"{sql}\""],
                         capture_output=True, text=True, encoding="utf-8")
    if out.returncode != 0:
        sys.exit(f"query failed on {db}: {out.stderr.strip()}")
    return json.loads(out.stdout or "[]")


def norm(title):
    """'Matchbox - The Movie' and 'Matchbox the Movie' -> 'matchboxmovie'."""
    t = title.lower().replace("&", "and")
    t = re.sub(r"\b(the|a|an)\b", "", t)
    return re.sub(r"[\W_]", "", t)   # letters and digits in any script, like normTitle in index.html


def split_year(title):
    m = re.match(r"^(.*?)\s*\((\d{4})\)\s*$", title)
    return (m.group(1), int(m.group(2))) if m else (title, None)


def entry(row, kind):
    e = {"k": kind, "g": json.loads(row.get("g") or "[]"), "y": row.get("y") or None}
    o = (row.get("o") or "").strip()
    if o:
        e["o"] = o if len(o) <= 320 else o[:317].rsplit(" ", 1)[0] + "…"
    if row.get("c"):
        e["c"] = row["c"]
    if row.get("r"):
        e["r"] = row["r"]
    if row.get("yt"):
        e["yt"] = row["yt"]
    return e


def wanted_titles():
    """(kind, normalised title) for everything on, or headed to, the SSD, so meta.json stays small
    for the car's browser. Sources: have.txt, local library.json, the router's library.json."""
    rels = []
    if os.path.exists(HAVE):
        rels += open(HAVE, encoding="utf-8").read().splitlines()
    libs = []
    try:
        libs.append(json.load(open(os.path.join(HERE, "webapp", "library.json"), encoding="utf-8")))
    except (OSError, ValueError):
        pass
    r = subprocess.run(["ssh", "-n", "-o", "ConnectTimeout=5", ROUTER, "cat /www/tesla/library.json"],
                       capture_output=True, text=True, encoding="utf-8")
    if r.returncode == 0:
        try:
            libs.append(json.loads(r.stdout))
        except ValueError:
            pass
    for lib in libs:
        rels += [m["path"] for m in lib.get("movies", [])]
        rels += ["tv shows/" + s["title"] + "/x" for s in lib.get("shows", [])]
    out = set()
    for rel in rels:
        parts = rel.split("/")
        if len(parts) > 2 and parts[0] in ("movies", "tv shows"):
            out.add(("movie" if parts[0] == "movies" else "show", norm(split_year(parts[1])[0])))
    return out


def main():
    meta = {}
    for kind, db, sql in (("movie", RADARR, Q_MOVIES), ("show", SONARR, Q_SHOWS)):
        for row in query(db, sql):
            e = entry(row, kind)
            names = {row["t"]}
            if row.get("ot"):
                names.add(row["ot"])
            for name in names:
                base, yr = split_year(name)
                yr = yr or e["y"]
                # "name|year" is exact; bare "name" is the fallback (first one wins)
                if yr:
                    meta.setdefault(f"{kind}:{norm(base)}|{yr}", e)
                meta.setdefault(f"{kind}:{norm(base)}", e)
    want = wanted_titles()
    if want:
        meta = {k: v for k, v in meta.items()
                if (k.split(":", 1)[0], k.split(":", 1)[1].split("|")[0]) in want}
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(meta, f, ensure_ascii=False, separators=(",", ":"))
    print(f"meta.json: {len(meta)} keys for {len(want)} titles on the SSD, {os.path.getsize(OUT) // 1024} KB")


if __name__ == "__main__":
    main()
