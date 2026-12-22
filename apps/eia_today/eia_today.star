"""
EIA Today in Energy for Tronbyt/Tidbyt
======================================

Shows the latest "Today in Energy" article from the U.S. Energy
Information Administration (https://www.eia.gov/todayinenergy/), read
from its RSS feed (https://www.eia.gov/rss/todayinenergy.xml).

Per post the display shows:
  - a header line: lightning-bolt mark + "EIA" on the left, the publish
    date on the right ("TODAY" when the post is from today)
  - the headline, wrapped and scrolling vertically (default layout)
  - the article summary (first paragraph from the feed) after it,
    optionally cut to the first sentence or left off entirely

Layouts:
  - "Card": header + vertically scrolling headline and summary (default)
  - "Ticker": header, headline as a horizontal marquee in a larger
    font, summary as a second marquee underneath
  - "Full screen": no header, the whole panel scrolls the text

Post: "Latest" always shows the newest article; "Rotate through recent"
steps through the whole feed (about the last ten posts), one per render.

The feed is cached for 30 minutes; EIA publishes one post per weekday
morning. No API key needed.
"""

load("cache.star", "cache")
load("http.star", "http")
load("render.star", "render")
load("schema.star", "schema")
load("time.star", "time")

FEED_URL = "https://www.eia.gov/rss/todayinenergy.xml"
FEED_TTL = 1800  # 30 min; one post per weekday
ROTATE_KEY_TTL = 86400
USER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) tronbyt-eia-today/1.0"

DEFAULT_ACCENT = "#1f8ac9"  # EIA blue
DEFAULT_TZ = "America/Chicago"
TEXT_COLOR = "#ffffff"
SUMMARY_COLOR = "#9a9a9a"
RULE_COLOR = "#3c3c3c"
PAUSE_MS = 1200  # hold before a horizontal marquee starts scrolling
SUMMARY_MAX = 600  # characters of summary kept in "Full" mode

MONTHS = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]

# 4x7 lightning bolt, "#" = accent.
BOLT = [
    "..##",
    ".##.",
    "####",
    "..#.",
    ".#..",
    ".#..",
    "#...",
]
BOLT_W = 4

DEMO_POST = {
    "title": "Sample headline: U.S. electricity demand grows as data centers expand",
    "summary": "This is demo text standing in for the first paragraph of an EIA Today in Energy article. Turn Demo Mode off to read the live feed.",
    "link": "https://www.eia.gov/todayinenergy/",
    "y": 2026,
    "m": 12,
    "d": 22,
    "label": "DEMO",
}

# ---------------------------------------------------------------------------
# Text helpers (plain string ops only, so they can be checked outside pixlet)
# ---------------------------------------------------------------------------

def chars(s):
    return s.codepoints()

ENTITIES = [
    ("&amp;", "&"),
    ("&lt;", "<"),
    ("&gt;", ">"),
    ("&quot;", "\""),
    ("&apos;", "'"),
    ("&#39;", "'"),
    ("&#34;", "\""),
    ("&#x27;", "'"),
    ("&#x22;", "\""),
    ("&nbsp;", " "),
    ("&#160;", " "),
    ("&#8217;", "'"),
    ("&#8216;", "'"),
    ("&#x2019;", "'"),
    ("&#x2018;", "'"),
    ("&rsquo;", "'"),
    ("&lsquo;", "'"),
    ("&#8220;", "\""),
    ("&#8221;", "\""),
    ("&#x201c;", "\""),
    ("&#x201d;", "\""),
    ("&ldquo;", "\""),
    ("&rdquo;", "\""),
    ("&#8211;", "-"),
    ("&#8212;", " - "),
    ("&ndash;", "-"),
    ("&mdash;", " - "),
    ("&#8230;", "..."),
    ("&hellip;", "..."),
    ("&#176;", " deg"),
    ("&deg;", " deg"),
]

