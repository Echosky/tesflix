#!/usr/bin/env python3
"""Make the Russian edition from the English files: UI text, local news cards, demo language.

Usage (from the repo root, on the rus branch): python i18n/ru.py
Every phrase must be found exactly as written, so a change in the English text shows up as an
error here instead of a half-translated page.
"""
import os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
T = {
"webapp/index.html": [
    ('<html lang="en">', '<html lang="ru">'),
    ('>Tesla Theater<', '>Tesflix<'),
    ('>Home<', '>Главная<'), ('>TV Shows<', '>Сериалы<'), ('>Movies<', '>Фильмы<'),
    ('title="Apps"', 'title="Приложения"'), ('>&#9638; Apps<', '>&#9638; Приложения<'),
    ('placeholder="Titles, episodes, genres..."', 'placeholder="Названия, серии, жанры..."'),
    ('>Next episode in <', '>Следующая серия через <'), ('>Play now<', '>Смотреть<'), ('>Cancel<', '>Отмена<'),
    ('>Could not load library.json<', '>Не удалось загрузить library.json<'),
    ("q += ` season ${season}`;", "q += ` сезон ${season}`;"),
    ("q += ' official trailer';", "q += ' официальный трейлер';"),
    ("return t === 'movies' ? 'Movies' : t === 'shows' ? 'TV Shows' : 'Movies & TV';",
     "return t === 'movies' ? 'Фильмы' : t === 'shows' ? 'Сериалы' : 'Фильмы и сериалы';"),
    ("+ 'h ' : ''}${i.runtime % 60}m`", "+ ' ч ' : ''}${i.runtime % 60} мин`"),
    ("`${i.seasons.length} ${i.seasons.length === 1 ? 'Season' : 'Seasons'}`", "`${seasonsWord(i.seasons.length)}`"),
    ("function metaLine(i) {", "function plural(n, one, few, many) { const a = n % 10, b = n % 100; return n + ' ' + (a === 1 && b !== 11 ? one : a >= 2 && a <= 4 && (b < 12 || b > 14) ? few : many); }\n"
     "function seasonsWord(n) { return plural(n, 'сезон', 'сезона', 'сезонов'); }\nfunction metaLine(i) {"),
    ("'MOVIE' : 'SERIES'", "'ФИЛЬМ' : 'СЕРИАЛ'"),
    ('onclick="setGenre(null)">All genres</button>', 'onclick="setGenre(null)">Все жанры</button>'),
    ("${isMovie ? 'Play' : 'Episodes'}", "${isMovie ? 'Смотреть' : 'Серии'}"),
    ("          Trailer\n", "          Трейлер\n"),
    ('Nothing in ${VIEW.genre} yet.', 'В жанре «${VIEW.genre}» пока ничего нет.'),
    ('<div class="row-title">Continue Watching</div>', '<div class="row-title">Продолжить просмотр</div>'),
    (">SERIES<", ">СЕРИАЛ<"),
    ("rowHtml('More', untagged)", "rowHtml('Другое', untagged)"),
    ("rowHtml('Movies', allTitles('movies'))", "rowHtml('Фильмы', allTitles('movies'))"),
    ("rowHtml('TV Shows', allTitles('shows'))", "rowHtml('Сериалы', allTitles('shows'))"),
    ('<div class="row-title">All ${typeLabel(VIEW.type)} A&ndash;Z</div>', '<div class="row-title">${typeLabel(VIEW.type)} от А до Я</div>'),
    ("${show.seasons.length} ${show.seasons.length===1?'Season':'Seasons'}", "${seasonsWord(show.seasons.length)}"),
    ("<span>${totalEps} Episodes</span>", "<span>${plural(totalEps, 'серия', 'серии', 'серий')}</span>"),
    ("'Season '+s.number : 'Episodes'", "'Сезон '+s.number : 'Серии'"),
    ('Episode ${ep.episode} &bull;', 'Серия ${ep.episode} &bull;'),
    ('results for "${txt(q)}"', 'найдено по запросу «${txt(q)}»'),
    ("label: 'English'", "label: 'Английские'"),
],
"webapp/player.js": [
    ("$('.tp-t2').textContent = `“${cur.ep.title}”`", "$('.tp-t2').textContent = `«${cur.ep.title}»`"),
    ("<span>Speed (1x)</span>", "<span>Скорость (1x)</span>"),
    ("<span>Episodes</span>", "<span>Серии</span>"),
    ("<span>Audio &amp; Subtitles</span>", "<span>Аудио и субтитры</span>"),
    ("<span>Next Episode</span>", "<span>Следующая серия</span>"),
    ("`Speed (${V.playbackRate}x)`", "`Скорость (${V.playbackRate}x)`"),
    ("$('.tp-t1').textContent = `S${cur.season.number}:E${cur.ep.episode}  ${cur.show.title}`",
     "$('.tp-t1').textContent = `${cur.show.title} · Сезон ${cur.season.number}, серия ${cur.ep.episode}`"),
    ("openSheet('Playback speed'", "openSheet('Скорость воспроизведения'"),
    ("' (normal)'", "' (обычная)'"),
    ("openSheet('Audio & Subtitles'", "openSheet('Аудио и субтитры'"),
    ('<div class="tp-grp">Audio</div><button class="tp-opt on">English</button>', '<div class="tp-grp">Аудио</div><button class="tp-opt on">Оригинал</button>'),
    ('<div class="tp-grp">Subtitles</div>', '<div class="tp-grp">Субтитры</div>'),
    ('data-s="off">Off</button>', 'data-s="off">Выкл.</button>'),
    ('data-s="on">English</button>', 'data-s="on">Английские</button>'),
    ("No subtitles for this one", "Для этого видео субтитров нет"),
    ("}\">Season ${x.number}</button>", "}\">Сезон ${x.number}</button>"),
    ("'Now playing'", "'Сейчас идёт'"),
    ('aria-label="Close"', 'aria-label="Закрыть"'), ('aria-label="Back 10 seconds"', 'aria-label="Назад на 10 секунд"'),
    ('aria-label="Play or pause"', 'aria-label="Пуск или пауза"'), ('aria-label="Forward 10 seconds"', 'aria-label="Вперёд на 10 секунд"'),
],
"webapp/request.js": [
    ("`${(s / 3600).toFixed(1)} h` : `${Math.max(1, Math.round(s / 60))} min`", "`${(s / 3600).toFixed(1).replace('.', ',')} ч` : `${Math.max(1, Math.round(s / 60))} мин`"),
    ("(today ? 'today ' :", "(today ? 'сегодня ' :"),
    (">+ Request<", ">+ Запросить<"),
    ('<span class="rq-title">Request</span>', '<span class="rq-title">Запрос</span>'),
    ('data-t="library">Library</button>', 'data-t="library">Библиотека</button>'),
    ('data-t="queue">Queue</button>', 'data-t="queue">Очередь</button>'),
    ("> Download over phone data<", "> Загружать через мобильный интернет<"),
    (">Request · within 24 h<", ">Запросить · в течение 24 ч<"),
    (">Urgent · start now<", ">Срочно · начать сейчас<"),
    ("'Could not load the library list.'", "'Не удалось загрузить список библиотеки.'"),
    ("Loading the tower\\'s library…", "Загружаем библиотеку сервера…"),
    ('data-kind="shows">TV Shows</button>', 'data-kind="shows">Сериалы</button>'),
    ('data-kind="movies">Movies</button>', 'data-kind="movies">Фильмы</button>'),
    ("${s.s.length} season${s.s.length > 1 ? 's' : ''} · ${all.length} ep</small>", "сезонов: ${s.s.length} · серий: ${all.length}</small>"),
    ("${inCar === all.length ? 'In car' : `${inCar}/${all.length} in car`}", "${inCar === all.length ? 'В машине' : `${inCar}/${all.length} в машине`}"),
    ("${se.n === 0 ? 'Specials' : `Season ${se.n}`}<small>${se.e.length} ep ·", "${se.n === 0 ? 'Спецвыпуски' : `Сезон ${se.n}`}<small>серий: ${se.e.length} ·"),
    ("${sc === se.e.length ? 'In car' : `${sc}/${se.e.length} in car`}", "${sc === se.e.length ? 'В машине' : `${sc}/${se.e.length} в машине`}"),
    ("'Episode ' + e[0]", "'Серия ' + e[0]"),
    ("'<span class=\"rq-badge car\">In car</span>'", "'<span class=\"rq-badge car\">В машине</span>'"),
    ("GB source</small>", "ГБ исходник</small>"),
    ('Nothing matches "${esc(query)}".', 'По запросу «${esc(query)}» ничего не найдено.'),
    ("Showing the first matches. Search to narrow it down.", "Показаны первые совпадения. Уточните поиск."),
    ("`<b>${picks.length} picked</b> · ${eps} file${eps > 1 ? 's' : ''}${secs ? ` · ~${hrs(secs)} of video` : ''}<br><small style=\"color:var(--text-dim)\">Queued in the order you ticked them</small>`",
     "`<b>Выбрано: ${picks.length}</b> · файлов: ${eps}${secs ? ` · ~${hrs(secs)} видео` : ''}<br><small style=\"color:var(--text-dim)\">Очередь идёт в том порядке, в котором вы отмечали</small>`"),
    ("`${s.t} (whole series)`", "`${s.t} (весь сериал)`"),
    ("${b === '0' ? 'Specials' : 'Season ' + b}", "${b === '0' ? 'Спецвыпуски' : 'Сезон ' + b}"),
    ("'Request failed'", "'Запрос не удался'"),
    ("toast('Already in the car')", "toast('Уже в машине')"),
    ('placeholder="Search the tower\'s library"', 'placeholder="Поиск по библиотеке сервера"'),
    ("state = 'In the car ✓'", "state = 'В машине ✓'"),
    ("`${ok} urgent request${ok > 1 ? 's' : ''} sent. The tower starts right away.` : `${ok} request${ok > 1 ? 's' : ''} queued.`",
     "`Срочных запросов отправлено: ${ok}. Сервер начинает сразу.` : `Запросов в очереди: ${ok}.`"),
    ("Checking the queue…", "Проверяем очередь…"),
    ("'Waiting to reach the tower'", "'Ждёт связи с сервером'"),
    ("`Not accepted by the tower: ${x.err?.msg || 'unknown error'}`", "`Сервер не принял запрос: ${x.err?.msg || 'неизвестная ошибка'}`"),
    ("'Copying to the car…' : st.phone && !cellOK ? 'Ready. Waiting for Wi-Fi to copy' : 'Ready, copying soon'",
     "'Копируем в машину…' : st.phone && !cellOK ? 'Готово. Ждём Wi-Fi для копирования' : 'Готово, скоро скопируем'"),
    ("`Converting · ${del + rdy} of ${n} done`", "`Конвертируем · готово ${del + rdy} из ${n}`"),
    ("`Next in line · ${del + rdy} of ${n} done` : `Waiting for the daily batch${", "`Следующий в очереди · готово ${del + rdy} из ${n}` : `Ждёт ежедневной пачки${"),
    ("'Starting…'", "'Запускаем…'"),
    ("` · ${fail} failed`", "` · с ошибкой: ${fail}`"),
    (">Use phone data</button>", ">Через мобильный интернет</button>"),
    ("'Make regular' : 'Make urgent'", "'Сделать обычным' : 'Сделать срочным'"),
    ('data-a="cancel" data-id="${it.id}">Cancel</button>', 'data-a="cancel" data-id="${it.id}">Отменить</button>'),
    ("<b>The tower isn\\'t reachable right now.</b> New requests wait in the router and are sent automatically when the car has internet. ",
     "<b>Сервер сейчас недоступен.</b> Новые запросы ждут в роутере и отправятся сами, когда в машине появится интернет. "),
    ("'The tower\\'s GPUs are converting your requests now.'", "'Видеокарты сервера сейчас конвертируют ваши запросы.'"),
    ("'The tower is busy with another GPU job. Urgent requests take the GPUs straight away; regular ones go in one daily batch.'",
     "'Видеокарты сервера заняты другой задачей. Срочные запросы забирают их сразу, обычные идут одной ежедневной пачкой.'"),
    ("'The tower\\'s GPUs are idle.'", "'Видеокарты сервера свободны.'"),
    ("' Finished files copy to the car over Wi-Fi, not your phone, unless you allow it.'",
     "' Готовые файлы копируются в машину по Wi-Fi, а не через телефон, если вы не разрешили иное.'"),
    ("<h3>Urgent</h3>", "<h3>Срочные</h3>"), ("'<div class=\"rq-empty\">Nothing urgent.</div>'", "'<div class=\"rq-empty\">Срочных нет.</div>'"),
    ("<h3>Regular · within 24 hours</h3>", "<h3>Обычные · в течение 24 часов</h3>"),
    ("'<div class=\"rq-empty\">Nothing waiting.</div>'", "'<div class=\"rq-empty\">Ничего не ждёт.</div>'"),
    ("confirm('Cancel this request?')", "confirm('Отменить этот запрос?')"),
    ("toast(r.msg || 'Failed')", "toast(r.msg || 'Ошибка')"),
    ("toast('The router did not answer')", "toast('Роутер не ответил')"),
],
"webapp/home.html": [
    ('<html><head>', '<html lang="ru"><head>'),
    ('>Tesla Home<', '>Tesla: главная<'),
    ("now.toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit' })", "now.toLocaleTimeString('ru-RU', { hour: '2-digit', minute: '2-digit' })"),
    ("now.toLocaleDateString('en-US', { weekday: 'long', month: 'short', day: 'numeric' })", "now.toLocaleDateString('ru-RU', { weekday: 'long', month: 'long', day: 'numeric' })"), ('>Settings<', '>Настройки<'), ('>Apps<', '>Приложения<'), ('>General<', '>Общие<'),
    ('>Available<', '>Доступные<'), ('>Tap + to put an app on the home screen.<', '>Нажмите +, чтобы добавить приложение на главный экран.<'),
    ('>Add your own link<', '>Своя ссылка<'), ('placeholder="Name"', 'placeholder="Название"'), ('>Add link<', '>Добавить<'),
    ('>Home screen<', '>Главный экран<'), ('>Drag &#8801; to reorder. Tap &minus; to remove.<', '>Перетащите &#8801;, чтобы изменить порядок. Нажмите &minus;, чтобы убрать.<'),
    ('>Reset to default<', '>Сбросить<'),
    ('>Tesla software updates<', '>Обновления ПО Tesla<'),
    ("Updates can be several GB and download over your phone's data while the car is on this router. Off blocks Tesla's update servers.",
     "Обновления весят несколько ГБ и скачиваются через мобильный интернет телефона, пока машина подключена к этому роутеру. «Выкл.» блокирует серверы обновлений Tesla."),
    ('>Tesflix intro<', '>Заставка Tesflix<'), ('>Play the animated intro when Tesflix opens.<', '>Показывать анимированную заставку при запуске Tesflix.<'),
    ("sub: 'Full media library'", "sub: 'Вся медиатека'"), ("sub: 'Tesla-optimized library'", "sub: 'Библиотека для Tesla'"),
    ("tag: 'Local Streaming'", "tag: 'Локальный стриминг'"),
    ("sub: 'Drive assistant'", "sub: 'Помощник в дороге'"), ("tag: 'Drive Assistant'", "tag: 'Помощник в дороге'"),
    ("SITE.copilotName || 'Copilot'", "SITE.copilotName || 'Помощник'"),
    ("sub: 'Saved articles, read aloud'", "sub: 'Сохранённые статьи вслух'"),
    ('>&#9679; LIVE<', '>&#9679; ЭФИР<'),
    ('>No apps on the home screen. Open settings (top right) to add some.<', '>На главном экране нет приложений. Добавьте их в настройках (справа вверху).<'),
    ('title="Delete link"', 'title="Удалить ссылку"'),
    ('>Nothing here yet<', '>Пока пусто<'), ('>Every app is on the home screen<', '>Все приложения уже на главном экране<'),
    ("'That does not look like a web address.'", "'Это не похоже на веб-адрес.'"),
    ("'Only http and https links work.'", "'Работают только ссылки http и https.'"),
    ("'Checking router...'", "'Проверяем роутер...'"),
    ("'Only available when connected to the car router.'", "'Доступно только при подключении к роутеру в машине.'"),
    ("`Allowed. ${d.domains} update servers are reachable.`", "`Разрешено. Серверов обновлений доступно: ${d.domains}.`"),
    ("`Blocked. ${d.domains} update servers are blocked.`", "`Заблокировано. Серверов обновлений заблокировано: ${d.domains}.`"),
    ("'Still learning which servers Tesla uses. Nothing is blocked yet.'", "'Роутер ещё изучает, какие серверы использует Tesla. Пока ничего не заблокировано.'"),
    ("'Saving...'", "'Сохраняем...'"), ("'Could not reach the router. Try again.'", "'Роутер не отвечает. Попробуйте ещё раз.'"),
    ("'Loading stream...'", "'Загружаем трансляцию...'"), ("'No internet: '", "'Нет интернета: '"),
    ("'This browser cannot play live HLS.'", "'Этот браузер не умеет воспроизводить HLS.'"),
    ("'Network hiccup, retrying...'", "'Сбой сети, пробуем снова...'"), ("'Stream error: '", "'Ошибка трансляции: '"),
    # Chrome button (address box and favorites) and GO FULLSCREEN
    ('>GO FULLSCREEN<', '>НА ВЕСЬ ЭКРАН<'),
    ('aria-label="Browser: address and favorites"', 'aria-label="Браузер: адрес и избранное"'),
    ('placeholder="Search or type a web address"', 'placeholder="Поиск или веб-адрес"'), ('>Go<', '>Открыть<'),
    ('aria-label="Add to favorites" title="Add to favorites"', 'aria-label="В избранное" title="В избранное"'),
    ('>Drag a favorite up or down to move it &middot; swipe left to remove<',
     '>Перетащите вверх или вниз, чтобы переместить &middot; смахните влево, чтобы удалить<'),
    ("'Drag a favorite up or down to move it \\u00b7 swipe left to remove'",
     "'Перетащите вверх или вниз, чтобы переместить \\u00b7 смахните влево, чтобы удалить'"),
    ('>Favorites<', '>Избранное<'), ('">Remove</button>', '">Удалить</button>'),
    ('No favorites yet: type an address above and tap +.', 'Избранного пока нет: введите адрес выше и нажмите +.'),
    ('`Removed ${f.name}.`', '`Удалено: ${f.name}.`'), ('`Added ${name}.`', '`Добавлено: ${name}.`'),
    ("'Type a web address first, then tap +.'", "'Сначала введите веб-адрес, затем нажмите +.'"),
    ("'Type a web address (like example.com), not a search.'", "'Введите веб-адрес (например, example.com), а не поисковый запрос.'"),
    ("'Already in your favorites.'", "'Уже в избранном.'"),
],
}

