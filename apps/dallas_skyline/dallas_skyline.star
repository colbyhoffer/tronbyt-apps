"""
Dallas Skyline for Tronbyt/Tidbyt
=================================

Line-art skyline of downtown Dallas on the 64x32 display, as seen from
the southwest: one-pixel outlines on black, left to right

  Margaret Hunt Hill Bridge  arch, crossed cables, deck on piers
  Reunion Tower          geodesic ball on twin shafts, antenna on top
  Bank of America Plaza  the tallest, notched top corners, drawn in its
                         argon green by default
  Renaissance Tower      crown of spires and the two X-braces
  Comerica Bank Tower    two setbacks under a barrel-vault cap
  Chase Tower            vaulted top with the keyhole cut through it
  Fountain Place         the glass prism, slanted top and a fold line

Live weather (National Weather Service, no key) is overlaid on the sky,
never on the lines, so the drawing stays intact:

  rain / drizzle         blue streaks falling behind the towers
  heavy rain             more, faster
  thunderstorms          heavy rain plus lightning: the sky flashes and the
                         towers go to silhouette, a bolt drops in behind
                         Bank of America (or Chase, alternating)
  snow / sleet / ice     slow drifting flakes
  fog / mist / haze      the outline dims to half
  heat                   above the shimmer threshold on a clear day the
                         lower half of the skyline wobbles a pixel and a
                         haze band hovers over the ground
  window lights          come on across the 20 minutes after local
                         sunset, each window on its own cue, and stay on
                         until sunrise (or Always / Off)

Weather comes from api.weather.gov: /points for the location (cached a
day) gives the nearest station, whose /observations/latest (cached
10 min) gives the text description and temperature. Sunrise and sunset
come from Pixlet's sunrise module for the same location. If the fetch
fails the skyline renders with no weather and no temperature.

Options
  Location               defaults to downtown Dallas
  Weather                live, or force a condition to preview it
  Window lights          at sunset (live), always, or off
  Heat shimmer from      90 / 95 / 100 F, or never
  Temperature corner     show the NWS temperature top right; off shows
                         the label there instead
  Bridge                 on by default; off swaps it for the Hyatt Regency
                         (stepped slab beside Reunion) and widens Bank of
                         America and Chase by a column each
  Line color             any color; the default is a soft white
  Bank of America green  outline that tower in green instead
  Draw-in animation      the skyline sketches itself in from left to
                         right over ~3 s, then holds
  Label                  up to 6 characters top right, e.g. DALLAS

Rendering: each building is a small builder that returns its strokes
(polylines) for a given left edge; layout() places them. Everything is
drawn into a 64x32 grid of color strings with Bresenham lines and
flushed as rows of render.Box runs. Strokes stay in drawing order so the
draw-in animation reveals the pixels the way a pen would lay them down.
Weather is drawn first on empty sky cells (the building interiors are
masked off), then the windows, then the outline on top. Every frame is
deterministic in the frame index, so there is no random module.
"""

load("cache.star", "cache")
load("encoding/json.star", "json")
load("http.star", "http")
load("math.star", "math")
load("render.star", "render")
load("schema.star", "schema")
load("sunrise.star", "sunrise")
load("time.star", "time")

W = 64
H = 32
GROUND = 31

BLACK = "#000000"
DEFAULT_COLOR = "#e0e0e0"
ARGON_GREEN = "#2ee68a"  # Bank of America Plaza's argon outline
WINDOW = "#8a6f2a"  # dim warm window light
WINDOW_COL_STEP = 3  # columns between windows; 2 crowds the outlines

FRAME_MS = 80
DRAW_PX_PER_FRAME = 12  # draw-in speed (~3 s for the whole skyline)
HOLD_FRAMES = 120  # ~10 s hold after the draw-in / per loop of lights
LIGHT_STEP = 30  # frames between a window changing state (~2.4 s)
LIGHTS_ON_MINUTES = 20  # how long after sunset until every window can be lit

DALLAS = {"lat": 32.7767, "lng": -96.797, "locality": "Dallas, TX", "timezone": "America/Chicago"}
NWS = "https://api.weather.gov"
NWS_HEADERS = {
    "User-Agent": "tronbyt-apps dallas_skyline (github.com/colbyhoffer/tronbyt-apps)",
    "Accept": "application/geo+json",
}
STATION_TTL = 86400  # the nearest station does not move
OBS_TTL = 600  # NWS observations update about hourly; 10 min is plenty

