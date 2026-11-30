"""
8-Bit Wrestling for Tronbyt/Tidbyt
==================================

A pixel-art squared circle on the 64x32 display: two wrestlers from a
roster of late-80s / early-90s WWF lookalikes walk out of their corners,
trade punches, one gets knocked flat, the ref counts the pin, and the
winner poses while the crowd flashes.

Modes
  Match   the full bout (default). Pick both wrestlers (or Random) and
          who wins (random / wrestler 1 / wrestler 2). Random picks change
          every render, so the card is a new matchup each time.
  Parade  the whole roster walks across the ring, one after another, with
          each name in the banner.

Sprites: every wrestler shares the same 20x22 body templates, one per
pose (stand, walk, punch, hit, arms up); a lying-down pose is the
standing sprite rotated. A wrestler is a palette (skin, hair, trunks,
legs, boots, wrists, chest, arms) plus small overlays: a 9x9 head grid
for hair, hats, shades, face paint and facial hair, an 8x8 chest grid
for singlets, chains and snakes, and optional props (a 2x4). Facing is
a row mirror. Everything is drawn into a 64x32 grid of color strings and
flushed as rows of render.Box runs, one grid per animation frame.

Crowd lights, flash bulbs, punch order and the Random picks all come from
a small seeded LCG so a render is deterministic for its seed, and the
seed changes every render.
"""

load("random.star", "random")
load("render.star", "render")
load("schema.star", "schema")
load("time.star", "time")

W = 64
H = 32

FRAME_MS = 100
BLACK = "#000000"

# Ring
MAT_Y = 27  # first row of the mat surface; wrestlers stand with feet on row 26
ROPE_ROWS = [11, 15, 19]
ROPE_COLORS = ["#d02828", "#e8e8e8", "#2848c8"]
POST = "#c8c8c8"
POST_DARK = "#808080"
MAT = "#d8d8d8"
MAT_EDGE = "#a8a8a8"
APRON = "#1c2f8a"
APRON_STRIPE = "#e8e8e8"
CROWD_ROWS = 6
CROWD_COLORS = ["#3a2a1e", "#2a2a3a", "#3a2030", "#1e3028", "#3a3020", "#262636"]
FLASH = "#ffffff"
SPARK = "#fff060"
SPARK2 = "#ff8020"
TEXT = "#ffd040"
TEXT_WHITE = "#f0f0f0"
CAB_RED = "#d82020"  # cabinet red for the block type
CAB_BLUE = "#101860"  # title-card blue
STAR = "#2838a0"
CYAN = "#50dcff"
HP_TRACK = "#600808"
HP_FILL = "#d82020"
REF_SKIN = "#e8b890"

# ---------------------------------------------------------------------------
# 3x5 font (names, digits, banner)
# ---------------------------------------------------------------------------

F3 = {
    "A": "010101111101101",
    "B": "110101110101110",
    "C": "011100100100011",
    "D": "110101101101110",
    "E": "111100110100111",
    "F": "111100110100100",
    "G": "011100101101011",
    "H": "101101111101101",
    "I": "111010010010111",
    "J": "001001001101010",
    "K": "101101110101101",
    "L": "100100100100111",
    "M": "101111111101101",
    "N": "110101101101101",
    "O": "010101101101010",
    "P": "110101110100100",
    "Q": "010101101110011",
    "R": "110101110101101",
    "S": "011100010001110",
    "T": "111010010010010",
    "U": "101101101101111",
    "V": "101101101101010",
    "W": "101101111111101",
    "X": "101101010101101",
    "Y": "101101010010010",
    "Z": "111001010100111",
    "0": "111101101101111",
    "1": "010110010010111",
    "2": "110001010100111",
    "3": "110001010001110",
    "4": "101101111001001",
    "5": "111100110001110",
    "6": "011100110101010",
    "7": "111001010010010",
    "8": "010101010101010",
    "9": "010101011001110",
    "!": "010010010000010",
    "?": "111001011000010",
    "'": "010010000000000",
    ".": "000000000000010",
    "-": "000000111000000",
    "&": "010101010101011",
    " ": "000000000000000",
}

# 5x7 digits for the pin count
F5 = {
    "1": "00100011000010000100001000010001110",
    "2": "01110100010000100010001000100011111",
    "3": "11110000010000101110000010000111110",
}

# ---------------------------------------------------------------------------
# Body pose templates, 20 wide x 22 tall.
#
#   .  transparent      S skin        D skin shade     E eye
#   N  neck shade       C chest       A upper arm      W wrist
#   T  trunks           t trunks 2    L legs           B boots
#
# The head is cols 7-13, rows 2-8 (rows 0-1 are free for hair and hats);
# the torso is cols 6-13, rows 10-17; arms cols 3-5 and 14-16. Poses face
# right (the opponent is on the +x side); facing left is a mirror.
# ---------------------------------------------------------------------------

STAND = [
    "....................",
    "....................",
    ".......SSSSSSS......",
    ".......SSSSSSS......",
    ".......SSSSSSS......",
    ".......SSESESS......",
    ".......SSSSSSS......",
    ".......SSSSSSS......",
    "........SSSSS.......",
    ".........NNN........",
    ".....CCCCCCCCCC.....",
    "...AAACCCCCCCCAAA...",
    "...AAACDDCCDDCAAA...",
    "...SSSCCCCCCCCSSS...",
    "...SSSCCDDDDCCSSS...",
    "...WWWCCCCCCCCWWW...",
    "...SSSTTTTTTTTSSS...",
    "......TTTttTTT......",
    ".......LLL.LLL......",
    ".......LLL.LLL......",
    ".......BBB.BBB......",
    ".......BBB.BBB......",
]

WALK1 = [
    "....................",
    "....................",
    ".......SSSSSSS......",
    ".......SSSSSSS......",
    ".......SSSSSSS......",
    ".......SSESESS......",
    ".......SSSSSSS......",
    ".......SSSSSSS......",
    "........SSSSS.......",
    ".........NNN........",
    ".....CCCCCCCCCC.....",
    "...AAACCCCCCCCAAA...",
    "...AAACDDCCDDCAAA...",
    "...SSSCCCCCCCCAAA...",
    "...WWWCCDDDDCCSSS...",
    "...SSSCCCCCCCCWWW...",
    "......TTTTTTTTSSS...",
    "......TTTttTTT......",
    "......LLL...LLL.....",
    "......LLL...LLL.....",
    "......BBB....BBB....",
    "......BBB....BBB....",
]

WALK2 = [
    "....................",
    "....................",
    ".......SSSSSSS......",
    ".......SSSSSSS......",
    ".......SSSSSSS......",
    ".......SSESESS......",
    ".......SSSSSSS......",
    ".......SSSSSSS......",
    "........SSSSS.......",
    ".........NNN........",
    ".....CCCCCCCCCC.....",
    "...AAACCCCCCCCAAA...",
    "...AAACDDCCDDCAAA...",
    "...AAACCCCCCCCSSS...",
    "...SSSCCDDDDCCWWW...",
    "...WWWCCCCCCCCSSS...",
    "...SSSTTTTTTTT......",
    "......TTTttTTT......",
    ".....LLL...LLL......",
    ".....LLL...LLL......",
    "....BBB....BBB......",
    "....BBB....BBB......",
]

