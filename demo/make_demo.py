#!/usr/bin/env python3
"""Build a demo library for Tesflix: invented titles, generated artwork and one short sample video.

Usage: python demo/make_demo.py [en|ru]     writes demo/site-<lang>/ (served by demo/serve.py)
Needs Pillow; ffmpeg (optional) for the sample video the player opens.
Nothing here comes from a real library: titles, descriptions and pictures are all made up.
"""
import hashlib, json, math, os, random, shutil, subprocess, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

LANG = (sys.argv[1] if len(sys.argv) > 1 else "en").lower()
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, f"site-{LANG}")
MEDIA = os.path.join(OUT, "media")
FONT = next((f for f in (r"C:\Windows\Fonts\segoeuib.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
                         "/Library/Fonts/Arial Bold.ttf") if os.path.exists(f)), None)

# (english, russian)
G = {"drama": ("Drama", "Драма"), "comedy": ("Comedy", "Комедия"), "scifi": ("Science Fiction", "Фантастика"),
     "thriller": ("Thriller", "Триллер"), "adventure": ("Adventure", "Приключения"), "mystery": ("Mystery", "Детектив"),
     "animation": ("Animation", "Мультфильм"), "family": ("Family", "Семейный")}
MOVIES = [
    ("Saltwater Static", "Солёный эфир", 2025, ["thriller", "mystery"], 112,
     "A night-shift radio host on a fishing island starts receiving calls from a boat that sank thirty years ago.",
     "Ведущая ночного эфира на рыбацком острове начинает получать звонки с судна, затонувшего тридцать лет назад."),
    ("The Orchard of Glass", "Стеклянный сад", 2024, ["drama", "family"], 104,
     "Three siblings return to their late mother's greenhouse farm and find it was never what it seemed.",
     "Трое взрослых детей возвращаются на тепличную ферму матери и узнают, что она всегда была не тем, чем казалась."),
    ("Midnight Cartographer", "Полуночный картограф", 2026, ["adventure", "mystery"], 121,
     "A mapmaker discovers that the streets on her maps appear in the city the morning after she draws them.",
     "Картограф замечает, что улицы, которые она рисует ночью, к утру появляются в городе."),
    ("Copper Horizon", "Медный горизонт", 2025, ["scifi", "adventure"], 133,
     "The crew of a mining rover on Mars must cross a canyon nobody has mapped to reach the last supply drop.",
     "Экипаж горного марсохода должен пересечь неизведанный каньон, чтобы добраться до последнего груза."),
    ("Pinewood Junction", "Сосновая развилка", 2023, ["comedy", "drama"], 98,
     "When the only train stops running, a tiny railway town reinvents itself as a destination.",
     "Когда отменяют единственный поезд, крошечный железнодорожный посёлок решает стать туристической меккой."),
    ("Tidecaller", "Зовущий прилив", 2026, ["adventure", "family"], 109,
     "A girl who can hear the sea sets out to find her grandfather's lost lighthouse.",
     "Девочка, которая слышит море, отправляется на поиски пропавшего маяка своего деда."),
    ("Paper Comets", "Бумажные кометы", 2024, ["animation", "family"], 92,
     "Origami creatures come to life on the night of a meteor shower.",
     "В ночь звездопада фигурки оригами оживают."),
    ("The Quiet Engine", "Тихий мотор", 2025, ["drama", "scifi"], 117,
     "An engineer builds the first silent car and learns how much of the world she can suddenly hear.",
     "Инженер создаёт первый бесшумный автомобиль и вдруг начинает слышать весь мир вокруг."),
    ("Lanterns Over Kessel", "Фонари над Кесселем", 2023, ["drama", "mystery"], 126,
     "A festival of floating lanterns hides a decades-old disappearance.",
     "Праздник небесных фонарей скрывает исчезновение, случившееся десятки лет назад."),
    ("Frostline", "Линия инея", 2026, ["thriller", "adventure"], 101,
     "Stranded at a polar weather station, two rivals have to trust each other to survive the storm.",
     "Застряв на полярной метеостанции, два соперника вынуждены довериться друг другу, чтобы пережить бурю."),
]
EPS = [("Pilot", "Пилот"), ("The Long Way Home", "Долгая дорога домой"), ("Static", "Помехи"), ("Low Tide", "Отлив"),
       ("Open Road", "Открытая дорога"), ("Cold Open", "Холодный старт"), ("The Ledger", "Гроссбух"),
       ("Night Shift", "Ночная смена"), ("Crosswinds", "Боковой ветер"), ("Homecoming", "Возвращение"),
       ("Blue Hour", "Синий час"), ("Finale", "Финал")]