# Weather overlay colors. Sky cells only; the outline is always drawn on top.
RAIN = "#4a6a9c"
SNOW = "#c4ccd8"
FLASH_SKY = "#2c3042"  # the whole sky on a lightning frame
BOLT = "#f6f7ff"
HAZE = "#4a2c12"  # heat haze band over the ground
FOG_DIM = 0.5  # outline brightness in fog
FLASH_PERIOD = 47  # frames between lightning flashes (~3.8 s)
FLASH_AT = 17  # frame within the period where a flash starts (2 frames)
SHIMMER_FROM_ROW = 21  # heat shimmer wobbles rows from here down (bottom third)

# Lightning bolts: zigzags from the top of the sky that end behind a tower.
# Sky cells inside building footprints are masked, so the bolt vanishes
# where it passes behind. Both layouts share the same bolt paths.
BOLTS = [
    [(12, 0), (15, 3), (13, 6), (17, 8), (15, 11), (20, 13)],  # behind Bank of America
    [(40, 0), (43, 2), (41, 4), (45, 6), (43, 8), (47, 10)],  # behind Chase
]

# Reunion Tower ball: 16 points of a radius-3 circle, clockwise from the top.
RING = [
    (0, -3),
    (1, -3),
    (2, -2),
    (3, -1),
    (3, 0),
    (3, 1),
    (2, 2),
    (1, 3),
    (0, 3),
    (-1, 3),
    (-2, 2),
    (-3, 1),
    (-3, 0),
    (-3, -1),
    (-2, -2),
    (-1, -3),
]

# ---------------------------------------------------------------------------
# Buildings
#
# Each builder takes the x of its left edge and returns a dict with
#   strokes  list of (tag, polyline) in drawing order; tag "boa" is the
#            Bank of America Plaza, "ring" is Reunion's ball
#   windows  (x0, y0, x1, y1) interiors that get window lights
#   hole     interior of the Chase keyhole, kept dark
# The two layouts below place them.
# ---------------------------------------------------------------------------

def bridge(x):
    """Margaret Hunt Hill Bridge, 9 wide: deck, arch, crossed cables, piers."""
    return dict(
        strokes = [
            ("", [(x, 27), (x + 8, 27)]),
            ("", [(x, 27), (x, 24), (x + 1, 23), (x + 1, 21), (x + 2, 20), (x + 2, 19), (x + 3, 18), (x + 4, 17), (x + 5, 18), (x + 6, 19), (x + 6, 20), (x + 7, 21), (x + 7, 23), (x + 8, 24), (x + 8, 27)]),
            ("", [(x + 2, 20), (x + 6, 26)]),
            ("", [(x + 6, 20), (x + 2, 26)]),
            ("", [(x, 28), (x, 30)]),
            ("", [(x + 8, 28), (x + 8, 30)]),
        ],
        windows = [],
    )

def reunion(x):
    """Reunion Tower, 7 wide: twin shafts, ball, antenna."""
    c = x + 3
    return dict(
        strokes = [
            ("", [(c - 1, GROUND), (c - 1, 22)]),
            ("", [(c + 1, GROUND), (c + 1, 22)]),
            ("ring", [(c, 18)]),
            ("", [(c, 14), (c, 13)]),
        ],
        windows = [],
        solid = [(c - 2, 16, c + 2, 20)],  # inside the ball
    )

def hyatt(x):
    """Hyatt Regency, 4 wide: stepped slab, taller half toward Reunion."""
    return dict(
        strokes = [("", [(x, GROUND), (x, 18), (x + 1, 18), (x + 1, 21), (x + 3, 21), (x + 3, GROUND)])],
        windows = [(x + 1, 22, x + 2, 29)],
    )

def boa(x, w):
    """Bank of America Plaza, w wide: the tallest, notched top corners."""
    r = x + w - 1
    return dict(
        strokes = [("boa", [(x, GROUND), (x, 6), (x + 1, 6), (x + 1, 4), (r - 1, 4), (r - 1, 6), (r, 6), (r, GROUND)])],
        windows = [(x + 1, 6, r - 1, 29)],
    )