# Typographic characters folded to ASCII the pixel fonts can draw.
FOLD = [
    ("\u2018", "'"),
    ("\u2019", "'"),
    ("\u201a", "'"),
    ("\u201c", "\""),
    ("\u201d", "\""),
    ("\u201e", "\""),
    ("\u2013", "-"),
    ("\u2014", " - "),
    ("\u2026", "..."),
    ("\u00a0", " "),
    ("\u00ab", "\""),
    ("\u00bb", "\""),
    ("\u2022", "-"),
    ("\u00b0", " deg"),
    ("\u00e9", "e"),
    ("\u00e8", "e"),
    ("\u00ea", "e"),
    ("\u00e1", "a"),
    ("\u00e0", "a"),
    ("\u00e4", "a"),
    ("\u00f6", "o"),
    ("\u00f3", "o"),
    ("\u00fc", "u"),
    ("\u00fa", "u"),
    ("\u00ed", "i"),
    ("\u00f1", "n"),
    ("\u00e7", "c"),
    ("\u00c9", "E"),
]

def unescape(s):
    for a, b in ENTITIES:
        s = s.replace(a, b)

    # Drop any numeric entity we did not map, e.g. "&#8203;".
    for _ in range(50):
        i = s.find("&#")
        if i < 0:
            break
        j = s.find(";", i)
        if j < 0 or j - i > 9:
            break
        s = s[:i] + s[j + 1:]
    return s

def strip_cdata(s):
    s = s.strip()
    if s.startswith("<![CDATA[") and s.endswith("]]>"):
        return s[9:-3]
    return s.replace("<![CDATA[", "").replace("]]>", "")

def strip_tags(s):
    out = ""
    rest = s
    for _ in range(400):
        i = rest.find("<")
        if i < 0:
            out += rest
            break
        out += rest[:i]
        j = rest.find(">", i)
        if j < 0:
            break
        # Block-level tags become a space so words don't run together.
        tag = rest[i + 1:j].lower()
        if tag.startswith("p") or tag.startswith("br") or tag.startswith("/p") or tag.startswith("div") or tag.startswith("li"):
            out += " "
        rest = rest[j + 1:]
    return out

def squash(s):
    """Collapse all whitespace runs to single spaces."""
    return " ".join([w for w in s.replace("\n", " ").replace("\r", " ").replace("\t", " ").split(" ") if w])

def clean_text(s):
    """Decode entities, fold typographic characters to ASCII, drop any
    other non-ASCII and collapse spaces."""
    if s == None:
        return ""
    s = unescape(s)
    for old, new in FOLD:
        s = s.replace(old, new)
    out = []
    for cp in chars(s):
        if ord(cp) < 32 or ord(cp) > 126:
            continue
        out.append(cp)
    return squash("".join(out))

def between(s, start, end, from_idx = 0):
    """Return (text between start and end after from_idx, index after end) or (None, -1)."""
    i = s.find(start, from_idx)
    if i < 0:
        return None, -1
    i += len(start)
    j = s.find(end, i)
    if j < 0:
        return None, -1
    return s[i:j], j + len(end)

def tag_text(item, tag):
    """Inner text of the first <tag>...</tag> in item (attributes on the
    opening tag allowed), CDATA unwrapped. Empty string when missing."""
    pos = 0
    for _ in range(50):
        i = item.find("<" + tag, pos)
        if i < 0:
            return ""
        gt = item.find(">", i)
        if gt < 0:
            return ""
        head = item[i + 1 + len(tag):gt]

        # "<titleSomething>" is a different tag; keep looking.
        if head != "" and not head.startswith(" ") and not head.startswith("/"):
            pos = gt + 1
            continue
        if head.endswith("/"):
            return ""
        j = item.find("</" + tag + ">", gt)
        if j < 0:
            return ""
        return strip_cdata(item[gt + 1:j])
    return ""