SHOWS = [
    ("Ridgeback County", "Округ Риджбек", 2024, ["drama", "mystery"], 2, 6,
     "A new sheriff in a ranching county finds every family has a secret worth protecting.",
     "Новый шериф скотоводческого округа понимает, что каждой семье есть что скрывать."),
    ("The Velvet Ledger", "Бархатная книга", 2025, ["thriller", "drama"], 1, 8,
     "An accountant at a family bank notices one number that never adds up.",
     "Бухгалтер семейного банка замечает цифру, которая никак не сходится."),
    ("Orbital Postal Service", "Орбитальная почта", 2026, ["comedy", "scifi"], 2, 5,
     "The last mail carriers in low orbit deliver anything, to anyone, eventually.",
     "Последние почтальоны на низкой орбите доставят что угодно и кому угодно. Когда-нибудь."),
    ("Kitchen at Mile 9", "Кухня на девятой миле", 2023, ["comedy", "drama"], 3, 4,
     "A roadside diner, a stubborn chef and the truckers who keep coming back.",
     "Придорожная закусочная, упрямый шеф-повар и дальнобойщики, которые всегда возвращаются."),
    ("Fogbound", "В плену тумана", 2025, ["mystery", "thriller"], 1, 6,
     "A coastal town is cut off by a fog that refuses to lift.",
     "Прибрежный городок отрезан от мира туманом, который не рассеивается."),
    ("Starboard", "Правый борт", 2024, ["adventure", "drama"], 2, 6,
     "A sailing school crew attempts a crossing nobody thinks they can finish.",
     "Экипаж парусной школы решается на переход, в успех которого никто не верит."),
]
ru = LANG == "ru"
pick = lambda en, r: r if ru else en


def slug(rel):
    return rel.replace("/", "__").removesuffix(".mp4").replace(" ", "_")