PUNCH = [
    "....................",
    "....................",
    ".......SSSSSSS......",
    ".......SSSSSSS......",
    ".......SSSSSSS......",
    ".......SSESESS......",
    ".......SSSSSSS......",
    ".......SSSSSSS......",
    "........SSSSS.......",
    ".........NNN........",
    ".....CCCCCCCCCC.....",
    "...AAACCCCCCCCAAAA..",
    "...AAACDDCCDDCAAWWSS",
    "...SSSCCCCCCCCAAWWSS",
    "...SSSCCDDDDCC......",
    "...WWWCCCCCCCC......",
    "...SSSTTTTTTTT......",
    "......TTTttTTT......",
    "......LLL...LLL.....",
    "......LLL...LLL.....",
    ".....BBB.....BBB....",
    ".....BBB.....BBB....",
]

# Recoiling from a punch: head back, arms flung up and out.
HIT = [
    "....................",
    "....................",
    "......SSSSSSS.......",
    "......SSSSSSS.......",
    "......SSSSSSS.......",
    "......SSESESS.......",
    "......SSSSSSS.......",
    "......SSSSSSS.......",
    ".......SSSSS........",
    "........NNN.........",
    "..SS.CCCCCCCCCC.SS..",
    "..WWACCCCCCCCCCAWW..",
    "...AAACDDCCDDCAAA...",
    "....AACCCCCCCCAA....",
    "......CCDDDDCC......",
    "......CCCCCCCC......",
    "......TTTTTTTT......",
    "......TTTttTTT......",
    ".......LLL.LLL......",
    ".......LLL.LLL......",
    ".......BBB.BBB......",
    ".......BBB.BBB......",
]

# Arms raised: taunting in the corner, and the winner's pose.
ARMS_UP = [
    "...SS...........SS..",
    "...SS...........SS..",
    "...WW..SSSSSSS..WW..",
    "...WW..SSSSSSS..WW..",
    "...AA..SSSSSSS..AA..",
    "...AA..SSESESS..AA..",
    "...AA..SSSSSSS..AA..",
    "...AA..SSSSSSS..AA..",
    "...AA...SSSSS...AA..",
    "...AA....NNN....AA..",
    "...AACCCCCCCCCCAA...",
    "...AAACCCCCCCCAAA...",
    "......CDDCCDDC......",
    "......CCCCCCCC......",
    "......CCDDDDCC......",
    "......CCCCCCCC......",
    "......TTTTTTTT......",
    "......TTTttTTT......",
    ".......LLL.LLL......",
    ".......LLL.LLL......",
    ".......BBB.BBB......",
    ".......BBB.BBB......",
]

# Holding the opponent overhead: like ARMS_UP with the fists at head height,
# so a lying sprite at y = 0 rests on them and stays on screen.
LIFT = [
    "....................",
    "....................",
    "...SS..SSSSSSS..SS..",
    "...SS..SSSSSSS..SS..",
    "...WW..SSSSSSS..WW..",
    "...WW..SSESESS..WW..",
    "...AA..SSSSSSS..AA..",
    "...AA..SSSSSSS..AA..",
    "...AA...SSSSS...AA..",
    "...AA....NNN....AA..",
    "...AACCCCCCCCCCAA...",
    "...AAACCCCCCCCAAA...",
    "......CDDCCDDC......",
    "......CCCCCCCC......",
    "......CCDDDDCC......",
    "......CCCCCCCC......",
    "......TTTTTTTT......",
    "......TTTttTTT......",
    ".......LLL.LLL......",
    ".......LLL.LLL......",
    ".......BBB.BBB......",
    ".......BBB.BBB......",
]

POSES = {
    "stand": STAND,
    "lift": LIFT,
    "walk1": WALK1,
    "walk2": WALK2,
    "punch": PUNCH,
    "hit": HIT,
    "up": ARMS_UP,
}

# Head overlay x offset per pose (HIT leans the head back by one).
HEAD_DX = {"hit": -1}

# Referee: 10x16 standing; 14x10 kneeling with the hand up / slapping the mat.
# K black  w white  S skin  H hair  B shoes
REF_STAND = [
    "...HHHH...",
    "..HHHHHH..",
    "..SSESES..",
    "..SSSSSS..",
    "...SSSS...",
    ".KwKwKwKw.",
    "SKwKwKwKwS",
    "SKwKwKwKwS",
    "SKwKwKwKwS",
    ".KwKwKwKw.",
    ".KKKKKKKK.",
    "..KKK.KKK.",
    "..KKK.KKK.",
    "..KKK.KKK.",
    "..BBB.BBB.",
    "..BBB.BBB.",
]

REF_KNEEL_UP = [
    "....HHHH...SS.",
    "...HHHHHH..SS.",
    "...SSESES.KS..",
    "...SSSSSS.K...",
    "....SSSS..K...",
    "..KwKwKwKwK...",
    ".SKwKwKwKw....",
    ".SKwKwKwKw....",
    "..KwKwKwKw....",
    "..KKKKKKKKK...",
]

REF_KNEEL_DOWN = [
    "....HHHH......",
    "...HHHHHH.....",
    "...SSESES.....",
    "...SSSSSS.....",
    "....SSSS......",
    "..KwKwKwKw....",
    ".SKwKwKwKwK...",
    ".SKwKwKwKw.K..",
    "..KwKwKwKw..SS",
    "..KKKKKKKKK.SS",
]

REF_PAL = {
    "K": "#181818",
    "w": "#f0f0f0",
    "S": REF_SKIN,
    "E": "#101010",
    "H": "#3a2a1a",
    "B": "#101010",
}

# ---------------------------------------------------------------------------
# Roster
#
# Each wrestler: name, banner (short name), pal (body colors), head (9x9
# overlay anchored at sprite (6, 0): rows 0-1 above the head, head rows
# 2-8), chest (8x8 overlay anchored at (6, 10)), props (list of
# (x, y, rows) drawn only in stand/walk poses). Overlay chars are looked
# up in the wrestler's pal, then in the shared EXTRA palette.
# ---------------------------------------------------------------------------

EXTRA = {
    "K": "#181818",  # black
    "k": "#484848",  # dark gray
    "w": "#f0f0f0",  # white
    "G": "#101010",  # shades
    "g": "#28a040",  # snake green
    "y": "#f0c020",  # gold
    "r": "#d02020",  # red
    "b": "#2050d0",  # blue
    "s": "#b0b0b8",  # silver
    "o": "#8a5a2a",  # wood
    "p": "#e040a0",  # pink
    "q": "#20c8a0",  # teal
}

SKIN_TAN = "#e0a070"
SKIN_FAIR = "#f0c090"
SKIN_PALE = "#ecd8c0"
SKIN_DARK = "#7a4620"
SKIN_BROWN = "#a86838"