def renaissance(x):
    """Renaissance Tower, 9 wide: body, crown of spires, two X-braces."""
    r = x + 8
    c = x + 4
    return dict(
        strokes = [
            ("", [(x, GROUND), (x, 5), (r, 5), (r, GROUND)]),
            ("", [(c - 2, 4), (c - 2, 3)]),
            ("", [(c, 4), (c, 1)]),
            ("", [(c + 2, 4), (c + 2, 3)]),
            ("", [(x, 7), (r, 15)]),
            ("", [(r, 7), (x, 15)]),
            ("", [(x, 15), (r, 23)]),
            ("", [(r, 15), (x, 23)]),
        ],
        windows = [(x + 1, 7, r - 1, 29)],
    )

def comerica(x):
    """Comerica Bank Tower, 8 wide: two setbacks under a barrel vault."""
    return dict(
        strokes = [("", [
            (x, GROUND),
            (x, 15),
            (x + 1, 15),
            (x + 1, 12),
            (x + 2, 12),
            (x + 2, 10),
            (x + 3, 9),
            (x + 3, 8),
            (x + 4, 8),
            (x + 4, 9),
            (x + 5, 10),
            (x + 5, 12),
            (x + 6, 12),
            (x + 6, 15),
            (x + 7, 15),
            (x + 7, GROUND),
        ])],
        windows = [(x + 1, 12, x + 6, 29)],
    )

def chase(x, w):
    """Chase Tower, 10 or 11 wide: vaulted top with the keyhole through it."""
    r = x + w - 1
    hx0 = x + 3
    hx1 = r - 3
    return dict(
        strokes = [
            ("", [(x, GROUND), (x, 12), (x + 1, 11), (x + 2, 10), (x + 3, 9), (r - 3, 9), (r - 2, 10), (r - 1, 11), (r, 12), (r, GROUND)]),
            ("", [(hx0, 12), (hx1, 12), (hx1, 17), (hx0, 17), (hx0, 12)]),
        ],
        windows = [(x + 1, 12, r - 1, 29)],
        hole = (hx0 + 1, 13, hx1 - 1, 16),
    )

def fountain(x):
    """Fountain Place, 7 wide: wedge prism with a fold line."""
    return dict(
        strokes = [
            ("", [(x, GROUND), (x, 16), (x + 6, 10), (x + 6, GROUND)]),
            ("", [(x + 3, 13), (x + 3, GROUND)]),
        ],
        windows = [(x + 1, 16, x + 5, 29)],
    )

def layout(with_bridge):
    """The skyline left to right. With the bridge, Bank of America and Chase
    give up a column each and the Hyatt steps aside to make room for it."""
    if with_bridge:
        parts = [bridge(0), reunion(10), boa(18, 8), renaissance(27), comerica(37), chase(46, 10), fountain(57)]
    else:
        parts = [reunion(2), hyatt(10), boa(15, 10), renaissance(26), comerica(36), chase(45, 11), fountain(57)]
    strokes = [("", [(0, GROUND), (63, GROUND)])]
    windows = []
    solids = []
    hole = None
    for part in parts:
        strokes.extend(part["strokes"])
        windows.extend(part["windows"])
        solids.extend(part["windows"])
        solids.extend(part.get("solid", []))
        if "hole" in part:
            hole = part["hole"]
    return dict(strokes = strokes, windows = windows, solids = solids, hole = hole)

# ---------------------------------------------------------------------------
# Geometry -> ordered pixel list
# ---------------------------------------------------------------------------

def line_points(x0, y0, x1, y1):
    """Bresenham line, points in order from (x0, y0) to (x1, y1)."""
    pts = []
    dx = abs(x1 - x0)
    dy = abs(y1 - y0)
    sx = 1 if x1 > x0 else -1
    sy = 1 if y1 > y0 else -1
    err = dx - dy
    x = x0
    y = y0
    for _ in range(dx + dy + 1):
        pts.append((x, y))
        if x == x1 and y == y1:
            break
        e2 = 2 * err
        if e2 > -dy:
            err -= dy
            x += sx
        if e2 < dx:
            err += dx
            y += sy
    return pts

def skyline_pixels(strokes, line_color, boa_color):
    """All outline pixels as (x, y, color), in drawing order, no repeats."""
    out = []
    seen = {}
    for tag, pts in strokes:
        color = boa_color if tag == "boa" else line_color
        if tag == "ring":
            cx, cy = pts[0]
            run = [(cx + dx, cy + dy) for dx, dy in RING]
        else:
            run = []
            for i in range(len(pts) - 1):
                seg = line_points(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1])
                if i > 0:
                    seg = seg[1:]  # corner pixel is already in the previous segment
                run.extend(seg)
        for x, y in run:
            key = y * W + x
            if key in seen:
                continue
            seen[key] = True
            out.append((x, y, color))
    return out