def art(path, title, sub, seed, size=(640, 360), text=False):
    """Gradient, a few soft shapes and the title: an invented poster."""
    rnd = random.Random(int(hashlib.md5(seed.encode()).hexdigest(), 16))
    w, h = size
    hue = rnd.random()
    def col(dh, s, v):
        import colorsys
        r, g, b = colorsys.hsv_to_rgb((hue + dh) % 1, s, v)
        return int(r * 255), int(g * 255), int(b * 255)
    img = Image.new("RGB", size)
    top, bot = col(0, .55, .55), col(.12, .7, .12)
    px = img.load()
    for y in range(h):
        t = y / h
        c = tuple(int(top[i] * (1 - t) + bot[i] * t) for i in range(3))
        for x in range(w):
            px[x, y] = c
    layer = Image.new("RGBA", size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for _ in range(6):
        r = rnd.randint(h // 6, h // 2)
        x, y = rnd.randint(0, w), rnd.randint(0, h)
        d.ellipse([x - r, y - r, x + r, y + r], fill=col(rnd.uniform(-.1, .2), .6, .95) + (rnd.randint(40, 110),))
    horizon = int(h * rnd.uniform(.6, .78))
    d.polygon([(0, h)] + [(x, horizon - int(30 * math.sin(x / w * rnd.uniform(4, 9)) + rnd.randint(0, 25)))
                          for x in range(0, w + 40, 40)] + [(w, h)], fill=(8, 8, 14, 220))
    img = Image.alpha_composite(img.convert("RGBA"), layer.filter(ImageFilter.GaussianBlur(3))).convert("RGB")
    d = ImageDraw.Draw(img)
    if FONT and text:   # Tesflix prints the title itself; only the sample video carries text
        fs = 44 if len(title) < 18 else 34
        f, f2 = ImageFont.truetype(FONT, fs), ImageFont.truetype(FONT, 20)
        d.text((28, h - 42 - fs), title.upper(), font=f, fill=(255, 255, 255), stroke_width=2, stroke_fill=(0, 0, 0))
        if sub:
            d.text((30, h - 34), sub, font=f2, fill=(230, 230, 230), stroke_width=1, stroke_fill=(0, 0, 0))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, quality=86)


def main():
    if os.path.isdir(OUT):
        shutil.rmtree(OUT)
    lib, meta, cat = {"movies": [], "shows": []}, {}, {"built": 0, "shows": [], "movies": []}
    import re
    norm = lambda t: "".join(ch for ch in re.sub(r"\b(the|a|an)\b", "", t.lower().replace("&", "and")) if ch.isalnum())   # same as Tesflix normTitle
    for i, (en, r, y, g, rt, oen, oru) in enumerate(MOVIES):
        t = pick(en, r); rel = f"movies/{t}/{t}.mp4"
        art(os.path.join(MEDIA, "_assets", "thumbs", slug(rel) + ".jpg"), t, str(y), en)
        if i < 7:   # the car has most of them; the rest are only on the server (shown by Request)
            lib["movies"].append({"title": t, "path": rel, "sizeMB": 900 + i * 37,
                                  "thumb": f"_assets/thumbs/{slug(rel)}.jpg", "preview": "", "sub": ""})
        meta[f"movie:{norm(t)}"] = {"k": "movie", "g": [pick(*G[x]) for x in g], "y": y, "o": pick(oen, oru), "c": "12+" if ru else "PG-13", "r": rt}
        cat["movies"].append({"t": t, "f": f"movies/{t}/{t}.mkv", "sz": (3 + i) * 1_000_000_000})
    for si, (en, r, y, g, seasons, neps, oen, oru) in enumerate(SHOWS):
        t = pick(en, r); show = {"title": t, "seasons": []}; cshow = {"t": t, "y": y, "s": []}
        for sn in range(1, seasons + 1):
            season, cseason = {"number": sn, "episodes": []}, {"n": sn, "e": []}
            for e in range(1, neps + 1):
                et = pick(*EPS[(si * 3 + sn * 2 + e) % len(EPS)])
                rel = f"tv shows/{t}/Season {sn}/{t} - S{sn:02d}E{e:02d} - {et}.mp4"
                if si < 5 and not (sn == seasons and e > neps - 2):
                    art(os.path.join(MEDIA, "_assets", "thumbs", slug(rel) + ".jpg"), t,
                        f"S{sn}:E{e}  {et}", f"{en}{sn}{e}")
                    season["episodes"].append({"episode": e, "title": et, "path": rel, "sizeMB": 300 + e * 11,
                                               "thumb": f"_assets/thumbs/{slug(rel)}.jpg", "preview": "", "sub": ""})
                cseason["e"].append([e, et, rel.replace(".mp4", ".mkv"), 900_000_000, 2700])
            if season["episodes"]:
                show["seasons"].append(season)
            cshow["s"].append(cseason)
        if show["seasons"]:
            lib["shows"].append(show)
        meta[f"show:{norm(t)}"] = {"k": "show", "g": [pick(*G[x]) for x in g], "y": y, "o": pick(oen, oru), "c": "16+" if ru else "TV-14", "r": 45}
        cat["shows"].append(cshow)
    json.dump(lib, open(os.path.join(OUT, "library.json"), "w", encoding="utf-8"), ensure_ascii=False)
    json.dump(meta, open(os.path.join(OUT, "meta.json"), "w", encoding="utf-8"), ensure_ascii=False)
    json.dump(cat, open(os.path.join(OUT, "catalog.json"), "w", encoding="utf-8"), ensure_ascii=False)
    # one sample video, used for every title: a slow pan over a generated picture
    if shutil.which("ffmpeg"):
        src = os.path.join(OUT, "sample.jpg")
        art(src, pick("Tesflix demo", "Демо Tesflix"), pick("sample video", "пример видео"), "sample", (1280, 720), text=True)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-loop", "1", "-i", src, "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo",
                        "-t", "300", "-vf", "scale=1600:-2,zoompan=z='1.08':x='iw/2-(iw/zoom/2)+sin(on/90)*40':y='ih/2-(ih/zoom/2)':d=1:s=1280x720:fps=24",
                        "-c:v", "libx264", "-preset", "veryfast", "-crf", "30", "-g", "48", "-c:a", "aac", "-b:a", "32k",
                        "-shortest", "-movflags", "+faststart", os.path.join(OUT, "sample.mp4")], check=True)
        os.remove(src)
    print(f"demo library ({LANG}): {len(lib['movies'])} movies, {len(lib['shows'])} shows -> {OUT}")


main()