ROSTER = [
    dict(
        name = "HULK HOGAN",
        banner = "HOGAN",
        pal = dict(S = SKIN_TAN, H = "#f0d050", h = "#d82020", M = "#f0d050", T = "#f0d020", t = "#c8a010", B = "#f0d020", W = "#f0f0f0"),
        head = [
            ".........",
            ".........",
            ".hhhhhhh.",
            ".hhhhhhh.",
            "H.......H",
            "H.......H",
            "H..MMM..H",
            "H..M.M..H",
            "...M.M...",
        ],
    ),
    dict(
        name = "MACHO MAN",
        banner = "SAVAGE",
        pal = dict(S = SKIN_TAN, H = "#4a2a14", h = "#f0e0c0", M = "#4a2a14", T = "#e020a0", t = "#f0d020", B = "#f0d020", W = "#f0d020"),
        head = [
            "...hhh...",
            "...hhh...",
            "hhhhhhhhh",
            "H.......H",
            "H.......H",
            "H.GGGGG.H",
            "H.......H",
            "HM.....MH",
            ".MMMMMMM.",
        ],
    ),
    dict(
        name = "ULTIMATE WARRIOR",
        banner = "WARRIOR",
        pal = dict(S = SKIN_TAN, H = "#a05020", T = "#f08020", t = "#e040a0", B = "#f08020", W = "#e040a0", A = "#20c8a0"),
        head = [
            ".HHHHHHH.",
            "HHHHHHHHH",
            "HHHHHHHHH",
            "HH.....HH",
            "H.q...q.H",
            "H.......H",
            "H.p...p.H",
            "H.......H",
            "H.......H",
        ],
    ),
    dict(
        name = "ANDRE THE GIANT",
        banner = "ANDRE",
        pal = dict(S = SKIN_FAIR, H = "#2a1a10", T = "#181818", t = "#303030", B = "#181818"),
        head = [
            ".........",
            ".HHHHHHH.",
            "HHHHHHHHH",
            "HHHHHHHHH",
            "H.......H",
            "H.......H",
            ".........",
            ".........",
            ".........",
        ],
        chest = [
            "KK....KK",
            "KK....KK",
            "KK....KK",
            "KKKKKKKK",
            "KKKKKKKK",
            "KKKKKKKK",
            "KKKKKKKK",
            "KKKKKKKK",
        ],
    ),
    dict(
        name = "RODDY PIPER",
        banner = "PIPER",
        pal = dict(S = SKIN_FAIR, H = "#6a4020", T = "#c82020", t = "#206030", L = "#c82020", B = "#181818", W = "#f0f0f0"),
        head = [
            ".........",
            ".HHHHHHH.",
            "HHHHHHHHH",
            "HHHHHHHHH",
            "H.......H",
            ".........",
            ".........",
            ".........",
            ".........",
        ],
        legs = [
            "TtTtTtT",
            "tTtTtTt",
        ],
    ),
    dict(
        name = "JAKE THE SNAKE",
        banner = "JAKE",
        pal = dict(S = SKIN_FAIR, H = "#7a4a20", M = "#7a4a20", T = "#206030", t = "#181818", B = "#181818"),
        head = [
            ".........",
            ".HHHHHHH.",
            "HHHHHHHHH",
            "H.......H",
            "H.......H",
            ".........",
            "...MMM...",
            ".........",
            ".........",
        ],
        chest = [
            "gggggggg",
            "g......g",
            "........",
            "........",
            "........",
            "........",
            "........",
            "........",
        ],
        props = [(2, 9, ["gg", "gw", "gg", ".g", ".g", "gg", "g."])],
    ),
    dict(
        name = "HACKSAW DUGGAN",
        banner = "HACKSAW",
        pal = dict(S = SKIN_FAIR, H = "#c89040", M = "#c89040", T = "#2050d0", t = "#f0f0f0", B = "#2050d0", W = "#f0f0f0"),
        head = [
            ".........",
            ".HHHHHHH.",
            "HHHHHHHHH",
            "H.......H",
            "H.......H",
            ".........",
            "..MMMMM..",
            ".MM...MM.",
            ".........",
        ],
        props = [(2, 6, ["oo", "oo", "oo", "oo", "oo", "oo", "oo", "oo", "oo", "oo", "oo", "oo", "oo", "oo"])],
    ),
    dict(
        name = "BRET HART",
        banner = "HITMAN",
        pal = dict(S = SKIN_FAIR, H = "#2a1a10", G = "#f040a0", T = "#181818", t = "#f040a0", L = "#181818", B = "#f040a0", W = "#f040a0"),
        head = [
            ".........",
            ".HHHHHHH.",
            "HHHHHHHHH",
            "HHHHHHHHH",
            "H.......H",
            "H.GGGGG.H",
            "H.......H",
            "H.......H",
            ".........",
        ],
    ),
    dict(
        name = "BIG BOSS MAN",
        banner = "BOSS MAN",
        tag = "BOSSMAN",
        pal = dict(S = SKIN_FAIR, H = "#2a1a10", M = "#2a1a10", C = "#3050c0", A = "#3050c0", T = "#181818", t = "#f0c020", L = "#181818", B = "#181818"),
        head = [
            ".........",
            "..KKKKK..",
            ".KKKKKKK.",
            "KKKKKKKKK",
            ".........",
            "..GGGGG..",
            "..MMMMM..",
            ".........",
            ".........",
        ],
        chest = [
            "........",
            "...y....",
            "........",
            "........",
            "........",
            "........",
            "........",
            "........",
        ],
    ),
    dict(
        name = "IRON SHEIK",
        banner = "SHEIK",
        pal = dict(S = SKIN_BROWN, M = "#181818", T = "#d02020", t = "#f0c020", B = "#181818"),
        head = [
            ".........",
            ".........",
            ".........",
            ".........",
            ".........",
            ".........",
            ".MMMMMMM.",
            ".M.....M.",
            ".........",
        ],
    ),
    dict(
        name = "SGT. SLAUGHTER",
        banner = "SARGE",
        pal = dict(S = SKIN_FAIR, h = "#6a7a30", M = "#181818", T = "#4a6a30", t = "#6a5030", B = "#181818"),
        head = [
            "..hhhhh..",
            "..hhhhh..",
            "hhhhhhhhh",
            ".........",
            ".........",
            "..GGGGG..",
            "..MMMMM..",
            "..M...M..",
            ".........",
        ],
    ),
    dict(
        name = "MR. PERFECT",
        banner = "PERFECT",
        pal = dict(S = SKIN_FAIR, H = "#f0d050", T = "#4090e0", t = "#f0f0f0", L = "#4090e0", B = "#f0f0f0"),
        head = [
            ".........",
            ".HHHHHHH.",
            "HHHHHHHHH",
            "HHHHHHHHH",
            "H.......H",
            "H.......H",
            "H.......H",
            ".........",
            ".........",
        ],
    ),
    dict(
        name = "MILLION DOLLAR MAN",
        banner = "DIBIASE",
        pal = dict(S = SKIN_FAIR, H = "#e0c050", T = "#181818", t = "#f0c020", L = "#181818", B = "#f0c020", W = "#f0c020"),
        head = [
            ".........",
            ".HHHHHHH.",
            "HHHHHHHHH",
            "H.......H",
            "H.......H",
            ".........",
            ".........",
            ".........",
            ".........",
        ],
    ),
    dict(
        name = "HONKY TONK MAN",
        banner = "HONKY",
        pal = dict(S = SKIN_FAIR, H = "#181818", C = "#f0f0f0", A = "#f0f0f0", T = "#f0f0f0", t = "#f0c020", L = "#f0f0f0", B = "#181818", W = "#f0c020"),
        head = [
            "..HHHHH..",
            ".HHHHHHH.",
            "HHHHHHHHH",
            "HH.....HH",
            "H.......H",
            "H.......H",
            "H.......H",
            ".........",
            ".........",
        ],
    ),
    dict(
        name = "RICK RUDE",
        banner = "RUDE",
        pal = dict(S = SKIN_TAN, H = "#2a1a10", M = "#2a1a10", T = "#7030c0", t = "#e040a0", L = "#7030c0", B = "#181818"),
        head = [
            ".........",
            ".HHHHHHH.",
            "HHHHHHHHH",
            "H.......H",
            "H.......H",
            ".........",
            "..MMMMM..",
            ".........",
            ".........",
        ],
    ),
    dict(
        name = "THE UNDERTAKER",
        banner = "TAKER",
        pal = dict(S = SKIN_PALE, H = "#8a3a20", C = "#181818", A = "#181818", T = "#181818", t = "#303030", L = "#181818", B = "#181818", W = "#808088"),
        head = [
            "..KKKKK..",
            "..KKKKK..",
            "KKKKKKKKK",
            "H.......H",
            "H.......H",
            "H.......H",
            "H.......H",
            "H.......H",
            ".........",
        ],
        chest = [
            "...ss...",
            "...ss...",
            "...s....",
            "........",
            "........",
            "........",
            "........",
            "........",
        ],
    ),
    dict(
        name = "ROAD WARRIOR HAWK",
        banner = "HAWK",
        pal = dict(S = SKIN_FAIR, H = "#d02020", T = "#181818", t = "#d02020", B = "#181818", W = "#181818"),
        head = [
            "....H....",
            "....H....",
            "...HHH...",
            "...HHH...",
            "..K...K..",
            "..K...K..",
            ".KK...KK.",
            ".........",
            ".........",
        ],
        chest = [
            "s......s",
            "ss....ss",
            "........",
            "........",
            "........",
            "........",
            "........",
            "........",
        ],
    ),
    dict(
        name = "JUNKYARD DOG",
        banner = "JYD",
        pal = dict(S = SKIN_DARK, H = "#181818", T = "#d02020", t = "#f0f0f0", B = "#f0f0f0"),
        head = [
            ".........",
            ".........",
            ".HHHHHHH.",
            ".........",
            ".........",
            ".........",
            ".........",
            ".........",
            ".........",
        ],
        chest = [
            "s.s.s.s.",
            ".s.s.s.s",
            "........",
            "........",
            "........",
            "........",
            "........",
            "........",
        ],
    ),
    dict(
        name = "BRITISH BULLDOG",
        banner = "BULLDOG",
        pal = dict(S = SKIN_FAIR, H = "#2a1a10", T = "#2040c0", t = "#d02020", L = "#2040c0", B = "#f0f0f0", W = "#d02020"),
        head = [
            ".........",
            ".HHHHHHH.",
            "HHHHHHHHH",
            "HHHHHHHHH",
            "H.......H",
            ".........",
            ".........",
            ".........",
            ".........",
        ],
    ),
    dict(
        name = "BAM BAM BIGELOW",
        banner = "BAM BAM",
        pal = dict(S = SKIN_FAIR, M = "#2a1a10", T = "#181818", t = "#f08020", L = "#181818", B = "#181818"),
        head = [
            ".........",
            ".........",
            ".r.r.r.r.",
            "..y.y.y..",
            ".........",
            ".........",
            "..MMMMM..",
            ".M.....M.",
            ".........",
        ],
    ),
]