ABBREVIATIONS = ["u.s", "no", "vs", "etc", "approx", "inc", "co", "mr", "ms", "dr", "st", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec", "fig"]

def first_sentence(s):
    """Cut at the first '. ' that ends a sentence (not 'U.S.', 'etc.' or
    a decimal); whole text if there is none."""
    for i in range(20, len(s) - 1):
        if s[i] != "." or s[i + 1] != " ":
            continue
        k = s.rfind(" ", 0, i)
        word = s[k + 1:i]
        if word == "" or word.lower() in ABBREVIATIONS or ("." in word):
            continue
        return s[:i + 1]
    return s

def truncate(s, n):
    if len(s) <= n:
        return s
    cut = s[:n]
    sp = cut.rfind(" ")
    if sp > n / 2:
        cut = cut[:sp]
    return cut + "..."

# ---------------------------------------------------------------------------
# Dates
# ---------------------------------------------------------------------------

def month_index(tok):
    tok = tok.upper()[:3]
    for i in range(12):
        if MONTHS[i] == tok:
            return i + 1
    return 0

def parse_date(s):
    """RSS pubDate ('Mon, 22 Dec 2026 05:00:00 EST', with or without the
    weekday) or an ISO date ('2026-12-22...') -> (year, month, day) or
    (0, 0, 0) when unrecognised."""
    s = squash(s)
    if s == "":
        return 0, 0, 0
    toks = s.replace(",", " ").split(" ")
    toks = [t for t in toks if t]
    if len(toks) == 0:
        return 0, 0, 0

    # ISO: 2026-12-22 or 2026-12-22T05:00:00Z
    if len(toks[0]) >= 10 and toks[0][4] == "-" and toks[0][7] == "-":
        y, m, d = toks[0][:4], toks[0][5:7], toks[0][8:10]
        if y.isdigit() and m.isdigit() and d.isdigit():
            return int(y), int(m), int(d)

    # RFC 822 style: [Mon] 22 Dec 2026 ...  or  Dec 22 2026 ...
    for i in range(len(toks) - 2):
        a, b, c = toks[i], toks[i + 1], toks[i + 2]
        if a.isdigit() and month_index(b) > 0 and c.isdigit() and len(c) == 4:
            return int(c), month_index(b), int(a)
        if month_index(a) > 0 and b.isdigit() and c.isdigit() and len(c) == 4:
            return int(c), month_index(a), int(b)
    return 0, 0, 0

def date_label(y, m, d):
    if m < 1 or m > 12 or d < 1:
        return ""
    return "%s %d" % (MONTHS[m - 1], d)

# ---------------------------------------------------------------------------
# Feed
# ---------------------------------------------------------------------------

def parse_feed(body):
    posts = []
    pos = 0
    for _ in range(100):
        item, pos = between(body, "<item", "</item>", pos)
        if item == None:
            break
        gt = item.find(">")
        if gt < 0:
            continue
        item = item[gt + 1:]
        title = clean_text(tag_text(item, "title"))
        if title == "":
            continue
        desc = tag_text(item, "description")
        summary = clean_text(strip_tags(unescape(desc)))
        y, m, d = parse_date(tag_text(item, "pubDate") or tag_text(item, "dc:date"))
        posts.append({
            "title": title,
            "summary": summary,
            "link": squash(unescape(tag_text(item, "link"))),
            "y": y,
            "m": m,
            "d": d,
            "label": date_label(y, m, d),
        })
    return posts

def newest_first(posts):
    """The feed is newest-first already; sorting by date keeps it that way
    if EIA ever reorders it. Undated posts keep their feed position."""
    return sorted(posts, key = lambda p: (p["y"], p["m"], p["d"]), reverse = True)

def fetch_feed():
    res = http.get(FEED_URL, ttl_seconds = FEED_TTL, headers = {"User-Agent": USER_AGENT, "Accept": "application/rss+xml, application/xml, text/xml, */*"})
    if res.status_code != 200:
        return None, "HTTP %d" % res.status_code
    posts = parse_feed(res.body())
    if len(posts) == 0:
        return None, "No posts in feed"
    return newest_first(posts), None

def rotate_index(key, n):
    """Advance one post per render (mirrors the TCEQ and Readwise apps)."""
    if n <= 1:
        return 0
    last = cache.get(key)
    if last == None or not last.isdigit():
        idx = int(time.now().unix / 20) % n
    else:
        idx = (int(last) + 1) % n
    cache.set(key, str(idx), ttl_seconds = ROTATE_KEY_TTL)
    return idx

# ---------------------------------------------------------------------------
# Rendering
# ---------------------------------------------------------------------------

def pixel_rows(grid, color):
    """Draw a '#'/'.' grid as rows of Box runs so it takes any color."""
    rows = []
    for line in grid:
        boxes = []
        run_char = ""
        run_len = 0
        for ch in chars(line):
            if ch == run_char:
                run_len += 1
                continue
            if run_len > 0:
                boxes.append(render.Box(width = run_len, height = 1, color = color if run_char == "#" else "#000000"))
            run_char = ch
            run_len = 1
        if run_len > 0:
            boxes.append(render.Box(width = run_len, height = 1, color = color if run_char == "#" else "#000000"))
        rows.append(render.Row(children = boxes))
    return render.Column(children = rows)

def header_line(accent, right_text, right_color):
    """Bolt + EIA on the left, date (or TODAY / DEMO) on the right, 7px."""
    return render.Box(
        width = 64,
        height = 7,
        child = render.Row(
            expanded = True,
            main_align = "space_between",
            cross_align = "center",
            children = [
                render.Row(
                    cross_align = "center",
                    children = [
                        pixel_rows(BOLT, accent),
                        render.Box(width = 2, height = 1),
                        render.Text("EIA", font = "tom-thumb", color = accent),
                    ],
                ),
                render.Padding(
                    pad = (0, 0, 1, 0),
                    child = render.Text(right_text, font = "tom-thumb", color = right_color),
                ),
            ],
        ),
    )

def vertical_body(post, height, width):
    """Wrapped headline + summary in a vertical marquee `width` px wide
    (plus a 1px gutter each side). Same trick as the Readwise app: stack
    the text over an invisible box one pixel taller than the viewport so
    short posts scroll too; every post enters from below and rolls off
    the top."""
    rows = [render.WrappedText(post["title"], font = "tom-thumb", color = TEXT_COLOR, width = width)]
    if post["summary"] != "":
        rows.append(render.Box(width = width, height = 3))
        rows.append(render.WrappedText(post["summary"], font = "tom-thumb", color = SUMMARY_COLOR, width = width))
    return render.Marquee(
        height = height,
        offset_start = height,
        offset_end = height,
        scroll_direction = "vertical",
        child = render.Stack(
            children = [
                render.Box(width = width + 2, height = height + 1),
                render.Padding(pad = (1, 0, 1, 0), child = render.Column(children = rows)),
            ],
        ),
    )

def h_marquee(text, font, color, delay, height):
    """Horizontal marquee that pauses, scrolls out left, comes back in
    from the right and holds at its start (see the TCEQ app)."""
    return render.Marquee(
        width = 64,
        height = height,
        scroll_direction = "horizontal",
        offset_start = 0,
        offset_end = 0,
        delay = int(PAUSE_MS / delay),
        child = render.Text(text, font = font, color = color),
    )

def render_card(post, accent, delay, right_text, right_color):
    return render.Root(
        delay = delay,
        max_age = 300,
        child = render.Column(
            children = [
                header_line(accent, right_text, right_color),
                render.Box(width = 64, height = 1, color = RULE_COLOR),
                vertical_body(post, 24, 62),
            ],
        ),
    )

def render_ticker(post, accent, delay, right_text, right_color):
    kids = [
        header_line(accent, right_text, right_color),
        render.Box(width = 64, height = 1, color = RULE_COLOR),
        render.Box(width = 64, height = 3),
        render.Box(width = 64, height = 8, child = h_marquee(post["title"], "tb-8", TEXT_COLOR, delay, 8)),
    ]
    if post["summary"] != "":
        kids.append(render.Box(width = 64, height = 4))
        kids.append(render.Box(width = 64, height = 6, child = h_marquee(post["summary"], "tom-thumb", SUMMARY_COLOR, delay, 6)))
    return render.Root(
        delay = delay,
        max_age = 300,
        child = render.Column(children = kids),
    )

def render_full(post, delay):
    return render.Root(
        delay = delay,
        max_age = 300,
        child = vertical_body(post, 32, 62),
    )

def render_post(layout, post, accent, delay, right_text, right_color):
    if layout == "ticker":
        return render_ticker(post, accent, delay, right_text, right_color)
    if layout == "full":
        return render_full(post, delay)
    return render_card(post, accent, delay, right_text, right_color)

def render_message(msg, accent):
    return render.Root(
        child = render.Column(
            children = [
                header_line(accent, "", SUMMARY_COLOR),
                render.Box(width = 64, height = 1, color = RULE_COLOR),
                render.Box(
                    width = 64,
                    height = 24,
                    child = render.WrappedText(msg, font = "tom-thumb", color = SUMMARY_COLOR, width = 62, align = "center"),
                ),
            ],
        ),
    )

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def shape_summary(post, mode):
    out = dict(post)
    if mode == "none":
        out["summary"] = ""
    elif mode == "sentence":
        out["summary"] = first_sentence(post["summary"])
    else:
        out["summary"] = truncate(post["summary"], SUMMARY_MAX)
    return out

def main(config):
    layout = config.str("layout", "card")
    pick = config.str("pick", "latest")
    summary_mode = config.str("summary", "full")
    accent = config.str("accent", DEFAULT_ACCENT)
    delay = int(config.str("speed", "100"))
    tz = config.get("$tz") or DEFAULT_TZ
    demo = config.bool("demo", False)

    if demo:
        return render_post(layout, shape_summary(DEMO_POST, summary_mode), accent, delay, "DEMO", SUMMARY_COLOR)

    posts, err = fetch_feed()
    if err != None:
        return render_message("EIA feed error: " + err, accent)

    if pick == "rotate":
        idx = rotate_index("eia_today_idx", len(posts))
    else:
        idx = 0
    post = posts[idx]

    now = time.now().in_location(tz)
    if post["y"] == now.year and post["m"] == now.month and post["d"] == now.day:
        right_text, right_color = "TODAY", accent
    else:
        right_text, right_color = post["label"], SUMMARY_COLOR

    return render_post(layout, shape_summary(post, summary_mode), accent, delay, right_text, right_color)

# ---------------------------------------------------------------------------
# Schema
# ---------------------------------------------------------------------------

def get_schema():
    return schema.Schema(
        version = "1",
        fields = [
            schema.Dropdown(
                id = "pick",
                name = "Post",
                desc = "Which article to show",
                icon = "newspaper",
                default = "latest",
                options = [
                    schema.Option(display = "Latest", value = "latest"),
                    schema.Option(display = "Rotate through recent (one per render)", value = "rotate"),
                ],
            ),
            schema.Dropdown(
                id = "layout",
                name = "Layout",
                desc = "How to display it",
                icon = "tableColumns",
                default = "card",
                options = [
                    schema.Option(display = "Card (header + vertical scroll)", value = "card"),
                    schema.Option(display = "Ticker (horizontal marquees)", value = "ticker"),
                    schema.Option(display = "Full screen", value = "full"),
                ],
            ),
            schema.Dropdown(
                id = "summary",
                name = "Summary",
                desc = "How much of the article summary to show after the headline",
                icon = "alignLeft",
                default = "full",
                options = [
                    schema.Option(display = "Full first paragraph", value = "full"),
                    schema.Option(display = "First sentence", value = "sentence"),
                    schema.Option(display = "Headline only", value = "none"),
                ],
            ),
            schema.Dropdown(
                id = "speed",
                name = "Scroll Speed",
                desc = "Scroll speed",
                icon = "gauge",
                default = "100",
                options = [
                    schema.Option(display = "Relaxed", value = "160"),
                    schema.Option(display = "Slow", value = "120"),
                    schema.Option(display = "Normal", value = "100"),
                    schema.Option(display = "Fast", value = "60"),
                ],
            ),
            schema.Color(
                id = "accent",
                name = "Accent Color",
                desc = "Header and TODAY tag color",
                icon = "brush",
                default = DEFAULT_ACCENT,
            ),
            schema.Toggle(
                id = "demo",
                name = "Demo Mode",
                desc = "Show a sample post instead of the live feed",
                icon = "flask",
                default = False,
            ),
        ],
    )