# Local news: the Bloomberg live streams become Russian news sites (cards open the site).
NEWS_EN = re.compile(r"  \{ id: 'bbg-us'.*?\n(?=  \{ id: 'copilot')", re.S)
NEWS_RU = """  { id: 'rbc', name: 'РБК', sub: 'Новости, бизнес, экономика', href: 'https://www.rbc.ru/', newTab: true,
    accent: '#00a19a', hero: { bg: 'linear-gradient(135deg,#003c3a,#00a19a)', text: 'РБК', color: '#fff', tag: 'Новости' },
    icon: { text: 'РБК', bg: '#00a19a' } },
  { id: 'interfax', name: 'Интерфакс', sub: 'Лента новостей', href: 'https://www.interfax.ru/', newTab: true,
    accent: '#d0021b', hero: { bg: 'linear-gradient(135deg,#2b0a0e,#7a0c17)', text: 'ИНТЕРФАКС', color: '#fff', size: 26, tag: 'Лента новостей' },
    icon: { text: 'ИФ', bg: '#d0021b' } },
  { id: 'kommersant', name: 'Коммерсантъ', sub: 'Деловая газета', href: 'https://www.kommersant.ru/', newTab: true,
    accent: '#c8a464', hero: { bg: 'linear-gradient(135deg,#1a1a1a,#3a3226)', text: 'КОММЕРСАНТЪ', color: '#e8d3a8', size: 24, tag: 'Деловая пресса' },
    icon: { text: 'Ъ', bg: '#1a1a1a', color: '#e8d3a8' } },
"""


def main():
    bad = 0
    for rel, pairs in T.items():
        p = os.path.join(ROOT, rel); s = open(p, encoding="utf-8").read()
        for a, b in pairs:
            if a not in s:
                print(f"{rel}: not found: {a[:90]!r}"); bad += 1; continue
            s = s.replace(a, b)
        if rel == "webapp/home.html":
            s, n = NEWS_EN.subn(NEWS_RU, s)
            if n != 1: print("home.html: Bloomberg cards not found"); bad += 1
            s = s.replace("'bbg-us', 'bbg-phx'", "'rbc', 'interfax', 'kommersant'")
        open(p, "w", encoding="utf-8", newline="\n").write(s)
    sys.exit(1 if bad else 0)


main()