def roster_options():
    opts = [schema.Option(display = "Random", value = "random")]
    for i in range(len(ROSTER)):
        opts.append(schema.Option(display = title_case(ROSTER[i]["name"]), value = str(i)))
    return opts

def title_case(s):
    out = []
    for word in s.split(" "):
        if len(word) > 0:
            out.append(word[:1] + word[1:].lower())
    return " ".join(out)

# ---------------------------------------------------------------------------
# Seeded LCG (so a render is reproducible, but differs per render)
# ---------------------------------------------------------------------------

def rng_new(seed):
    return [seed % 2147483647]

def rng_next(r):
    r[0] = (r[0] * 1103515245 + 12345) % 2147483648
    return r[0] // 65536

def rng_int(r, n):
    return rng_next(r) % n

def hash32(x, y, salt):
    """Deterministic per-pixel hash for the crowd."""
    v = (x * 73856093) ^ (y * 19349663) ^ (salt * 83492791)
    v = (v ^ (v >> 13)) * 1274126177
    return (v ^ (v >> 16)) & 0x7fffffff

# ---------------------------------------------------------------------------
# Pixel grid
# ---------------------------------------------------------------------------

def new_grid():
    return [[None for _ in range(W)] for _ in range(H)]

def px(g, x, y, c):
    if x >= 0 and x < W and y >= 0 and y < H:
        g[y][x] = c

def rect(g, x, y, w, h, c):
    for j in range(h):
        for i in range(w):
            px(g, x + i, y + j, c)

def text_w(s):
    n = len([c for c in s.codepoints()])
    return 4 * n - 1 if n > 0 else 0

def text(g, x, y, s, c):
    cx = x
    for ch in s.codepoints():
        glyph = F3.get(ch.upper()) or F3[" "]
        for j in range(5):
            for i in range(3):
                if glyph[j * 3 + i] == "1":
                    px(g, cx + i, y + j, c)
        cx += 4
    return cx