def window_pixels(outline, areas, hole):
    """Candidate window pixels: a sparse grid inside each tower, off the lines."""
    on_line = {}
    for x, y, _ in outline:
        on_line[y * W + x] = True
    dark = {}
    if hole:
        for y in range(hole[1], hole[3] + 1):
            for x in range(hole[0], hole[2] + 1):
                dark[y * W + x] = True
    wins = []
    for x0, y0, x1, y1 in areas:
        # every other row, every third column, columns centered in the tower
        cols = (x1 - x0) // WINDOW_COL_STEP + 1
        lead = (x1 - x0 + 1 - (WINDOW_COL_STEP * (cols - 1) + 1)) // 2
        for y in range(y0, y1 + 1):
            if (y - y0) % 2 != 0:
                continue
            for x in range(x0 + lead, x1 + 1):
                if (x - x0 - lead) % WINDOW_COL_STEP != 0:
                    continue
                key = y * W + x
                if key in on_line or key in dark:
                    continue
                wins.append((x, y))
    return wins

def window_lit(x, y, frame):
    """Deterministic twinkle: each window flips state every LIGHT_STEP frames
    on its own schedule; about three in four are lit at any moment."""
    phase = (x * 7 + y * 13) % LIGHT_STEP
    t = (frame + phase) // LIGHT_STEP
    h = (x * 73856093) ^ (y * 19349663) ^ (t * 83492791)
    return (h // 7) % 4 != 0

# ---------------------------------------------------------------------------
# Weather
# ---------------------------------------------------------------------------

def nws_get(url, ttl):
    resp = http.get(url, headers = NWS_HEADERS, ttl_seconds = ttl)
    if resp.status_code != 200:
        return None
    return resp.json()

def fixed4(v):
    """Starlark's % has no precision, so format a float with 4 decimals by hand."""
    n = int(math.round(v * 10000))
    sign = "-" if n < 0 else ""
    n = abs(n)
    frac = str(n % 10000)
    for _ in range(4 - len(frac)):
        frac = "0" + frac
    return "%s%d.%s" % (sign, n // 10000, frac)

def nws_station(lat, lng):
    """Identifier of the NWS observation station nearest the point, cached a day."""
    point = "%s,%s" % (fixed4(lat), fixed4(lng))
    key = "dallas_skyline/station/" + point
    hit = cache.get(key)
    if hit:
        return hit
    pts = nws_get("%s/points/%s" % (NWS, point), STATION_TTL)
    if not pts:
        return None
    url = pts.get("properties", {}).get("observationStations")
    if not url:
        return None
    stations = nws_get(url, STATION_TTL)
    if not stations or not stations.get("features"):
        return None
    station = stations["features"][0].get("properties", {}).get("stationIdentifier")
    if station:
        cache.set(key, station, ttl_seconds = STATION_TTL)
    return station

def classify(desc):
    """NWS text description -> overlay kind."""
    d = desc.lower()
    if "thunder" in d:
        return "thunder"
    for w in ["snow", "sleet", "ice", "freezing", "wintry"]:
        if w in d:
            return "snow"
    wet = "rain" in d or "shower" in d or "drizzle" in d
    if wet and "heavy" in d:
        return "heavy"
    if wet:
        return "rain"
    for w in ["fog", "mist", "haze", "smoke"]:
        if w in d:
            return "fog"
    return "clear"

def fetch_weather(lat, lng):
    """Latest NWS observation near the point: kind, description, temp F."""
    station = nws_station(lat, lng)
    if not station:
        return None
    obs = nws_get("%s/stations/%s/observations/latest" % (NWS, station), OBS_TTL)
    if not obs:
        return None
    p = obs.get("properties", {})
    desc = p.get("textDescription") or ""
    c = p.get("temperature", {}).get("value")
    temp_f = None if c == None else int(math.round(c * 9.0 / 5.0 + 32))
    return dict(kind = classify(desc), desc = desc, temp_f = temp_f, station = station)

def lights_fraction(now, lat, lng):
    """0 in daylight, ramping to 1 across LIGHTS_ON_MINUTES after sunset,
    1 through the night until sunrise."""
    rise = sunrise.sunrise(lat, lng, now)
    sets = sunrise.sunset(lat, lng, now)
    if rise == None or sets == None:
        # polar edge case; fall back to clock hours
        return 1.0 if (now.hour >= 18 or now.hour < 7) else 0.0
    if now < rise:
        return 1.0
    if now < sets:
        return 0.0
    minutes = (now - sets).minutes
    if minutes >= LIGHTS_ON_MINUTES:
        return 1.0
    return minutes / LIGHTS_ON_MINUTES

def dim(hex_color, f):
    """Scale a #rrggbb color toward black by f (0..1)."""
    out = "#"
    for i in range(1, 7, 2):
        h = "%x" % int(int(hex_color[i:i + 2], 16) * f)
        out += h if len(h) == 2 else "0" + h
    return out

def footprint_keys(outline, solids, hole):
    """Cells weather must not touch: the outline and the building interiors.
    The Chase keyhole is left open so sky shows through it."""
    keys = {}
    for x, y, _ in outline:
        keys[y * W + x] = True
    for x0, y0, x1, y1 in solids:
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                keys[y * W + x] = True
    if hole:
        for y in range(hole[1], hole[3] + 1):
            for x in range(hole[0], hole[2] + 1):
                keys.pop(y * W + x, None)
    return keys

def precip(kind, frame):
    """Streak / flake cells for this frame. Deterministic in frame."""
    pts = []
    if kind == "snow":
        for i in range(26):
            x0 = (i * 37 + 11) % W
            x = (x0 + ((frame + i * 5) // 6) % 3 - 1) % W
            y = ((i * 53) % H + frame // 2) % (H + 1)
            if y < H:
                pts.append((x, y, SNOW))
        return pts
    if kind == "heavy" or kind == "thunder":
        n, speed, length = 48, 3, 3
    elif kind == "rain":
        n, speed, length = 24, 2, 2
    else:
        return pts
    for i in range(n):
        x = ((i * 37 + 11) - frame // 4) % W  # slight drift with the wind
        y = ((i * 53) % H + frame * speed) % (H + length)
        for k in range(length):
            yy = y - k
            if yy >= 0 and yy < H:
                pts.append((x, yy, RAIN))
    return pts

def shimmer_dx(y, frame):
    """Heat shimmer: a slow wave of +-1 px row offsets over the lower rows."""
    if y < SHIMMER_FROM_ROW or y >= GROUND:
        return 0

    # a slow wave; only its crests and troughs move a row, so about one
    # row in four is off by a pixel at any moment and it rolls downward
    v = math.sin(y * 0.8 - frame * 0.3)
    if v > 0.8:
        return 1
    if v < -0.8:
        return -1
    return 0

# ---------------------------------------------------------------------------
# Grid + flush
# ---------------------------------------------------------------------------

def new_grid():
    return [[""] * W for _ in range(H)]

def flush(g):
    """Grid -> Column of 32 single-pixel-high rows of Box runs."""
    rows = []
    for y in range(H):
        boxes = []
        run_c = g[y][0]
        run_n = 0
        for x in range(W):
            c = g[y][x]
            if c == run_c:
                run_n += 1
                continue
            boxes.append(render.Box(width = run_n, height = 1, color = run_c or BLACK))
            run_c = c
            run_n = 1
        boxes.append(render.Box(width = run_n, height = 1, color = run_c or BLACK))
        rows.append(render.Row(children = boxes))
    return render.Column(children = rows)

def frame_widget(scene, n_outline, frame):
    """One frame: weather on the sky, then the lit windows, then the first
    n_outline outline pixels on top. scene holds everything precomputed."""
    g = new_grid()
    kind = scene["kind"]
    mask = scene["mask"]

    # lightning: frame 1 lights the whole sky, towers go to silhouette;
    # frame 2 keeps only the bolt
    phase = frame % FLASH_PERIOD
    if kind == "thunder" and phase == FLASH_AT:
        for x, y in scene["sky"]:
            g[y][x] = FLASH_SKY

    for x, y, c in precip(kind, frame):
        if (y * W + x) not in mask and not g[y][x]:
            g[y][x] = c

    if kind == "thunder" and (phase == FLASH_AT or phase == FLASH_AT + 1):
        bolt = BOLTS[(frame // FLASH_PERIOD) % len(BOLTS)]
        for x, y in scene["bolts"][BOLTS.index(bolt)]:
            if (y * W + x) not in mask:
                g[y][x] = BOLT

    shimmer = scene["shimmer"]
    if shimmer:
        for x in range(W):
            if (x + frame // 2) % 3 == 0 and not g[GROUND - 1][x] and ((GROUND - 1) * W + x) not in mask:
                g[GROUND - 1][x] = HAZE

    dx = [shimmer_dx(y, frame) if shimmer else 0 for y in range(H)]

    for x, y, rank in scene["windows"]:
        if rank < scene["lights"] and window_lit(x, y, frame):
            xx = min(max(x + dx[y], 0), W - 1)
            g[y][xx] = WINDOW
    outline = scene["outline"]
    for i in range(n_outline):
        x, y, c = outline[i]
        xx = min(max(x + dx[y], 0), W - 1)
        g[y][xx] = c
    return flush(g)

# ---------------------------------------------------------------------------
# App
# ---------------------------------------------------------------------------

LIGHT_MODES = ["sunset", "always", "off"]
WEATHER_KINDS = ["live", "clear", "rain", "heavy", "thunder", "snow", "fog", "heat"]

def main(config):
    line_color = config.str("color", DEFAULT_COLOR)
    boa_green = config.bool("boa_green", True)
    draw_in = config.bool("draw_in", True)
    label = config.str("label", "").strip().upper()[:6]
    show_temp = config.bool("show_temp", True)

    lights_mode = config.str("lights", "sunset")
    if lights_mode not in LIGHT_MODES:
        # older configs stored the toggle as true/false
        lights_mode = "always" if lights_mode == "true" else ("off" if lights_mode == "false" else "sunset")
    weather_mode = config.str("weather", "live")
    if weather_mode not in WEATHER_KINDS:
        weather_mode = "live"
    shimmer_from = config.str("shimmer_from", "95")

    loc = DALLAS
    raw = config.get("location")
    if raw:
        loc = json.decode(raw)
    lat = float(loc.get("lat", DALLAS["lat"]))
    lng = float(loc.get("lng", DALLAS["lng"]))
    tz = loc.get("timezone") or DALLAS["timezone"]
    now = time.now().in_location(tz)

    # --- weather ---
    weather = fetch_weather(lat, lng) if (weather_mode == "live" or show_temp) else None
    kind = weather["kind"] if weather else "clear"
    temp_f = weather["temp_f"] if weather else None
    if weather_mode == "heat":
        kind = "clear"
        temp_f = 101
    elif weather_mode != "live":
        kind = weather_mode

    # --- lights ---
    if lights_mode == "always":
        lights = 1.0
    elif lights_mode == "off":
        lights = 0.0
    else:
        lights = lights_fraction(now, lat, lng)

    # --- heat shimmer: clear, hot, and daylight ---
    shimmer = False
    if shimmer_from != "never" and kind == "clear" and lights == 0.0 and temp_f != None:
        shimmer = temp_f >= int(shimmer_from)

    if kind == "fog":
        line_color = dim(line_color, FOG_DIM)
    boa_color = ARGON_GREEN if boa_green else line_color
    if kind == "fog" and boa_green:
        boa_color = dim(ARGON_GREEN, FOG_DIM)

    # --- geometry ---
    lay = layout(config.bool("bridge", True))
    outline = skyline_pixels(lay["strokes"], line_color, boa_color)
    total = len(outline)
    mask = footprint_keys(outline, lay["solids"], lay["hole"])
    sky = []
    for y in range(H):
        for x in range(W):
            if (y * W + x) not in mask:
                sky.append((x, y))
    windows = []
    if lights > 0:
        for x, y in window_pixels(outline, lay["windows"], lay["hole"]):
            rank = (((x * 2654435761) ^ (y * 40503)) // 13) % 1000 / 1000.0
            windows.append((x, y, rank))
    bolts = []
    for path in BOLTS:
        cells = []
        for i in range(len(path) - 1):
            cells.extend(line_points(path[i][0], path[i][1], path[i + 1][0], path[i + 1][1]))
        bolts.append(cells)

    scene = dict(
        kind = kind,
        mask = mask,
        sky = sky,
        bolts = bolts,
        shimmer = shimmer,
        lights = lights,
        windows = windows,
        outline = outline,
    )
    animated = kind != "clear" or shimmer or len(windows) > 0

    frames = []
    if draw_in:
        n = 0
        for _ in range(total // DRAW_PX_PER_FRAME + 2):
            if n >= total:
                break
            n = min(n + DRAW_PX_PER_FRAME, total)
            frames.append(frame_widget(scene, n, len(frames)))
    if animated:
        start = len(frames)
        for i in range(HOLD_FRAMES):
            frames.append(frame_widget(scene, total, start + i))
    elif draw_in:
        final = frame_widget(scene, total, 0)
        for _ in range(HOLD_FRAMES):
            frames.append(final)
    else:
        frames.append(frame_widget(scene, total, 0))

    if len(frames) == 1:
        art = frames[0]
    else:
        art = render.Animation(children = frames)

    corner = label
    if show_temp and temp_f != None:
        corner = "%d°" % temp_f
    layers = [art]
    if corner:
        # tom-thumb is 4px per glyph; right-align in the clear sky top right
        layers.append(
            render.Padding(
                pad = (W - 4 * len(corner), 1, 0, 0),
                child = render.Text(corner, font = "tom-thumb", color = line_color, height = 5, offset = -1),
            ),
        )

    return render.Root(
        delay = FRAME_MS,
        child = render.Stack(children = layers),
    )

def get_schema():
    return schema.Schema(
        version = "1",
        fields = [
            schema.Location(
                id = "location",
                name = "Location",
                desc = "Weather and sunset for this spot. Defaults to downtown Dallas.",
                icon = "locationDot",
            ),
            schema.Dropdown(
                id = "weather",
                name = "Weather",
                desc = "Live NWS conditions, or force one to see the effect.",
                icon = "cloudBolt",
                default = "live",
                options = [
                    schema.Option(display = "Live (NWS)", value = "live"),
                    schema.Option(display = "Clear", value = "clear"),
                    schema.Option(display = "Rain", value = "rain"),
                    schema.Option(display = "Heavy rain", value = "heavy"),
                    schema.Option(display = "Thunderstorm", value = "thunder"),
                    schema.Option(display = "Snow", value = "snow"),
                    schema.Option(display = "Fog", value = "fog"),
                    schema.Option(display = "Heat shimmer", value = "heat"),
                ],
            ),
            schema.Dropdown(
                id = "lights",
                name = "Window lights",
                desc = "Come on across the 20 minutes after local sunset and stay on until sunrise.",
                icon = "lightbulb",
                default = "sunset",
                options = [
                    schema.Option(display = "At sunset", value = "sunset"),
                    schema.Option(display = "Always on", value = "always"),
                    schema.Option(display = "Off", value = "off"),
                ],
            ),
            schema.Dropdown(
                id = "shimmer_from",
                name = "Heat shimmer from",
                desc = "On a clear day at or above this temperature the lower skyline shimmers.",
                icon = "temperatureHigh",
                default = "95",
                options = [
                    schema.Option(display = "90°F", value = "90"),
                    schema.Option(display = "95°F", value = "95"),
                    schema.Option(display = "100°F", value = "100"),
                    schema.Option(display = "Never", value = "never"),
                ],
            ),
            schema.Toggle(
                id = "show_temp",
                name = "Temperature in the corner",
                desc = "Show the NWS temperature top right. Off shows the label there instead.",
                icon = "temperatureHalf",
                default = True,
            ),
            schema.Color(
                id = "color",
                name = "Line color",
                desc = "Color of the outlines.",
                icon = "palette",
                default = DEFAULT_COLOR,
            ),
            schema.Toggle(
                id = "bridge",
                name = "Margaret Hunt Hill Bridge",
                desc = "Show the bridge left of Reunion Tower. Off puts the Hyatt Regency back in its place.",
                icon = "archway",
                default = True,
            ),
            schema.Toggle(
                id = "boa_green",
                name = "Bank of America green",
                desc = "Outline Bank of America Plaza in its argon green.",
                icon = "building",
                default = True,
            ),
            schema.Toggle(
                id = "draw_in",
                name = "Draw-in animation",
                desc = "Sketch the skyline in from left to right, then hold.",
                icon = "pencil",
                default = True,
            ),
            schema.Text(
                id = "label",
                name = "Label",
                desc = "Up to 6 characters shown top right when the temperature is off, e.g. DALLAS.",
                icon = "font",
                default = "",
            ),
        ],
    )