def text_c(g, cx, y, s, c):
    text(g, cx - text_w(s) // 2, y, s, c)

def digit5(g, x, y, ch, c):
    glyph = F5[ch]
    for j in range(7):
        for i in range(5):
            if glyph[j * 5 + i] == "1":
                px(g, x + i, y + j, c)

# 5x7 arcade block caps for the title cards and the FIGHT! / PINFALL! / WINNER
# flashes. 35 chars per glyph, rows top to bottom.
F7 = {
    "A": "01110100011000111111100011000110001",
    "B": "11110100011000111110100011000111110",
    "C": "01111100001000010000100001000001111",
    "D": "11110100011000110001100011000111110",
    "E": "11111100001000011110100001000011111",
    "F": "11111100001000011110100001000010000",
    "G": "01111100001000010111100011000101111",
    "H": "10001100011000111111100011000110001",
    "I": "11111001000010000100001000010011111",
    "J": "00111000010000100001000011000101110",
    "K": "10001100101010011000101001001010001",
    "L": "10000100001000010000100001000011111",
    "M": "10001110111010110101100011000110001",
    "N": "10001110011010110011100011000110001",
    "O": "01110100011000110001100011000101110",
    "P": "11110100011000111110100001000010000",
    "Q": "01110100011000110001101011001001101",
    "R": "11110100011000111110101001001010001",
    "S": "01111100001000001110000010000111110",
    "T": "11111001000010000100001000010000100",
    "U": "10001100011000110001100011000101110",
    "V": "10001100011000110001100010101000100",
    "W": "10001100011000110101101011101110001",
    "X": "10001100010101000100010101000110001",
    "Y": "10001100010101000100001000010000100",
    "Z": "11111000010001000100010001000011111",
    "!": "00100001000010000100001000000000100",
    "?": "01110100010000100010001000000000100",
    "-": "00000000000000011111000000000000000",
    ".": "00000000000000000000000000000000100",
    " ": "00000000000000000000000000000000000",
}

def text7_w(s):
    n = len([c for c in s.codepoints()])
    return 6 * n - 1 if n > 0 else 0

def text7(g, x, y, s, face, shadow):
    """5x7 block text with a 1px black outline and a drop shadow down-right."""
    cx = x
    glyphs = []
    for ch in s.codepoints():
        glyphs.append(F7.get(ch.upper()) or F7[" "])

    # Outline + shadow first, then the face, so faces are never covered.
    for n in range(len(glyphs)):
        glyph = glyphs[n]
        gx = cx + n * 6
        for j in range(7):
            for i in range(5):
                if glyph[j * 5 + i] == "1":
                    for dx in [-1, 0, 1]:
                        for dy in [-1, 0, 1]:
                            px(g, gx + i + dx, y + j + dy, BLACK)
                    px(g, gx + i + 2, y + j + 2, BLACK)
    for n in range(len(glyphs)):
        glyph = glyphs[n]
        gx = cx + n * 6
        for j in range(7):
            for i in range(5):
                if glyph[j * 5 + i] == "1":
                    px(g, gx + i + 1, y + j + 1, shadow)
    for n in range(len(glyphs)):
        glyph = glyphs[n]
        gx = cx + n * 6
        for j in range(7):
            for i in range(5):
                if glyph[j * 5 + i] == "1":
                    px(g, gx + i, y + j, face)

def text7_c(g, cx, y, s, face, shadow):
    text7(g, cx - text7_w(s) // 2, y, s, face, shadow)

def blit(g, sprite, x, y):
    """Draw a sprite (list of rows of color-or-None) with its top-left at (x, y)."""
    for j in range(len(sprite)):
        row = sprite[j]
        for i in range(len(row)):
            c = row[i]
            if c != None:
                px(g, x + i, y + j, c)

def flush(g):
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

# ---------------------------------------------------------------------------
# Sprite composition
# ---------------------------------------------------------------------------

def shade(hexcolor, f):
    """Darken a #rrggbb color by factor f (0..1)."""
    r = int(hexcolor[1:3], 16)
    g = int(hexcolor[3:5], 16)
    b = int(hexcolor[5:7], 16)
    return "#" + hex2(int(r * f)) + hex2(int(g * f)) + hex2(int(b * f))

def hex2(v):
    digits = "0123456789abcdef"
    return digits[v // 16] + digits[v % 16]

def palette(wr):
    p = wr["pal"]
    skin = p.get("S", SKIN_FAIR)
    trunks = p.get("T", "#d02020")
    full = {
        "S": skin,
        "D": p.get("D", shade(skin, 0.78)),
        "N": p.get("N", shade(skin, 0.62)),
        "E": p.get("E", "#101010"),
        "C": p.get("C", skin),
        "A": p.get("A", skin),
        "W": p.get("W", skin),
        "T": trunks,
        "t": p.get("t", shade(trunks, 0.7)),
        "L": p.get("L", skin),
        "B": p.get("B", "#181818"),
        "H": p.get("H", "#2a1a10"),
        "M": p.get("M", p.get("H", "#2a1a10")),
    }
    for k in EXTRA:
        if k not in full:
            full[k] = EXTRA[k]
    for k in p:
        full[k] = p[k]
    return full

def overlay(sprite, pal, grid, ox, oy):
    for j in range(len(grid)):
        row = grid[j]
        for i in range(len(row)):
            ch = row[i]
            if ch == ".":
                continue
            y = oy + j
            x = ox + i
            if y >= 0 and y < len(sprite) and x >= 0 and x < len(sprite[y]):
                sprite[y][x] = pal.get(ch, "#ff00ff")

def compose(wr, pose, flip, props = True):
    """Wrestler + pose -> 20x22 grid of colors (None = transparent)."""
    tpl = POSES[pose]
    pal = palette(wr)
    sprite = []
    for row in tpl:
        out = []
        for ch in row.elems():
            out.append(None if ch == "." else pal[ch])
        sprite.append(out)
    overlay(sprite, pal, wr["head"], 6 + HEAD_DX.get(pose, 0), 0)
    if "chest" in wr:
        overlay(sprite, pal, wr["chest"], 6, 10)
    if "legs" in wr:
        # Kilt pattern over the leg rows, only where the template has legs.
        for j in range(2):
            for i in range(7):
                if sprite[18 + j][7 + i] != None:
                    sprite[18 + j][7 + i] = pal[wr["legs"][j][i]]
    if props and "props" in wr and (pose == "stand" or pose == "walk1" or pose == "walk2"):
        for prop in wr["props"]:
            overlay(sprite, pal, prop[2], prop[0], prop[1])
    if flip:
        sprite = [list(reversed(row)) for row in sprite]
    return sprite

# Flat on the mat, side view, head to the left. Cols 0-8 are filled with
# the wrestler's own head (the 9x9 head region rotated so the face looks up).
DOWN = [
    "..........................",
    "..........................",
    ".........AAAWWSS..........",
    ".........CCCCCCCCTTLLLLBBB",
    ".........CCCCCCCCTTLLLLBBB",
    ".........CCCCCCCCTtLLLLBBB",
    ".........CCDDCCCCTTLLLLBBB",
    ".........CCCCCCCCTTLLLLBBB",
    "..........................",
]

def lying(wr, head_left):
    """Knocked flat: side-view body with the standing head turned to face the lights."""
    up = compose(wr, "stand", False, props = False)
    pal = palette(wr)
    sprite = []
    for row in DOWN:
        out = []
        for ch in row.elems():
            out.append(None if ch == "." else pal[ch])
        sprite.append(out)

    # Head region of the standing sprite is cols 6-14, rows 0-8; rotate it
    # counter-clockwise so the top of the head points left.
    for y in range(9):
        for x in range(9):
            c = up[x][6 + 8 - y]
            if c != None:
                sprite[y][x] = c

    # Chest overlay (singlet, chains, snake) squashed onto the lying torso:
    # standing rows (shoulders to waist) run along cols 9-16, standing
    # cols across the 5 rows of the torso.
    if "chest" in wr:
        chest = wr["chest"]
        for i in range(5):
            for j in range(8):
                ch = chest[j][(i * 8) // 5]
                if ch != ".":
                    sprite[3 + i][9 + j] = pal.get(ch, "#ff00ff")

    if not head_left:
        sprite = [list(reversed(r)) for r in sprite]
    return sprite

def ref_sprite(tpl, flip):
    sprite = []
    for row in tpl:
        out = []
        for ch in row.elems():
            out.append(None if ch == "." else REF_PAL[ch])
        sprite.append(out)
    if flip:
        sprite = [list(reversed(row)) for row in sprite]
    return sprite

# ---------------------------------------------------------------------------
# Scene
# ---------------------------------------------------------------------------

def draw_crowd(g, frame, salt, bulbs):
    """Dim crowd in the top rows, plus `bulbs` camera flashes popping this frame."""
    for y in range(CROWD_ROWS):
        for x in range(W):
            h = hash32(x, y, salt)
            if h % 5 < 3:
                px(g, x, y, CROWD_COLORS[(h // 7) % len(CROWD_COLORS)])
    for n in range(bulbs):
        h = hash32(frame, n, salt + 7)
        if h % 3 == 0:
            continue
        x = (h // 3) % W
        y = (h // 300) % CROWD_ROWS
        px(g, x, y, FLASH)
        px(g, x + 1, y, "#b0b0b0")
        px(g, x - 1, y, "#b0b0b0")

def draw_ring(g):
    # Ropes
    for i in range(len(ROPE_ROWS)):
        y = ROPE_ROWS[i]
        rect(g, 2, y, W - 4, 1, ROPE_COLORS[i])

    # Posts and turnbuckle pads
    for x in [0, W - 2]:
        rect(g, x, CROWD_ROWS, 2, MAT_Y - CROWD_ROWS, POST)
        px(g, x + 1, CROWD_ROWS, POST_DARK)
        for i in range(len(ROPE_ROWS)):
            rect(g, x, ROPE_ROWS[i] - 1, 2, 3, ROPE_COLORS[i])

    # Mat and apron
    rect(g, 0, MAT_Y, W, 1, MAT)
    rect(g, 0, MAT_Y + 1, W, 1, MAT_EDGE)
    rect(g, 0, MAT_Y + 2, W, H - MAT_Y - 2, APRON)
    rect(g, 0, MAT_Y + 2, W, 1, APRON_STRIPE)

def draw_banner(g, s, color):
    """Black band over the crowd rows with centered 3x5 text."""
    rect(g, 0, 0, W, CROWD_ROWS, BLACK)
    text_c(g, W // 2, 0, s, color)

def draw_spark(g, x, y, big):
    px(g, x, y, FLASH)
    px(g, x - 1, y, SPARK)
    px(g, x + 1, y, SPARK)
    px(g, x, y - 1, SPARK)
    px(g, x, y + 1, SPARK)
    if big:
        px(g, x - 2, y, SPARK2)
        px(g, x + 2, y, SPARK2)
        px(g, x, y - 2, SPARK2)
        px(g, x, y + 2, SPARK2)
        px(g, x - 1, y - 1, SPARK2)
        px(g, x + 1, y + 1, SPARK2)
        px(g, x + 1, y - 1, SPARK2)
        px(g, x - 1, y + 1, SPARK2)

# ---------------------------------------------------------------------------
# Arcade screens: title cards, HUD, big flashes
# ---------------------------------------------------------------------------

def draw_stars(g, salt):
    rect(g, 0, 0, W, H, CAB_BLUE)
    for y in range(H):
        for x in range(W):
            if hash32(x, y, salt + 3) % 37 == 0:
                px(g, x, y, STAR)

def head_sprite(wr, scale):
    """The wrestler's 9x9 head region (cols 6-14, rows 0-8 of the standing sprite)."""
    up = compose(wr, "stand", False, props = False)
    out = []
    for j in range(9):
        row = []
        for i in range(9):
            c = up[j][6 + i]
            for _ in range(scale):
                row.append(c)
        for _ in range(scale):
            out.append(row)
    return out

def draw_attract(g, frame, salt, start):
    """INSERT COIN title card with a strip of roster portraits along the bottom."""
    draw_stars(g, salt)
    text_c(g, W // 2, 1, "8-BIT", CYAN)
    text7_c(g, W // 2, 7, "WRESTLING", CAB_RED, TEXT)
    if (frame // 6) % 2 == 0:
        text_c(g, W // 2, 17, "INSERT COIN", TEXT)
    for k in range(7):
        wr = ROSTER[(start + k + frame // 6) % len(ROSTER)]
        blit(g, head_sprite(wr, 1), 1 + k * 9, 23)

def draw_versus(g, frame, salt, a, b):
    """Main-event card: 2x portraits in gold frames, VS with a lightning bolt."""
    draw_stars(g, salt)
    text_c(g, W // 2, 0, "MAIN EVENT", TEXT)
    for side in range(2):
        wr = a if side == 0 else b
        x = 3 if side == 0 else 43
        rect(g, x - 1, 3, 20, 20, TEXT)
        rect(g, x, 4, 18, 18, "#182078")
        head = head_sprite(wr, 2)
        if side == 1:
            head = [list(reversed(r)) for r in head]
        blit(g, head, x, 4)
        name = hud_name(wr)
        nx = max(0, min(W - text_w(name), x + 9 - text_w(name) // 2))
        text(g, nx, 24, name, TEXT_WHITE)
    text7(g, 26, 10, "V", CAB_RED, TEXT)
    text7(g, 33, 10, "S", CAB_RED, TEXT)
    if frame % 2 == 0:
        for pt in [(32, 5), (32, 6), (31, 7), (31, 8), (32, 9), (33, 18), (32, 19), (32, 20), (31, 21), (31, 22)]:
            px(g, pt[0], pt[1], CYAN)

def hud_name(wr):
    """Banner name, at most 7 chars so two fit either side of the counter."""
    n = wr.get("tag", wr["banner"])
    return n[:7]

def draw_hud(g, a, b, hp_a, hp_b, clock, blink_a, blink_b):
    """Top 7 rows: names in the corners, health bars draining toward the middle, a counter."""
    rect(g, 0, 0, W, 7, BLACK)
    text(g, 0, 0, hud_name(a), TEXT)
    text(g, W - text_w(hud_name(b)), 0, hud_name(b), TEXT)
    text(g, 29, 2, clock, TEXT_WHITE)
    for side in range(2):
        hp = hp_a if side == 0 else hp_b
        x = 1 if side == 0 else 38
        track = HP_TRACK
        if (blink_a if side == 0 else blink_b):
            track = BLACK
        rect(g, x, 5, 25, 2, track)
        fill = int(25 * hp + 0.5)
        if hp > 0 and fill < 1:
            fill = 1
        if fill > 25:
            fill = 25
        if fill > 0:
            if side == 0:
                rect(g, x, 5, fill, 2, HP_FILL)
            else:
                rect(g, x + 25 - fill, 5, fill, 2, HP_FILL)
        cap = x - 1 if side == 0 else x + 25
        px(g, cap, 5, TEXT_WHITE)
        px(g, cap, 6, TEXT_WHITE)

# Sprite top y so the boots sit on the mat.
SPRITE_H = 22
FLOOR_Y = MAT_Y - SPRITE_H  # 5

# ---------------------------------------------------------------------------
# Match timeline
#
# Builds a list of frames; each frame is a dict describing what to draw.
# Wrestler positions are the sprite's left edge (20 wide). The left
# wrestler faces right, the right wrestler faces left. In arcade mode the
# top band is the HUD (hp, clock) instead of the crowd + name banner, and
# title cards bracket the bout. Budget: the whole loop stays under 150
# frames (15 s at 100 ms).
# ---------------------------------------------------------------------------

HP_NOTCH = 0.16  # health lost per punch taken

def build_match(a, b, winner_is_a, rng, arcade):
    frames = []
    ax = 1
    bx = W - 21
    hp = [1.0, 1.0]
    clock = [59]
    a_vs_b = a["banner"] + " V " + b["banner"]
    if text_w(a_vs_b) > W:
        a_vs_b = a["banner"][:6] + " V " + b["banner"][:6]

    def frame(**kw):
        f = dict(ax = ax, bx = bx, apose = "stand", bpose = "stand", banner = None, flash = 0, hp = (hp[0], hp[1]), clock = str(clock[0]))
        for k in kw:
            f[k] = kw[k]
        frames.append(f)
        if len(frames) % 10 == 0 and clock[0] > 0 and f.get("down") == None:
            clock[0] -= 1

    # Title cards.
    if arcade:
        for i in range(12):
            frame(screen = "attract", si = i)
        for i in range(12):
            frame(screen = "versus", si = i)
        clock[0] = 59

    # Intro: corners, taunting, names up top (classic) or the HUD (arcade).
    intro = 8 if arcade else 22
    for i in range(intro):
        taunt_a = "up" if (i // 5) % 2 == 0 else "stand"
        taunt_b = "up" if ((i + 3) // 5) % 2 == 0 else "stand"
        frame(apose = taunt_a, bpose = taunt_b, banner = a_vs_b, flash = 2)

    # Walk to the middle. The punch arm reaches 4 px past the body, so stop
    # with the bodies 12 apart.
    meet_gap = 12
    target_ax = (W - 40 - meet_gap) // 2
    target_bx = target_ax + 20 + meet_gap
    step = 0
    for i in range(60):
        if ax >= target_ax and bx <= target_bx:
            break
        if ax < target_ax:
            ax += 1
        if bx > target_bx:
            bx -= 1
        step += 1
        walk = "walk1" if (step // 3) % 2 == 0 else "walk2"
        frame(apose = walk, bpose = walk, flash = 0)
    if arcade:
        for i in range(6):
            frame(big = ("FIGHT!", 12, TEXT if i % 2 == 0 else TEXT_WHITE, CAB_RED))
    else:
        frame()
        frame()

    # The brawl: a few exchanges, the winner lands the last punch, then
    # finishes with the body slam.
    n_hits = 4 + rng_int(rng, 2 if arcade else 3)
    order = []
    for i in range(n_hits):
        order.append(rng_int(rng, 2) == 0)
    order[-1] = winner_is_a
    for i in range(n_hits):
        a_hits = order[i]
        if a_hits:
            frame(apose = "punch", bpose = "stand")
            hp[1] = max(0.08, hp[1] - HP_NOTCH)
            frame(apose = "punch", bpose = "hit", spark = (bx + 4, 12))
            frame(apose = "punch", bpose = "hit", bx = bx + 1)
            frame(apose = "stand", bpose = "hit", bx = bx + 1)
            frame(apose = "stand", bpose = "stand", bx = bx + 1)
            bx += 1
            frame()
            frame()
        else:
            frame(bpose = "punch", apose = "stand")
            hp[0] = max(0.08, hp[0] - HP_NOTCH)
            frame(bpose = "punch", apose = "hit", spark = (ax + 15, 12))
            frame(bpose = "punch", apose = "hit", ax = ax - 1)
            frame(bpose = "stand", apose = "hit", ax = ax - 1)
            frame(bpose = "stand", apose = "stand", ax = ax - 1)
            ax -= 1
            frame()
            frame()

        # Drift back to the middle a little so nobody ends up in the corner.
        if i < n_hits - 1 and (bx - ax) > 20 + meet_gap + 2:
            if a_hits:
                ax += 1
                frame(apose = "walk1", flash = 0)
                ax += 1
                frame(apose = "walk2", flash = 0)
            else:
                bx -= 1
                frame(bpose = "walk1", flash = 0)
                bx -= 1
                frame(bpose = "walk2", flash = 0)

    # The body slam. The winner walks in, hoists the loser overhead (press
    # slam), carries him toward the middle if the landing wouldn't fit, and
    # drops him flat, feet toward the winner. The lying sprite is 26 wide.
    # Positions below are mirrored for a right-side winner: d is the
    # direction from winner to loser.
    d = 1 if winner_is_a else -1
    step = 0
    for i in range(30):
        if bx - ax <= 16:
            break
        if winner_is_a:
            ax += 1
        else:
            bx -= 1
        step += 1
        walk = "walk1" if (step // 3) % 2 == 0 else "walk2"
        if winner_is_a:
            frame(apose = walk)
        else:
            frame(bpose = walk)
    frame()

    def wx():
        return ax if winner_is_a else bx

    # Feet leave the mat, then he goes horizontal and up.
    for i in range(2):
        frame(by = -3 if winner_is_a else 0, ay = 0 if winner_is_a else -3, flash = 1)
    frame(lie = (wx() + 10 - 13 + 5 * d, 10), wpose = "lift", flash = 1)
    frame(lie = (wx() - 3, 4), wpose = "lift", flash = 2)

    # Hold overhead; carry toward the middle until the landing fits.
    hold = 0
    for i in range(30):
        land = wx() + (18 if winner_is_a else -24)
        fits = land >= 0 and land + 26 <= W
        if fits and hold >= 5:
            break
        if not fits:
            if winner_is_a:
                ax -= 1
            else:
                bx += 1
        hold += 1
        frame(lie = (wx() - 3, 0), wpose = "lift", flash = 2)

    # The slam empties the loser's bar.
    frame(lie = (wx() + 10 * d, 6), wpose = "stand", flash = 2)
    frame(lie = (wx() + 17 * d - (0 if winner_is_a else 6), 13), wpose = "stand", flash = 2)
    if winner_is_a:
        hp[1] = 0.0
    else:
        hp[0] = 0.0
    down_x = wx() + (18 if winner_is_a else -24)
    ref_x = down_x + 6
    frame(down = down_x, flash = 6, sparks = [(down_x + 1, MAT_Y - 2), (down_x + 24, MAT_Y - 2), (down_x + 12, MAT_Y - 1)], big_spark = True)
    frame(down = down_x, flash = 6, bounce = 2, sparks = [(down_x - 1, MAT_Y - 4), (down_x + 26, MAT_Y - 4)])
    frame(down = down_x, flash = 4, bounce = 1)
    for i in range(4):
        frame(down = down_x, flash = 2)

    # Ref counts: hand up, then slap, three times, with the digit popping.
    # The loser's empty bar blinks while he is counted.
    k = 0
    for n in range(3):
        for i in range(2):
            frame(down = down_x, ref = "up", refx = ref_x, flash = 1, blink = k % 2 == 0)
            k += 1
        for i in range(3):
            frame(down = down_x, ref = "down", refx = ref_x, count = str(n + 1), flash = 1, blink = k % 2 == 0)
            k += 1
    if arcade:
        for i in range(8):
            frame(down = down_x, ref = "up", refx = ref_x, flash = 2, big = ("PINFALL!", 11, TEXT if i % 2 == 0 else TEXT_WHITE, CAB_RED))
    else:
        for i in range(3):
            frame(down = down_x, ref = "up", refx = ref_x, flash = 2)

    # Winner's pose. Arcade: WINNER in the HUD band and CONTINUE? 9..0 on the apron.
    win_banner = (a["banner"] if winner_is_a else b["banner"]) + " WINS!"
    n_win = 28 if arcade else 36
    for i in range(n_win):
        up = "up" if (i // 4) % 2 == 0 else "stand"
        extra = dict(down = down_x, banner = win_banner, flash = 4, ref = "up", refx = ref_x)
        if arcade:
            extra["winner"] = True
            extra["apron"] = "CONTINUE? " + str(9 - (i * 10) // n_win)
        if winner_is_a:
            extra["apose"] = up
        else:
            extra["bpose"] = up
        frame(**extra)

    return frames

def render_match(a, b, winner_is_a, rng, salt, show_crowd, arcade):
    frames = build_match(a, b, winner_is_a, rng, arcade)
    cache = {}

    def sprite(wr, pose, flip):
        key = wr["name"] + pose + str(flip)
        if key not in cache:
            cache[key] = compose(wr, pose, flip)
        return cache[key]

    a_down = lying(a, True)  # the loser's head points away from the winner
    b_down = lying(b, False)
    ref_up = ref_sprite(REF_KNEEL_UP, True)
    ref_dn = ref_sprite(REF_KNEEL_DOWN, True)
    ref_up_l = ref_sprite(REF_KNEEL_UP, False)
    ref_dn_l = ref_sprite(REF_KNEEL_DOWN, False)
    attract_start = rng_int(rng, len(ROSTER))

    out = []
    for i in range(len(frames)):
        f = frames[i]
        g = new_grid()

        screen = f.get("screen")
        if screen == "attract":
            draw_attract(g, f["si"], salt, attract_start)
            out.append(flush(g))
            continue
        if screen == "versus":
            draw_versus(g, f["si"], salt, a, b)
            out.append(flush(g))
            continue

        if show_crowd and not arcade:
            draw_crowd(g, i, salt, f["flash"])
        draw_ring(g)

        down = f.get("down")
        if down != None:
            # The loser is flat on the mat with the ref kneeling behind him;
            # the winner stands where he dropped him.
            lie = b_down if winner_is_a else a_down
            ref = f.get("ref")
            if ref != None:
                rs = ref_up if winner_is_a else ref_up_l
                if ref == "down":
                    rs = ref_dn if winner_is_a else ref_dn_l
                blit(g, rs, f["refx"], MAT_Y - 10 - 6)
                if f.get("count") != None:
                    # Count pops above the ref's head on a black card.
                    dx = max(1, min(W - 6, f["refx"] + 4))
                    rect(g, dx - 1, 7, 7, 9, BLACK)
                    digit5(g, dx, 8, f["count"], TEXT_WHITE)
            blit(g, lie, down, MAT_Y - len(lie) - f.get("bounce", 0))
            if winner_is_a:
                blit(g, sprite(a, f["apose"], False), f["ax"], FLOOR_Y)
            else:
                blit(g, sprite(b, f["bpose"], True), f["bx"], FLOOR_Y)
        elif f.get("lie") != None:
            # Mid-slam: the loser is horizontal in the winner's hands.
            lie = b_down if winner_is_a else a_down
            wpose = f.get("wpose", "stand")
            if winner_is_a:
                blit(g, sprite(a, wpose, False), f["ax"], FLOOR_Y)
            else:
                blit(g, sprite(b, wpose, True), f["bx"], FLOOR_Y)
            blit(g, lie, f["lie"][0], f["lie"][1])
        else:
            blit(g, sprite(a, f["apose"], False), f["ax"], FLOOR_Y + f.get("ay", 0))
            blit(g, sprite(b, f["bpose"], True), f["bx"], FLOOR_Y + f.get("by", 0))
            sp = f.get("spark")
            if sp != None:
                draw_spark(g, sp[0], sp[1], False)
        for sp in f.get("sparks", []):
            draw_spark(g, sp[0], sp[1], f.get("big_spark", False))

        if arcade:
            if f.get("winner"):
                rect(g, 0, 0, W, 7, BLACK)
                text7_c(g, W // 2, 0, "WINNER", TEXT if (i // 3) % 2 == 0 else TEXT_WHITE, CAB_RED)
            else:
                blink = f.get("blink", False)
                draw_hud(g, a, b, f["hp"][0], f["hp"][1], f["clock"], blink and not winner_is_a, blink and winner_is_a)
            big = f.get("big")
            if big != None:
                text7_c(g, W // 2, big[1], big[0], big[2], big[3])
            apron = f.get("apron")
            if apron != None:
                rect(g, 0, MAT_Y, W, H - MAT_Y, BLACK)
                text_c(g, W // 2, MAT_Y, apron, TEXT_WHITE)
        elif f["banner"] != None:
            draw_banner(g, f["banner"], TEXT)
        out.append(flush(g))
    return out

# ---------------------------------------------------------------------------
# Parade: the roster walks across the ring
# ---------------------------------------------------------------------------

PARADE_N = 3  # wrestlers per render
PARADE_GAP = 26  # px between them

def render_parade(salt, show_crowd, start):
    """A line of wrestlers walks right to left across the ring; the banner
    names whoever is nearest the middle."""
    out = []
    picks = [ROSTER[(start + k) % len(ROSTER)] for k in range(PARADE_N)]
    walk = [[compose(wr, "walk1", True), compose(wr, "walk2", True)] for wr in picks]
    total = W + PARADE_GAP * (PARADE_N - 1) + 20
    for i in range(total):
        g = new_grid()
        if show_crowd:
            draw_crowd(g, i, salt, 1)
        draw_ring(g)
        nearest = None
        best = W
        for k in range(PARADE_N):
            x = W - i + PARADE_GAP * k
            if x > -20 and x < W:
                blit(g, walk[k][(i // 3) % 2], x, FLOOR_Y)
                d = abs(x + 10 - W // 2)
                if d < best:
                    best = d
                    nearest = picks[k]
        if nearest != None:
            name = nearest["name"] if text_w(nearest["name"]) <= W else nearest["banner"]
            draw_banner(g, name, TEXT)
        out.append(flush(g))
    return out

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def pick(value, rng, avoid):
    if value != "random":
        i = int(value)
        if i >= 0 and i < len(ROSTER):
            return i
    for _ in range(20):
        i = rng_int(rng, len(ROSTER))
        if i != avoid:
            return i
    return (avoid + 1) % len(ROSTER)

def main(config):
    mode = config.str("mode", "match")
    show_crowd = config.bool("crowd", True)
    arcade = config.bool("arcade", True)
    seed = int(time.now().unix) ^ random.number(0, 1000000)
    rng = rng_new(seed)
    salt = rng_int(rng, 100000)

    if config.str("debug", "") == "roster":
        frames = []
        for k in range(0, len(ROSTER), 3):
            for pose in ["stand", "up"]:
                g = new_grid()
                draw_ring(g)
                for j in range(3):
                    if k + j < len(ROSTER):
                        blit(g, compose(ROSTER[k + j], pose, j == 2), 1 + j * 21, FLOOR_Y)
                frames.append(flush(g))
            g = new_grid()
            draw_ring(g)
            for j in range(2):
                if k + j < len(ROSTER):
                    blit(g, lying(ROSTER[k + j], j == 0), 2 + j * 32, MAT_Y - 9)
            frames.append(flush(g))
        return render.Root(delay = 1000, child = render.Animation(children = frames))

    if mode == "parade":
        start = rng_int(rng, len(ROSTER))
        frames = render_parade(salt, show_crowd, start)
    else:
        ia = pick(config.str("wrestler1", "random"), rng, -1)
        ib = pick(config.str("wrestler2", "random"), rng, ia)
        winner = config.str("winner", "random")
        if winner == "1":
            winner_is_a = True
        elif winner == "2":
            winner_is_a = False
        else:
            winner_is_a = rng_int(rng, 2) == 0
        frames = render_match(ROSTER[ia], ROSTER[ib], winner_is_a, rng, salt, show_crowd, arcade)

    return render.Root(
        delay = FRAME_MS,
        show_full_animation = True,
        child = render.Animation(children = frames),
    )

def get_schema():
    return schema.Schema(
        version = "1",
        fields = [
            schema.Dropdown(
                id = "mode",
                name = "Mode",
                desc = "A full match, or the roster walking across the ring.",
                icon = "gamepad",
                default = "match",
                options = [
                    schema.Option(display = "Match", value = "match"),
                    schema.Option(display = "Parade", value = "parade"),
                ],
            ),
            schema.Dropdown(
                id = "wrestler1",
                name = "Wrestler 1",
                desc = "Left corner.",
                icon = "user",
                default = "random",
                options = roster_options(),
            ),
            schema.Dropdown(
                id = "wrestler2",
                name = "Wrestler 2",
                desc = "Right corner.",
                icon = "user",
                default = "random",
                options = roster_options(),
            ),
            schema.Dropdown(
                id = "winner",
                name = "Winner",
                desc = "Who gets the three count.",
                icon = "trophy",
                default = "random",
                options = [
                    schema.Option(display = "Random", value = "random"),
                    schema.Option(display = "Wrestler 1", value = "1"),
                    schema.Option(display = "Wrestler 2", value = "2"),
                ],
            ),
            schema.Toggle(
                id = "arcade",
                name = "Arcade screens",
                desc = "Insert-coin and versus cards, health bars, FIGHT! / PINFALL! flashes and a continue countdown. Off for the plain crowd-and-banner version.",
                icon = "coins",
                default = True,
            ),
            schema.Toggle(
                id = "crowd",
                name = "Crowd",
                desc = "Crowd and flash bulbs above the ring (parade mode, and matches with arcade screens off).",
                icon = "users",
                default = True,
            ),
        ],
    )
