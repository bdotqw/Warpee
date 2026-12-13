local addonName, ns = ...

local Theme = {}
ns.Theme = Theme

-- The word across the head of every window the addon draws. Three places set it -- the bags, once at build
-- and again where the header measures itself against the money band, and the settings window -- and it is
-- the addon's own name, so it reads the same in every language and never goes through ns.L.
ns.TITLE = "WARPEE"

local SHARED = {
  emptyLine  = { 0.271, 0.310, 0.380, 1.00 },
  overlay    = { 0.949, 0.957, 0.973, 1.00 },
  text       = { 0.914, 0.925, 0.945, 1.00 },
  dim        = { 0.604, 0.639, 0.690, 1.00 },
  faint      = { 0.392, 0.427, 0.482, 1.00 },
  azure      = { 0.435, 0.706, 0.831, 1.00 },
  -- The two inks that name things, one per level. `band` is structure: the group heading over a band of
  -- sections, the largest word on the page and the only one in capitals, in a cool steel. `ink` is content:
  -- every section caption below it and the two list heads (Favorites, Recent) above them, in a warm sand.
  -- The sand carries real chroma (0.70, hue 42): at 0.30 it came out beige with a blush, a colour nobody
  -- would call sand, and every caption on the page went dusty with it; at 0.55 it was still drab beside a
  -- gold accent, because the accent's own chroma is around there -- 0.70 is what reads as the palette's
  -- gold on the warm themes while staying a name on the cold ones.
  -- Two levels told apart by temperature rather than by loudness, which is what the accent could not do: it
  -- is the most saturated ink in a palette, and set ten times on one page it became the page's noise (reef's
  -- measures 3.3:1 on its own panel, meadow's 4.1, the class-colour theme's class blue 4.4), so a caption had
  -- to be looked for instead of read. The accent is a state now -- hover, active, the title, the wash -- and
  -- never a heading. Both inks are set at 5.5:1 against panelHi, the lightest plate a name can stand on, and
  -- not against bg or panel: the skinned themes paint the client's stone over the panel, a capture of the bags
  -- measured that stone #514942, and an ink picked against panel alone read at 3.4:1 there -- fine in the
  -- arithmetic and dim on the screen, which is how the first pass of this went wrong. The 5.5 is a real 5.5
  -- on the stone, above the 4.5 a small caption needs and level with dim, so a caption leads its cells
  -- without outshouting the names in them. Each theme carries its own pair, a step apart like its azure,
  -- rather than fourteen thresholds computed at run time. Neither lands near an item quality hue (0.35 and
  -- further), so HeadingInk's lift never fires on them and stays the guard for anything chromatic.
  band       = { 0.490, 0.621, 0.771, 1.00 },
  ink        = { 0.769, 0.579, 0.136, 1.00 },
  reagent    = { 0.353, 0.804, 0.616, 1.00 },
  -- The two inks of the client's extra containers: a bronze-gold for the quiver or ammo pouch and a soft
  -- violet for the keyring, each naming one container wherever it stands -- the caption over its run and the
  -- ring on its cells read as one thing. Both are measured against the kit the way the coin ink is: no nearer
  -- than 0.23 to any theme's palette in use as a line or a fill, and far above every slot's own fill, so a
  -- ring of theirs never reads as a bare cell's edge. The warm themes take a deeper bronze (and blood a
  -- coppery one) below, where a bright gold would sit on top of the theme's own accent.
  ammo       = { 0.769, 0.604, 0.333, 1.00 },
  keys       = { 0.608, 0.510, 0.835, 1.00 },
  -- The currency row's own ink: one colour for every tracked currency, so a ring on that row never reads as
  -- an item quality (the grid's language two rows above), as the reagent mint (a meaning of its own), as
  -- the hover accent or as the danger red. A muted steel-blue, measured against the whole kit: its nearest
  -- chromatic quality colour is 0.45 away, its nearest accent hue (nord's cyan) 0.39 -- the closest the
  -- palette lets anything get -- and the black keyline inside the ring keeps the line readable on a pale
  -- coin icon. It is shared on purpose: fourteen hand-tuned values would drift apart.
  coin       = { 0.460, 0.530, 0.660, 1.00 },
  gaugeHi    = { 0.878, 0.451, 0.420, 1.00 },
  -- The one red in the kit: the colour the rule chips paint "Not" with (|cffe64d4d), shared so the
  -- category/divider delete cross can read as the same "this removes/negates" red in every theme.
  -- dangerHi is that red lifted toward white for hover, the way accentInk lifts the accent.
  danger     = { 0.902, 0.302, 0.302, 1.00 },
  dangerHi   = { 0.941, 0.581, 0.581, 1.00 },
  worn       = { 0.353, 0.780, 1.000, 1.00 },
  gone       = { 0.902, 0.678, 0.325, 1.00 },
}

Theme.THEMES = {
  midnight = { label = "Midnight",
    bg = { 0.051, 0.049, 0.086, 0.96 }, panel = { 0.090, 0.086, 0.153, 1 },
    panelHi = { 0.141, 0.137, 0.235, 1 }, slot = { 0.059, 0.055, 0.102, 1 },
    stroke = { 0.188, 0.180, 0.294, 1 }, strokeSoft = { 0.145, 0.141, 0.227, 1 },
    accent = { 0.918, 0.706, 0.325, 1 }, accentInk = { 0.965, 0.835, 0.596, 1 },
    text = { 0.925, 0.918, 0.949, 1 }, dim = { 0.643, 0.627, 0.694, 1 },
    band = { 0.490, 0.621, 0.771, 1 }, ink = { 0.769, 0.579, 0.136, 1 },
    faint = { 0.435, 0.420, 0.494, 1 }, emptyLine = { 0.322, 0.259, 0.408, 1 },
    azure = { 0.451, 0.667, 0.902, 1 }, reagent = { 0.353, 0.804, 0.616, 1 },
    ammo = { 0.702, 0.510, 0.255, 1 } },
  void = { label = "Void",
    bg = { 0.020, 0.020, 0.024, 0.97 }, panel = { 0.047, 0.051, 0.059, 1 },
    panelHi = { 0.095, 0.105, 0.122, 1 }, slot = { 0.024, 0.027, 0.031, 1 },
    stroke = { 0.155, 0.175, 0.195, 1 }, strokeSoft = { 0.096, 0.106, 0.120, 1 },
    accent = { 0.353, 0.851, 0.878, 1 }, accentInk = { 0.588, 0.925, 0.941, 1 },
    text = { 0.902, 0.918, 0.933, 1 }, dim = { 0.588, 0.616, 0.647, 1 },
    band = { 0.436, 0.581, 0.747, 1 }, ink = { 0.719, 0.541, 0.127, 1 },
    faint = { 0.376, 0.400, 0.427, 1 }, emptyLine = { 0.224, 0.243, 0.267, 1 },
    azure = { 0.376, 0.596, 0.910, 1 }, reagent = { 0.416, 0.855, 0.573, 1 } },
  blood = { label = "Blood",
    bg = { 0.086, 0.035, 0.043, 0.96 }, panel = { 0.153, 0.055, 0.067, 1 },
    panelHi = { 0.250, 0.110, 0.120, 1 }, slot = { 0.092, 0.038, 0.045, 1 },
    stroke = { 0.360, 0.150, 0.165, 1 }, strokeSoft = { 0.260, 0.105, 0.115, 1 },
    accent = { 0.949, 0.320, 0.520, 1 }, accentInk = { 0.973, 0.600, 0.680, 1 },
    text = { 0.949, 0.910, 0.910, 1 }, dim = { 0.706, 0.627, 0.627, 1 },
    band = { 0.497, 0.626, 0.774, 1 }, ink = { 0.776, 0.584, 0.137, 1 },
    faint = { 0.494, 0.427, 0.427, 1 }, emptyLine = { 0.337, 0.239, 0.243, 1 },
    azure = { 0.847, 0.588, 0.353, 1 }, reagent = { 0.400, 0.827, 0.612, 1 },
    -- This palette's own azure is already a sand-gold, so the bronze goes coppery to stay its own thing.
    ammo = { 0.659, 0.471, 0.231, 1 } },
  nord = { label = "Nord",
    bg = { 0.086, 0.098, 0.129, 0.96 }, panel = { 0.149, 0.169, 0.216, 1 },
    panelHi = { 0.204, 0.231, 0.290, 1 }, slot = { 0.114, 0.129, 0.165, 1 },
    stroke = { 0.271, 0.306, 0.380, 1 }, strokeSoft = { 0.208, 0.235, 0.294, 1 },
    accent = { 0.320, 0.870, 0.790, 1 }, accentInk = { 0.600, 0.940, 0.880, 1 },
    text = { 0.882, 0.902, 0.937, 1 }, dim = { 0.639, 0.678, 0.745, 1 },
    band = { 0.625, 0.721, 0.831, 1 }, ink = { 0.869, 0.685, 0.256, 1 },
    faint = { 0.451, 0.490, 0.561, 1 }, emptyLine = { 0.310, 0.349, 0.427, 1 },
    azure = { 0.400, 0.549, 0.729, 1 }, reagent = { 0.545, 0.831, 0.729, 1 } },
  forest = { label = "Forest",
    bg = { 0.043, 0.086, 0.063, 0.96 }, panel = { 0.086, 0.157, 0.118, 1 },
    panelHi = { 0.135, 0.235, 0.175, 1 }, slot = { 0.059, 0.114, 0.082, 1 },
    stroke = { 0.190, 0.330, 0.240, 1 }, strokeSoft = { 0.125, 0.227, 0.165, 1 },
    accent = { 0.878, 0.702, 0.416, 1 }, accentInk = { 0.937, 0.827, 0.627, 1 },
    text = { 0.906, 0.929, 0.914, 1 }, dim = { 0.635, 0.686, 0.651, 1 },
    band = { 0.595, 0.699, 0.818, 1 }, ink = { 0.858, 0.658, 0.193, 1 },
    faint = { 0.443, 0.494, 0.459, 1 }, emptyLine = { 0.243, 0.337, 0.278, 1 },
    azure = { 0.400, 0.670, 0.940, 1 }, reagent = { 0.451, 0.878, 0.812, 1 },
    ammo = { 0.702, 0.510, 0.255, 1 } },
  nightbloom = { label = "Nightbloom",
    bg = { 0.075, 0.043, 0.106, 0.96 }, panel = { 0.137, 0.086, 0.192, 1 },
    panelHi = { 0.192, 0.134, 0.262, 1 }, slot = { 0.076, 0.058, 0.100, 1 },
    stroke = { 0.224, 0.176, 0.294, 1 }, strokeSoft = { 0.180, 0.150, 0.230, 1 },
    accent = { 0.910, 0.545, 0.835, 1 }, accentInk = { 0.949, 0.769, 0.918, 1 },
    text = { 0.925, 0.886, 0.957, 1 }, dim = { 0.686, 0.627, 0.757, 1 },
    band = { 0.509, 0.635, 0.779, 1 }, ink = { 0.787, 0.592, 0.139, 1 },
    faint = { 0.478, 0.427, 0.553, 1 }, emptyLine = { 0.310, 0.276, 0.392, 1 },
    azure = { 0.400, 0.667, 0.941, 1 }, reagent = { 0.400, 0.870, 0.690, 1 },
    -- A shade deeper than the shared violet: this palette's secondary ink is itself a pale lilac.
    keys = { 0.588, 0.471, 0.871, 1 } },
  blizzard = { label = "Blizzard", skin = "blizzard",
    bg = { 0.114, 0.110, 0.106, 0.95 }, panel = { 0.169, 0.165, 0.157, 1 },
    panelHi = { 0.298, 0.286, 0.267, 1 }, slot = { 0.129, 0.125, 0.118, 1 },
    stroke = { 0.451, 0.404, 0.325, 1 }, strokeSoft = { 0.361, 0.325, 0.267, 1 },
    accent = { 0.859, 0.651, 0.325, 1 }, accentInk = { 0.937, 0.831, 0.588, 1 },
    text = { 0.965, 0.949, 0.906, 1 }, dim = { 0.741, 0.718, 0.663, 1 },
    band = { 0.734, 0.802, 0.880, 1 }, ink = { 0.909, 0.781, 0.482, 1 },
    faint = { 0.545, 0.522, 0.475, 1 },
    emptyLine = { 0.300, 0.280, 0.250, 1.00 },
    azure = { 0.478, 0.729, 0.906, 1 }, reagent = { 0.353, 0.804, 0.616, 1 },
    ammo = { 0.702, 0.510, 0.255, 1 } },
  blizzardflat = { label = "Blizzard Flat", skin = "blizzardflat",
    bg = { 0.055, 0.053, 0.050, 0.95 }, panel = { 0.141, 0.137, 0.129, 1 },
    panelHi = { 0.243, 0.235, 0.220, 1 }, slot = { 0.110, 0.106, 0.100, 1 },
    stroke = { 0.302, 0.290, 0.263, 1 }, strokeSoft = { 0.278, 0.267, 0.243, 1 },
    accent = { 0.918, 0.741, 0.404, 1 }, accentInk = { 0.961, 0.867, 0.647, 1 },
    text = { 0.949, 0.945, 0.937, 1 }, dim = { 0.741, 0.733, 0.714, 1 },
    band = { 0.634, 0.728, 0.836, 1 }, ink = { 0.872, 0.694, 0.276, 1 },
    faint = { 0.525, 0.518, 0.498, 1 }, emptyLine = { 0.278, 0.271, 0.255, 1 },
    azure = { 0.478, 0.729, 0.906, 1 }, reagent = { 0.353, 0.804, 0.616, 1 },
    ammo = { 0.702, 0.510, 0.255, 1 } },
  -- Named for what the accent does rather than for a place: it follows the player's class. Still a name,
  -- not a label: theme names stay in English in every language (see themeLabel in Options.lua).
  flatdark = { label = "Class color", classAccent = true,
    bg = { 0.060, 0.060, 0.060, 0.940 }, panel = { 0.100, 0.100, 0.100, 1.000 },
    panelHi = { 0.160, 0.160, 0.160, 1.000 }, slot = { 0.100, 0.100, 0.100, 1.000 },
    stroke = { 0.330, 0.330, 0.330, 1.000 }, strokeSoft = { 0.220, 0.220, 0.220, 1.000 },
    accent = { 0.090, 0.520, 0.820, 1.000 }, accentInk = { 0.350, 0.650, 0.950, 1.000 },
    text = { 0.900, 0.900, 0.900, 1.000 }, dim = { 0.600, 0.600, 0.600, 1.000 },
    band = { 0.508, 0.635, 0.779, 1.000 }, ink = { 0.786, 0.592, 0.139, 1.000 },
    faint = { 0.400, 0.400, 0.400, 1.000 }, emptyLine = { 0.230, 0.230, 0.230, 1.000 },
    azure = { 0.090, 0.520, 0.820, 1.000 }, reagent = { 0.400, 0.800, 0.600, 1.000 } },
  abyss = { label = "Abyss",
    bg = { 0.012, 0.055, 0.071, 0.96 }, panel = { 0.024, 0.098, 0.129, 1 },
    panelHi = { 0.062, 0.180, 0.224, 1 }, slot = { 0.008, 0.050, 0.070, 1 },
    stroke = { 0.100, 0.260, 0.310, 1 }, strokeSoft = { 0.070, 0.195, 0.238, 1 },
    accent = { 0.949, 0.420, 0.350, 1 }, accentInk = { 0.973, 0.680, 0.600, 1 },
    text = { 0.878, 0.910, 0.925, 1 }, dim = { 0.576, 0.643, 0.678, 1 },
    band = { 0.517, 0.641, 0.783, 1 }, ink = { 0.795, 0.598, 0.140, 1 },
    faint = { 0.376, 0.443, 0.478, 1 }, emptyLine = { 0.110, 0.271, 0.322, 1 },
    azure = { 0.340, 0.660, 0.920, 1 }, reagent = { 0.353, 0.804, 0.667, 1 } },
  harbor = { label = "Harbor",
    bg = { 0.105, 0.135, 0.185, 0.960 }, panel = { 0.148, 0.190, 0.258, 1.000 },
    panelHi = { 0.210, 0.265, 0.350, 1.000 }, slot = { 0.098, 0.138, 0.192, 1.000 },
    stroke = { 0.230, 0.330, 0.450, 1.000 }, strokeSoft = { 0.180, 0.260, 0.355, 1.000 },
    accent = { 0.920, 0.740, 0.450, 1.000 }, accentInk = { 0.960, 0.830, 0.600, 1.000 },
    text = { 0.950, 0.960, 0.990, 1.000 }, dim = { 0.680, 0.720, 0.790, 1.000 },
    band = { 0.684, 0.765, 0.858, 1.000 }, ink = { 0.891, 0.737, 0.380, 1.000 },
    faint = { 0.500, 0.550, 0.630, 1.000 }, emptyLine = { 0.260, 0.340, 0.430, 1.000 },
    azure = { 0.220, 0.620, 0.880, 1.000 }, reagent = { 0.350, 0.720, 0.550, 1.000 } },
  velvet = { label = "Velvet",
    bg = { 0.130, 0.075, 0.105, 0.960 }, panel = { 0.195, 0.115, 0.158, 1.000 },
    panelHi = { 0.280, 0.175, 0.230, 1.000 }, slot = { 0.160, 0.094, 0.130, 1.000 },
    stroke = { 0.380, 0.205, 0.300, 1.000 }, strokeSoft = { 0.300, 0.170, 0.240, 1.000 },
    accent = { 0.920, 0.750, 0.450, 1.000 }, accentInk = { 0.960, 0.840, 0.600, 1.000 },
    text = { 0.950, 0.920, 0.940, 1.000 }, dim = { 0.720, 0.650, 0.690, 1.000 },
    band = { 0.582, 0.690, 0.812, 1.000 }, ink = { 0.853, 0.646, 0.165, 1.000 },
    faint = { 0.530, 0.460, 0.510, 1.000 }, emptyLine = { 0.310, 0.220, 0.270, 1.000 },
    azure = { 0.420, 0.620, 0.900, 1.000 }, reagent = { 0.400, 0.780, 0.550, 1.000 } },
  meadow = { label = "Meadow",
    bg = { 0.095, 0.135, 0.085, 0.960 }, panel = { 0.140, 0.195, 0.125, 1.000 },
    panelHi = { 0.190, 0.260, 0.170, 1.000 }, slot = { 0.115, 0.160, 0.102, 1.000 },
    stroke = { 0.210, 0.350, 0.190, 1.000 }, strokeSoft = { 0.165, 0.275, 0.150, 1.000 },
    accent = { 0.880, 0.420, 0.250, 1.000 }, accentInk = { 0.940, 0.630, 0.460, 1.000 },
    text = { 0.930, 0.950, 0.910, 1.000 }, dim = { 0.680, 0.730, 0.670, 1.000 },
    band = { 0.645, 0.736, 0.840, 1.000 }, ink = { 0.876, 0.703, 0.298, 1.000 },
    faint = { 0.500, 0.550, 0.490, 1.000 }, emptyLine = { 0.240, 0.330, 0.220, 1.000 },
    azure = { 0.500, 0.600, 0.880, 1.000 }, reagent = { 0.400, 0.800, 0.580, 1.000 },
    -- Lifted a little away from this palette's own azure, which is the nearest violet in the kit.
    keys = { 0.690, 0.545, 0.929, 1.000 } },
  reef = { label = "Reef",
    bg = { 0.004, 0.144, 0.157, 0.960 }, panel = { 0.059, 0.186, 0.199, 1.000 },
    panelHi = { 0.130, 0.255, 0.270, 1.000 }, slot = { 0.035, 0.133, 0.145, 1.000 },
    stroke = { 0.073, 0.342, 0.365, 1.000 }, strokeSoft = { 0.090, 0.250, 0.270, 1.000 },
    accent = { 0.793, 0.309, 0.459, 1.000 }, accentInk = { 0.822, 0.477, 0.565, 1.000 },
    text = { 0.919, 0.948, 0.951, 1.000 }, dim = { 0.611, 0.663, 0.668, 1.000 },
    band = { 0.634, 0.728, 0.836, 1.000 }, ink = { 0.872, 0.694, 0.277, 1.000 },
    faint = { 0.389, 0.454, 0.460, 1.000 }, emptyLine = { 0.150, 0.300, 0.310, 1.000 },
    azure = { 0.350, 0.600, 0.900, 1.000 }, reagent = { 0.353, 0.804, 0.616, 1.000 } },
}
Theme.THEME_ORDER = { "blizzard", "blizzardflat", "flatdark", "midnight", "nightbloom",
                      "void", "nord", "harbor", "abyss", "forest",
                      "velvet", "meadow", "reef", "blood" }
Theme.LIGHT = {}

function Theme:IsLight()
  local c = self.colors.bg
  return (c and (c[1] + c[2] + c[3]) > 1.5) and true or false
end

Theme.colors = {}
function Theme:Apply(name)
  local t = self.THEMES[name] or self.THEMES.midnight
  local c = {}
  for k, v in pairs(SHARED) do c[k] = v end
  for k, v in pairs(t) do
    if k ~= "label" and k ~= "skin" and k ~= "classAccent" then c[k] = v end
  end
  if t.classAccent then
    local _, cls = UnitClass("player")
    local col = cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
    if col then
      c.accent = { col.r, col.g, col.b, 1 }
      c.accentInk = { col.r + (1 - col.r) * 0.45, col.g + (1 - col.g) * 0.45, col.b + (1 - col.b) * 0.45, 1 }
    end
  end
  if not c.deep then c.deep = c.bg end
  self.colors = c
  self.skin = t.skin or "flat"
  self.active = self.THEMES[name] and name or "midnight"
end
Theme:Apply("midnight")

local WHITE = [[Interface\Buttons\WHITE8x8]]
Theme.WHITE = WHITE

local physH = 768
local function refreshPhys()
  local _, h = GetPhysicalScreenSize()
  if h and h > 0 then physH = h end
end
refreshPhys()

-- The one place a failure in the addon's own code can be said out loud. A pcall keeps one broken paint
-- from taking the window with it, but an error nobody ever sees is a bug nobody can fix, and the passes
-- that swallow theirs are the ones a theme or a profile change runs -- the hardest to reproduce by
-- hand. The label names the pass, the message goes to the chat frame, and it is said once per label
-- and message: a paint that breaks on every frame must not fill the chat frame with the same line, while
-- a *different* failure under the same label still earns its own line. `label` may be nil, in which case
-- the callee names itself -- which is what the guild bank's try() helper relies on, since it is handed
-- both the addon's own dress passes and Blizzard's frame methods.
--
-- Nothing is said unless something failed: the guard is silent on a pass that works, and one line of chat
-- on one that does not. Guarded passes and said lines share one cap, GUARD_LIMIT, which is also what stops
-- a loop failing with fresh text on every pass from growing the record without bound -- past it the guard
-- stops both saying and remembering for the rest of the session, having already said the first lines that
-- matter.

local GUARD_LIMIT = 20
local guardSaid, guardCount = {}, 0

local function guardLine(name, err)
  print("|cffd9a85fWarpee|r |cffffffff" .. name .. " failed: " .. tostring(err) .. "|r")
end

-- The tail of a source path: the game hands over the addon file whole, and a line of chat is no place for
-- it. Capped, since a path the client reports under some other form must not push the message off screen.
local function guardWhere(src)
  local s = tostring(src or ""):match("[^\\/]*$")
  if not s or s == "" then s = "?" end
  if #s > 32 then s = s:sub(-32) end
  return s
end

function ns.Guard(label, fn, ...)
  if type(fn) ~= "function" then return end
  local ok, err = pcall(fn, ...)
  if ok then return end
  -- A caller that passes its own word for the pass gets it said; one that hands the function over alone gets
  -- where it was written, which is what the guild bank's try() helper needs: its call sites pass closures as
  -- often as named functions, and a closure called through pcall carries no name to read. One of the game's
  -- own carries no line either, and says so instead of pointing at itself.
  local name = label
  if type(name) ~= "string" and debug and debug.getinfo then
    local d = debug.getinfo(fn, "S")
    local line = d and (tonumber(d.linedefined) or 0)
    if line > 0 then name = guardWhere(d.short_src) .. ":" .. line end
  end
  if type(name) ~= "string" then name = "a game call" end
  local key = name .. "|" .. tostring(err)
  if guardSaid[key] then return end
  if guardCount >= GUARD_LIMIT then return end
  guardSaid[key] = true
  guardCount = guardCount + 1
  guardLine(name, err)
end

function ns.PixelUnit(region)
  local s = (region or UIParent):GetEffectiveScale()
  if not s or s <= 0 then s = 1 end
  return (768 / physH) / s
end

function ns.PX(region, n)
  n = n or 1
  local s = (region or UIParent):GetEffectiveScale()
  if not s or s <= 0 then s = 1 end
  if PixelUtil and PixelUtil.GetNearestPixelSize then
    local ok, v = pcall(PixelUtil.GetNearestPixelSize, n, s, 1)
    if ok and v and v > 0 then return v end
  end
  -- One pixel's length is ns.PixelUnit's answer: the fallback is written once, not twice.
  local unit = ns.PixelUnit(region)
  return math.max(1, math.floor(n / unit + 0.5)) * unit
end

-- A length in whole physical pixels: the count every snap works in, so the epsilon that decides a value
-- sitting exactly on a half pixel lives in one place. SnapValue, SnapEven, SnapOdd and SnapScroll each
-- carried their own rounding, and only one of them nudged the exact half -- so a box and the offset that
-- placed it could disagree by a whole pixel.
local function pixelCount(unit, v)
  if not unit or unit <= 0 then return tonumber(v) or 0 end
  return math.floor((tonumber(v) or 0) / unit + 0.5 + 0.001)
end

function ns.SnapValue(region, v)
  local unit = ns.PixelUnit(region)
  return pixelCount(unit, v) * unit
end

function ns.SnapSize(frame, w, h)
  w = tonumber(w) or 0
  h = tonumber(h) or w
  if PixelUtil and PixelUtil.SetSize then
    if pcall(PixelUtil.SetSize, frame, w, h, 1, 1) then return end
  end
  frame:SetSize(ns.SnapValue(frame, w), ns.SnapValue(frame, h))
end

function ns.SnapPoint(frame, point, rel, relPoint, x, y)
  x, y = tonumber(x) or 0, tonumber(y) or 0
  if PixelUtil and PixelUtil.SetPoint then
    if pcall(PixelUtil.SetPoint, frame, point, rel, relPoint, x, y) then return end
  end
  frame:SetPoint(point, rel, relPoint, ns.SnapValue(frame, x), ns.SnapValue(frame, y))
end

function ns.SnapEven(region, v)
  local px = ns.PixelUnit(region)
  local n = math.max(2, pixelCount(px, v))
  if n % 2 == 1 then n = n + 1 end
  return n * px
end

function ns.SnapOdd(region, v)
  local px = ns.PixelUnit(region)
  local n = math.max(3, pixelCount(px, v))
  if n % 2 == 0 then n = n + 1 end
  return n * px
end

function ns.PixelFloor(region, v)
  v = tonumber(v) or 0
  if v == 0 then return 0 end
  local px = ns.PixelUnit(region)
  local n = v / px
  n = (v > 0) and math.floor(n + 0.001) or math.ceil(n - 0.001)
  return n * px
end

function ns.NoPixelSnap(obj)
  if not obj then return obj end
  if obj.SetSnapToPixelGrid then pcall(obj.SetSnapToPixelGrid, obj, false) end
  if obj.SetTexelSnappingBias then pcall(obj.SetTexelSnappingBias, obj, 0) end
  return obj
end

function ns.SetInside(obj, anchor, inset, insetY)
  anchor = anchor or obj:GetParent()
  local x = ns.PixelFloor(anchor, inset or 1)
  local y = ns.PixelFloor(anchor, insetY or inset or 1)
  obj:ClearAllPoints()
  ns.NoPixelSnap(obj)
  obj:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, -y)
  obj:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -x, y)
  return obj
end

local pixelJobs = setmetatable({}, { __mode = "k" })
function ns.PixelJob(obj, fn, key)
  local list = pixelJobs[obj]
  if not list then list = {}; pixelJobs[obj] = list end
  list[key or "job"] = fn
  fn(obj)
  return obj
end

function ns.SnapBox(frame, w, h, even)
  frame.wpeBoxW, frame.wpeBoxH = w, h
  frame.wpeBoxEven = even and true or nil
  return ns.PixelJob(frame, function(x)
    local fit = x.wpeBoxEven and ns.SnapEven or ns.SnapValue
    if x.wpeBoxW then
      local cur = x:GetWidth() or 0
      if x.wpeSetW and cur > 0 and math.abs(cur - x.wpeSetW) > 0.5 then x.wpeBoxW = cur end
      x.wpeSetW = fit(x, x.wpeBoxW)
      x:SetWidth(x.wpeSetW)
    end
    if x.wpeBoxH then
      local cur = x:GetHeight() or 0
      if x.wpeSetH and cur > 0 and math.abs(cur - x.wpeSetH) > 0.5 then x.wpeBoxH = cur end
      x.wpeSetH = fit(x, x.wpeBoxH)
      x:SetHeight(x.wpeSetH)
    end
    ns.AlignToScreen(x)
  end, "size")
end

-- A header icon (the gear, the bags, the sort arrow) is a texture centred in its button and scaled by
-- the GPU from a 128/64/16px source, so its symmetry depends on where its edges land. Sized in button-local
-- units and centred, the source lands half a pixel off the screen grid at some densities and the bilinear
-- scale smears the two sides unequally -- the gear came out with a three-pixel tooth on one side and two
-- on the other. This sizes the icon to a whole number of physical pixels and matches that count's parity
-- to the button's, so the centre anchor puts both edges on a boundary and the two sides scale alike.
-- NoPixelSnap stops the texture rounding itself a second, conflicting way.
function ns.SizeIcon(host, icon, pct, pctY)
  if not (host and icon and pct) then return end
  ns.NoPixelSnap(icon)
  local u = ns.PX(host, 1)
  if u <= 0 then return end
  local bw = math.max(2, math.floor((host.wpeBoxW or host:GetWidth() or 0) / u + 0.5))
  local bh = math.max(2, math.floor((host.wpeBoxH or host:GetHeight() or 0) / u + 0.5))
  local function fit(box, p)
    local target = box * p / 100
    local n = math.max(2, math.floor(target + 0.5))
    if n % 2 ~= box % 2 then                       -- match parity, keeping the size closest to target
      n = (math.abs((n - 1) - target) <= math.abs((n + 1) - target)) and (n - 1) or (n + 1)
    end
    if n < 2 then n = (box % 2 == 0) and 2 or 3 end
    -- A percentage above 100 asks for an icon wider than the button it is centred in. The parity is the
    -- button's already, so its own count is the largest that still fits; stepping down by two left the
    -- icon a size too big and hanging over the edges.
    if n > box then n = box end
    return n
  end
  icon:SetSize(fit(bw, pct) * u, fit(bh, pctY or pct) * u)
  icon:ClearAllPoints()
  icon:SetPoint("CENTER", host, "CENTER", 0, 0)
end

-- One cell size moves its box, its caption and its icon together: a size that reached only the box left the
-- icon drawn at the old one until something else happened to repaint the cell, and the three windows each
-- carried a byte-for-byte copy of this. The face is read every call, so a font change lands here too, and
-- the guard at the top skips the work when nothing moved, which matters when a relayout walks every cell.
function ns.SizeGlyph(btn, size)
  if not btn then return end
  local fp = ns.Fonts:Current()
  if btn.wpeBoxW == size and btn.wpeBoxH == size and btn.wpeFont == fp then return end
  btn.wpeFont = fp
  ns.SnapBox(btn, size, size)
  if btn.Text then btn.Text:SetFont(fp, math.max(16, math.floor(size * 0.74)), ns.OutlineFlags()) end
  if btn.icon and btn.iconPct then
    ns.SizeIcon(btn, btn.icon, btn.iconPct, btn.iconPctY)
  end
  btn:Repaint()
end

function ns.PixelLine(t, n, axis)
  t.wpePixelLine = true
  return ns.PixelJob(t, function(x)
    local v = ns.PX(x:GetParent(), n or 1)
    if axis == "w" then x:SetWidth(v) else x:SetHeight(v) end
  end, "line")
end

-- Caption fit, shared by the bags and the bank so the two windows truncate names the same way.
-- These were duplicated verbatim in Bags.lua and Bank.lua; they are pure (no secure frames,
-- deterministic), so they live here in the theme layer that both load after.

local ELLIPSIS = "\226\128\166" -- …

-- Byte offsets where each UTF-8 character starts, plus the string end, so a caption can be cut on a
-- character boundary and never split a multibyte glyph. CJK names carry no spaces to fall back on, so
-- the cut has to be per glyph, not per word. stops[k] is the byte length of the first k-1 chars.
function ns.CharStops(s)
  local stops, i, len = { 0 }, 1, #s
  while i <= len do
    local b = s:byte(i)
    local n = 1
    if b >= 240 then n = 4 elseif b >= 224 then n = 3 elseif b >= 192 then n = 2 end
    i = i + n
    stops[#stops + 1] = i - 1
  end
  return stops
end

-- A font string keeps the font it already wears. SetFont resolves the face and lays the string's glyphs out
-- again on every call, and at a ui scale that is not a whole number of pixels per point the run can land on
-- the neighbouring pixel after that re-layout: measured as every category caption, every group name and the
-- slot count stepping one pixel sideways on a pass that only moved an item. The written font is the one a
-- layout re-asks for on every pass, so it has to be told apart from a change of face, size or outline. The
-- client is asked what the string carries rather than a stamp kept here, because a skin, a profile or a
-- font change may set the face by another door; only a write that would change nothing is skipped.
function ns.FontOnce(fs, path, size, flags)
  if not (fs and path and size) then return end
  flags = flags or ""
  local havePath, haveSize, haveFlags = fs:GetFont()
  if havePath == path and haveSize == size and (haveFlags or "") == flags then return end
  fs:SetFont(path, size, flags)
  return fs
end

-- Fit a caption name into maxW pixels: the whole name when it clears, else the longest glyph prefix that
-- still fits once the ellipsis is appended. Binary search over the character boundaries, measured in the
-- label's own font so a font swap or resize re-cuts on the next layout.
-- `name or ""` guards a nil the way the bank copy did; the bags copy passed a caption that was always
-- a string, so taking the safer form loses nothing.
-- keepCase preserves localized and custom names instead of forcing capitals.
function ns.FitLabel(label, name, maxW, keepCase)
  local up = keepCase and (name or "") or ns.Upper(name or "")
  -- The same caption, cut against the same width and drawn in the same font, is not written again: a
  -- SetText on an unchanged string still makes the font string lay its glyphs out, and a pass that only
  -- moved an item stepped a category name one pixel sideways on that re-layout. The key carries the width
  -- the cut is measured against and the font it is drawn in, so a theme or a caption that really changed
  -- still goes through the measuring below.
  local f, fs, ff
  if label.GetFont then f, fs, ff = label:GetFont() end
  local fontKey = tostring(f) .. "\1" .. tostring(fs) .. "\1" .. tostring(ff)
  local key = tostring(maxW) .. "\1" .. (keepCase and "1" or "0") .. "\1" .. up .. "\1" .. fontKey
  if label.wpeFitKey == key then return label.wpeFitCut and true or false end
  -- The key names the width the caption was cut against, and in the grouped view that width moves on its
  -- own: a caption may reach half the gutter to the section beside it, and the section beside it changes
  -- width whenever a piece moves between categories. So a pass that only moved an item rewrote captions
  -- whose visible text did not change at all -- the reported "category names step one pixel and back".
  -- The room only matters through the answer it gives, so a room inside the answer's own range is not a
  -- rewrite: a whole name stays whole while the room still clears it, and a cut name keeps its cut while
  -- the room lies between the width the cut took and the width one more glyph would have asked for.
  if label.wpeFitName == up and label.wpeFitFont == fontKey then
    local took = label.wpeFitWidth or 0
    if not label.wpeFitCut then
      if maxW <= 0 or maxW >= took then
        label.wpeFitKey = key
        return false
      end
    elseif maxW >= (label.wpeFitLow or 0) and maxW < (label.wpeFitHigh or -1) then
      label.wpeFitKey = key
      return true
    end
  end
  local cut = false
  local low, high = 0, -1
  label:SetText(up)
  local took = label:GetStringWidth()
  if maxW > 0 and took > maxW then
    local stops = ns.CharStops(up)
    local lo, hi, best = 1, #stops - 1, 0
    -- `low` is the width of the cut that is kept and `high` the width one more glyph would need, so the cut
    -- is right for every room in between and the guard above can answer a drifting room without measuring.
    while lo <= hi do
      local mid = math.floor((lo + hi) / 2)
      label:SetText(up:sub(1, stops[mid + 1]) .. ELLIPSIS)
      local w = label:GetStringWidth()
      if w <= maxW then best, low = mid, w; lo = mid + 1 else high = w; hi = mid - 1 end
    end
    label:SetText(best == 0 and ELLIPSIS or (up:sub(1, stops[best + 1]) .. ELLIPSIS))
    -- The caption did not fit and was cut, so the caller can offer the whole name in a tooltip. Returned
    -- rather than read off IsTruncated(), which stays false here: the ellipsis is written by hand into a
    -- string that does fit, so the engine sees no truncation.
    cut = true
  end
  -- wpeFitWidth is the room the whole name asks for, kept so the guard above can tell "still clears" from
  -- "needs cutting" without measuring the string again on every pass; the two cut widths do the same for a
  -- caption that had to be shortened.
  label.wpeFitKey, label.wpeFitCut = key, cut
  label.wpeFitName, label.wpeFitFont = up, fontKey
  label.wpeFitWidth, label.wpeFitLow, label.wpeFitHigh = took, low, high
  return cut
end

-- A backdrop colour goes in through these two and nowhere else. The pixel job below
-- repaints a frame from wpeBg/wpeEdge after a scale or theme move, and a colour set by
-- another door would be lost on the next pass. Each writes the field and then calls the
-- frame's own method untouched: a method is a field like any other, and the guild bank
-- window is a guest we skin but do not own.
function ns.SetBg(f, r, g, b, a)
  if not f then return end
  f.wpeBg = { r, g, b, a }
  local wa = f.wpeWinA or 1
  if f.SetBackdropColor then f:SetBackdropColor(r, g, b, (a ~= nil and wa ~= 1) and (a * wa) or a) end
end

function ns.SetEdge(f, r, g, b, a)
  if not f then return end
  f.wpeEdge = { r, g, b, a }
  local wa = f.wpeWinA or 1
  if f.SetBackdropBorderColor then f:SetBackdropBorderColor(r, g, b, (a ~= nil and wa ~= 1) and (a * wa) or a) end
end

function ns.PixelBackdrop(frame, painter)
  if not frame.SetBackdrop then Mixin(frame, BackdropTemplateMixin) end
  if not frame.SetBackdrop then return frame end
  return ns.PixelJob(frame, function(x)
    if painter then painter(x); return end
    x:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = ns.PX(x) })
    local bgc = x.wpeBg or { Theme:C("panel") }
    local edc = x.wpeEdge or { Theme:C("stroke") }
    if x.SetBackdropColor then
      local wa = x.wpeWinA or 1
      x:SetBackdropColor(bgc[1], bgc[2], bgc[3], bgc[4] and (bgc[4] * wa) or nil)
    end
    if x.SetBackdropBorderColor then
      local wa = x.wpeWinA or 1
      x:SetBackdropBorderColor(edc[1], edc[2], edc[3], (edc[4] ~= nil and wa ~= 1) and (edc[4] * wa) or edc[4])
    end
  end, "backdrop")
end

-- The inert marker the grouped view leaves where an item just left: a cell-shaped gap that is
-- deliberately not a slot. The bags and the bank both draw one and they have to look the same, so it
-- is built here. A plain frame carrying no bag or slot id, with its own size and show handlers as the
-- only scripts on it, so a drop here lands nowhere and no click reaches a container. Pooled by the
-- caller.
function ns.CatHole(parent)
  local t = CreateFrame("Frame", nil, parent)
  local bg = t:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(t)
  local function paintBg(x) local r, g, b = Theme:C("faint"); x:SetColorTexture(r, g, b, 0.10 + 0.55 * (1 - Theme:WindowAlpha())) end
  paintBg(bg)
  Theme:Track(bg, paintBg)
  t.bg = bg
  -- The border hands its colour key to Theme:Rect instead of being tracked by hand. A keyless rect is
  -- left at full white until something recolours it and nothing here did, so the marker sat in a white
  -- box; a keyed one is painted on the spot and repainted on every theme change. The vertical edges
  -- take PixelLine's "w": the axis argument sets the side the points do not already fix, and a left or
  -- right edge given a height instead of a width is zero pixels wide and never draws at all.
  t.edges = {}
  for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
    local e = Theme:Rect(t, "emptyLine", "OVERLAY")
    if side == "TOP" then
      e:SetPoint("TOPLEFT", t, "TOPLEFT", 0, 0); e:SetPoint("TOPRIGHT", t, "TOPRIGHT", 0, 0)
    elseif side == "BOTTOM" then
      e:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 0, 0); e:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", 0, 0)
    elseif side == "LEFT" then
      e:SetPoint("TOPLEFT", t, "TOPLEFT", 0, 0); e:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 0, 0)
    else
      e:SetPoint("TOPRIGHT", t, "TOPRIGHT", 0, 0); e:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", 0, 0)
    end
    if side == "TOP" or side == "BOTTOM" then ns.PixelLine(e, 1) else ns.PixelLine(e, 1, "w") end
    t.edges[#t.edges + 1] = e
  end
  -- Two diagonal strokes, not a typed glyph (a "x" carries the label outline and side bearings and read
  -- as a fat letter). A diagonal has no pixel grid of its own, so the same 2px stroke reads as 2 or 3px
  -- depending on where the grid cuts it; markShift nudges the crossing by up to half a pixel so both arms
  -- read as 2px at every density step, scale and cell position. A move of (a, b) shifts the arms' pixel
  -- sums by a + b and their differences by a - b, so both readings are satisfied from one anchor.
  local MARK_PHASE = 0.25
  local function markShift(x)
    local s = x:GetEffectiveScale()
    local per = (s and s > 0) and (s * (physH / 768)) or 0
    local l, b = x:GetLeft(), x:GetBottom()
    if per <= 0 or not (l and b) then return 0, 0 end
    local cx, cy = l * per, b * per
    local ds = (MARK_PHASE - (cx + cy) % 1 + 0.5) % 1 - 0.5
    local dd = (MARK_PHASE - (cx - cy) % 1 + 0.5) % 1 - 0.5
    return ((ds + dd) / 2) / per, ((ds - dd) / 2) / per
  end
  t.mark = {}
  for i = 1, 2 do
    local d = t:CreateTexture(nil, "ARTWORK")
    -- The stroke needs a texture of its own: SetVertexColor only tints what is already there, so a bare
    -- CreateTexture tinted and nothing else draws nothing at all.
    d:SetColorTexture(1, 1, 1, 1)
    -- Snapping would take the phase nudge straight back: the engine rounds a region onto the grid, and a
    -- quarter pixel is rounded to nothing at the pixel-perfect scale and to the wrong quarter anywhere
    -- else, so markShift below would compute a correction that never reaches the screen. Nothing is lost
    -- by taking a diagonal stroke out of it — its edges are off the axes and carry no grid of their own.
    ns.NoPixelSnap(d)
    local function paint(x) local r, g, b = Theme:C("faint"); x:SetVertexColor(r, g, b, 0.85) end
    paint(d)
    Theme:Track(d, paint)
    d:SetPoint("CENTER", t, "CENTER", 0, 0)
    d.wpeAngle = math.rad(i == 1 and 45 or -45)
    t.mark[i] = d
  end
  local function markSize(x)
    local w, h = x:GetWidth(), x:GetHeight()
    if not (w and h) or w <= 0 or h <= 0 then return end
    -- Two physical pixels: a one pixel stroke rotated off the axes reads as a hairline and disappears
    -- against the plate.
    local len, px = math.sqrt(w * w + h * h) * 0.44, ns.PX(x, 2)
    local ox, oy = markShift(x)
    for i = 1, #x.mark do
      local d = x.mark[i]
      -- The phase nudge goes on every pass, not only on a size change: the hole is anchored anew by the
      -- layout each pass, so the same size can stand in a different place and read differently.
      d:SetPoint("CENTER", x, "CENTER", ox, oy)
      -- Size, then rotate: a rotated texture's geometry is built when the rotation is set, so rotating
      -- one that is still sizeless leaves it rotated about nothing.
      d:SetSize(len, px)
      d:SetRotation(d.wpeAngle)
    end
  end
  t:SetScript("OnSizeChanged", markSize)
  t:SetScript("OnShow", markSize)
  t.wpePaintBg = paintBg
  return t
end

function ns.SnapFrame(frame)
  local p, rel, rp, x, y = frame:GetPoint()
  if not p then return end
  frame:ClearAllPoints()
  frame:SetPoint(p, rel or UIParent, rp or p, ns.SnapValue(frame, x or 0), ns.SnapValue(frame, y or 0))
  ns.AlignToScreen(frame)
  local fp, _, frp, fx, fy = frame:GetPoint()
  return fp or p, frp or rp or p, fx or 0, fy or 0
end

-- The shift itself, in one place: both passes that round a rect onto the grid end the same way, and each
-- used to carry its own copy of this loop. `dx, dy` are the remainders of the rect's left and bottom edge,
-- `dw, dh` those of its size -- a point that names an edge takes that edge's remainder, a centred one takes
-- half the size's. Answers false when a point could not be read, leaving the frame untouched.
local function shiftPoints(frame, dx, dy, dw, dh)
  local n = frame:GetNumPoints()
  if n == 0 then return false end
  local pts = {}
  for i = 1, n do
    local p, rel, rp, x, y = frame:GetPoint(i)
    if not p then return false end
    pts[i] = { p, rel, rp, tonumber(x) or 0, tonumber(y) or 0 }
  end
  for i = 1, n do
    local t = pts[i]
    local p = t[1]
    if p:find("LEFT", 1, true) then t[4] = t[4] + dx
    elseif p:find("RIGHT", 1, true) then t[4] = t[4] + dx + dw
    else t[4] = t[4] + dx + dw / 2 end
    if p:find("TOP", 1, true) then t[5] = t[5] + dy + dh
    elseif p:find("BOTTOM", 1, true) then t[5] = t[5] + dy
    else t[5] = t[5] + dy + dh / 2 end
  end
  frame:ClearAllPoints()
  for i = 1, n do
    local t = pts[i]
    frame:SetPoint(t[1], t[2] or frame:GetParent(), t[3] or t[1], t[4], t[5])
  end
  return true
end

function ns.AlignToScreen(frame)
  if not (frame and frame.GetLeft and frame.GetNumPoints) then return end
  local s = frame:GetEffectiveScale()
  if not s or s <= 0 then return end
  local l, b = frame:GetLeft(), frame:GetBottom()
  if not (l and b) then return end
  local per = s * (physH / 768)
  if per <= 0 then return end
  local px, py = l * per, b * per
  local dx = (math.floor(px + 0.5) - px) / per
  local dy = (math.floor(py + 0.5) - py) / per
  if math.abs(dx) < 0.0005 and math.abs(dy) < 0.0005 then return end
  -- A move, not a resize: this pass only carries the rect onto the grid, and SnapRect is where the size's
  -- own remainders are corrected.
  shiftPoints(frame, dx, dy, 0, 0)
end

-- Move a region's rect onto the physical pixel grid: every edge is rounded to a whole pixel and the
-- points that name it move by the remainder, so the size absorbs the difference and the frame does not
-- slide off its neighbours. A backdrop border is only as sharp as the rect under it -- an edge between
-- two pixels is smeared over both -- and this is the one pass that puts a border there when the client
-- rounds nothing for us. Retail's engine snaps every frame itself; a client without SetSnapToPixelGrid
-- does not, and there an integer offset in ui units lands between pixels whenever the ui scale is not
-- the pixel-perfect one. On retail the deltas are zero and this returns without touching a point.
function ns.SnapRect(frame)
  if not (frame and frame.GetNumPoints and frame.GetLeft) then return end
  -- A scrolled viewport is rounded like any other rect, but its offset is held across the move and put back
  -- after it: this client drops the offset a scroll frame is holding when its points move, which is what
  -- made the character list move and come back on every wheel tick.
  local heldScroll = frame.GetVerticalScroll and frame:GetVerticalScroll()
  local s = frame:GetEffectiveScale()
  if not s or s <= 0 then return end
  local per = s * (physH / 768)
  if per <= 0 then return end
  if frame:GetNumPoints() == 0 then return end
  local l, b = frame:GetLeft(), frame:GetBottom()
  local w, h = frame:GetWidth(), frame:GetHeight()
  if not (l and b and w and h) then return end
  local function delta(v, size)
    local vp, sp = v * per, size * per
    return (math.floor(vp + 0.5) - vp) / per, (math.floor(sp + 0.5) - sp) / per
  end
  local dx, dw = delta(l, w)
  local dy, dh = delta(b, h)
  -- A fifty-fifth of a pixel is a settled layout, not a rounding error worth stirring: the callers run
  -- this on every refresh, and a frame already on the grid has to stay where it is.
  if math.abs(dx) < 0.02 / per and math.abs(dy) < 0.02 / per
     and math.abs(dw) < 0.02 / per and math.abs(dh) < 0.02 / per then return end
  if math.abs(dw) >= 0.02 / per then frame:SetWidth(w + dw) end
  if math.abs(dh) >= 0.02 / per then frame:SetHeight(h + dh) end
  if not shiftPoints(frame, dx, dy, dw, dh) then return end
  -- What the move dropped, handed straight back (see the note at the top of this pass).
  if heldScroll and heldScroll > 0 and frame.SetVerticalScroll then frame:SetVerticalScroll(heldScroll) end
  -- True says "this pass moved something": the caller needs it to tell a layout catching up from a window
  -- that keeps nudging itself (see SnapWindowSoon).
  return true
end

function ns.SnapScroll(sf, v)
  local unit = ns.PixelUnit(sf)
  local asked = math.max(0, pixelCount(unit, v)) * unit
  -- The same request has to get the same answer. The offset below is read off where the scroll child
  -- stands right now, and a held thumb asks for one value every frame: measure, move, measure again landed
  -- one pixel apart each time, so the whole page shook while the thumb was only being held (and a drag that
  -- paused did the same). Caching the pair against the request ends that; a request that actually changes
  -- still measures, so a page that grew or a window that moved is followed as before.
  if sf.wpeSnapIn ~= nil and sf.wpeSnapIn == asked then return sf.wpeSnapOut end
  local out = asked
  local child = sf.GetScrollChild and sf:GetScrollChild()
  if child then
    local top = child:GetTop()
    local s = child:GetEffectiveScale()
    if top and s and s > 0 then
      local per = s * (physH / 768)
      local py = top * per
      out = out + (py - math.floor(py + 0.5)) / per
    end
  end
  out = math.max(0, out)
  sf.wpeSnapIn, sf.wpeSnapOut = asked, out
  return out
end

-- Forget the answer a scroll frame cached for its last request: called where the child moved without a
-- scroll of its own (a page that grew, a window that was dragged), so the next request measures again.
function ns.SnapScrollForget(sf)
  if sf then sf.wpeSnapIn, sf.wpeSnapOut = nil, nil end
end

-- A second pass catches anchors resolved after layout without touching item templates or guest UI.
function ns.SnapWindow(frame, done)
  if not (frame and frame:IsShown()) or frame.wpeGuest or frame.wpePixelBusy then return end
  if frame.IsProtected and frame:IsProtected() then return end
  done = done or {}
  if done[frame] then return end
  done[frame] = true
  frame.wpePixelQ = nil
  frame.wpePixelBusy = true
  local targets, order, visited = {}, {}, {}
  local moved = false
  local function collect(parent, depth)
    if depth > 8 or parent.wpePixelSkip or parent.wpeGuest or not parent:IsShown() then return end
    if parent.IsProtected and parent:IsProtected() then return end
    if parent.holder or (parent.GetObjectType and parent:GetObjectType() == "ItemButton") then return end
    -- A boolean, not the marker table itself: fit() asks this for nil ("not collected yet") as well as for
    -- true, and a table in that field answers a different question than the one it looks like.
    targets[parent] = (parent == frame or parent.wpeEdge or parent.wpePixelRect
      or (parent.edges and parent.mark)) and true or false
    order[#order + 1] = parent
    -- Indexed where the client offers it: `{ parent:GetRegions() }` builds a fresh table for every frame on
    -- every walk, and a walk over an open window touches hundreds of them. The table form stays as the
    -- fallback for a frame that only answers GetRegions/GetChildren, which is what the tests stand in with.
    local canIndex = parent.GetNumRegions and parent.GetRegion
    if canIndex then
      local nr = parent:GetNumRegions()
      for i = 1, nr do
        local r = parent:GetRegion(i)
        if r and r:IsShown() then
          targets[r] = r.wpePixelLine or false
          if r.wpePixelLine then order[#order + 1] = r end
        end
      end
    elseif parent.GetRegions then
      for _, r in ipairs({ parent:GetRegions() }) do
        if r:IsShown() then
          targets[r] = r.wpePixelLine or false
          if r.wpePixelLine then order[#order + 1] = r end
        end
      end
    end
    local canWalk = parent.GetNumChildren and parent.GetChild
    if canWalk then
      for i = 1, parent:GetNumChildren() do
        local c = parent:GetChild(i)
        if c then collect(c, depth + 1) end
      end
    elseif parent.GetChildren then
      for _, c in ipairs({ parent:GetChildren() }) do collect(c, depth + 1) end
    end
  end
  local function fit(obj)
    if not obj or visited[obj] then return end
    visited[obj] = true
    if targets[obj] == nil then
      local owner = obj
      while owner and not owner.wpePixelWindow do owner = owner:GetParent() end
      if owner and owner ~= frame then ns.SnapWindow(owner, done) end
      return
    end
    fit(obj:GetParent())
    -- Creation order need not match anchor order: move the reference before its dependants.
    for i = 1, obj:GetNumPoints() do
      local _, rel = obj:GetPoint(i)
      fit(rel)
    end
    if targets[obj] then
      if ns.SnapRect(obj) then moved = true end
    end
  end
  collect(frame, 0)
  for _, obj in ipairs(order) do fit(obj) end
  frame.wpePixelBusy = nil
  -- How many snaps in a row have moved this window. One that keeps moving is not catching up: it is the
  -- window changing the size the hooks watch, and the next snap then finding it off-grid again. Two in a
  -- row is a normal layout settling; three with no snap in between that found nothing is a loop, and
  -- SnapWindowSoon spaces those out instead of walking the whole window every frame.
  if moved then
    frame.wpeSnapRepeat = (frame.wpeSnapRepeat or 0) + 1
    frame.wpeSnapMovedAt = GetTime()
  else
    frame.wpeSnapRepeat, frame.wpeSnapMovedAt = nil, nil
  end
end

-- How long a window that keeps nudging itself waits between snaps once it is clearly in a loop.
local SNAP_HOLD, SNAP_LOOP = 0.5, 3

function ns.SnapWindowSoon(frame)
  if not (frame and frame.wpePixelWindow and frame:IsShown()) or frame.wpePixelBusy or frame.wpePixelQ then return end
  -- The fault this guards against: a snapshot window was walked whole on every frame, each pass nudging it half
  -- a pixel, the nudge changing the size the OnSizeChanged hook watches, and that re-arming the snap -- every
  -- frame's budget spent on a window that never landed. A snap that found nothing to move keeps asking at once
  -- (that is still a wrong layout); one that has moved the window three times in a row without settling waits
  -- half a second.
  if (frame.wpeSnapRepeat or 0) >= SNAP_LOOP and frame.wpeSnapMovedAt
     and (GetTime() - frame.wpeSnapMovedAt) < SNAP_HOLD then
    return
  end
  frame.wpePixelQ = true
  C_Timer.After(0, function()
    if not frame.wpePixelQ then return end
    frame.wpePixelQ = nil
    ns.SnapWindow(frame)
  end)
end

function ns.PixelWindow(frame)
  if not frame or frame.wpePixelWindow or frame.wpeGuest or frame.wpeSkin then return frame end
  frame.wpePixelWindow = true
  frame:HookScript("OnShow", ns.SnapWindowSoon)
  frame:HookScript("OnSizeChanged", ns.SnapWindowSoon)
  frame:HookScript("OnDragStop", ns.SnapWindowSoon)
  ns.PixelJob(frame, ns.SnapWindowSoon, "window")
  return frame
end

-- The offset is snapped as a value, and the layout standing on it is snapped right after: a row placed on
-- the grid and a scroll left between two pixels are the two halves of one picture, and the window snap is
-- what finishes it. The value is SnapValue's rather than SnapScroll's: every row is placed at a whole-pixel
-- offset from the child, so the child's own origin is what has to stay on the grid. The viewport is snapped
-- with its offset handed back around the move -- see SnapRect.
function ns.ScrollPixels(sf, v, frame)
  local child = sf:GetScrollChild()
  if not child then return end
  local span = math.max(0, child:GetHeight() - sf:GetHeight())
  v = math.min(span, math.max(0, v or 0))
  local want = math.min(span, ns.SnapValue(sf, v))
  sf:SetVerticalScroll(want)
  ns.SnapWindowSoon(frame)
  -- The value it landed on, so a caller that has to hold it across a snap knows what to ask for rather
  -- than reading GetVerticalScroll back, which this client may already have dropped.
  return want
end

function ns.FitScrollThumb(thumb, bar, height, drop)
  ns.SnapRect(bar)
  local track = bar:GetHeight()
  height = math.min(track, ns.SnapValue(thumb, height))
  drop = math.min(math.max(0, track - height), ns.SnapValue(thumb, drop))
  ns.SnapSize(thumb, bar:GetWidth(), height)
  thumb:ClearAllPoints()
  ns.SnapPoint(thumb, "TOP", bar, "TOP", 0, -drop)
end

local function restoreFont(fs)
  if not (fs.GetFont and fs.SetFont) then return end
  local ok, path, size, flags = pcall(fs.GetFont, fs)
  if not ok or not path or not size or size <= 0 then return end
  pcall(fs.SetFont, fs, path, size, flags or "")
end

local function restoreRegions(frame, depth)
  if not frame or depth > 8 then return end
  if frame.GetRegions then
    for _, r in ipairs({ frame:GetRegions() }) do
      if r.GetObjectType and r:GetObjectType() == "FontString" then restoreFont(r) end
    end
  end
  if frame.GetChildren then
    for _, c in ipairs({ frame:GetChildren() }) do restoreRegions(c, depth + 1) end
  end
end

function ns.RestoreArt(frame)
  if frame then pcall(restoreRegions, frame, 0) end
end

local function restoreAll()
  if ns.Bags then
    ns.RestoreArt(ns.Bags.frame)
    ns.RestoreArt(ns.Bags.bagWindow)
  end
  if ns.Bank then ns.RestoreArt(ns.Bank.frame) end
  if ns.Options then ns.RestoreArt(ns.Options.frame) end
  if ns.CharPicker then ns.RestoreArt(ns.CharPicker.frame) end
  ns.RestoreArt(_G.WarpeeDropdown)
  ns.RestoreArt(_G.WarpeeMinimapButton)
  ns.RestoreArt(_G.WarpeeTip)
  ns.RestoreArt(_G.WarpeeGoldTip)
  if InCombatLockdown and InCombatLockdown() then return end
  if Theme.Restyle then ns.Guard("Theme:Restyle", Theme.Restyle, Theme, Theme.active) end
end

function ns.RefreshPixels()
  refreshPhys()
  for obj, list in pairs(pixelJobs) do
    for _, fn in pairs(list) do ns.Guard("pixel job", fn, obj) end
  end
  if ns.CloseDropdown then ns.Guard("dropdown close", ns.CloseDropdown) end
  local quiet = not (InCombatLockdown and InCombatLockdown())
  if ns.Bags then
    if ns.Bags.frame then ns.SnapFrame(ns.Bags.frame) end
    if ns.Bags.bagWindow then ns.SnapFrame(ns.Bags.bagWindow) end
    if quiet and ns.Bags.frame and ns.Bags.frame:IsShown() and ns.Bags.Layout then ns.Bags:Layout() end
  end
  if ns.Bank then
    if ns.Bank.frame then ns.SnapFrame(ns.Bank.frame) end
    if quiet and ns.Bank.frame and ns.Bank.frame:IsShown() and ns.Bank.Refresh then ns.Bank:Refresh() end
  end
  if ns.Options then
    if ns.Options.frame then ns.SnapFrame(ns.Options.frame) end
    if ns.Options.ReflowPages then ns.Options:ReflowPages() end
  end
  if ns.Pocket and ns.Pocket.frame then
    ns.SnapFrame(ns.Pocket.frame)
    if quiet and ns.Pocket.frame:IsShown() and ns.Pocket.Refresh then ns.Pocket:Refresh() end
  end
  restoreAll()
end

-- The scale is watched by events alone. UI_SCALE_CHANGED and DISPLAY_SIZE_CHANGED are
-- registered in Core.lua, a scale cvar arrives by CVAR_UPDATE, and the two hooks below
-- catch an addon that sets the scale straight. The events cover every path to the same two
-- numbers; a poll that never stops would pay every frame for a case it could not name.
local pending = false
local lastRun = 0

local function runRefresh()
  pending = false
  lastRun = (GetTime and GetTime()) or 0
  ns.Guard("pixel refresh", ns.RefreshPixels)
  -- RefreshPixels restores the art once, at the end of its own run. The frames it
  -- restyled are laid out again a frame or two later, so a second restore goes out
  -- behind them, covering both waves.
  if C_Timer and C_Timer.After then
    C_Timer.After(0.1, restoreAll)
  else
    restoreAll()
  end
end

function ns.ScaleChanged()
  if pending then return end
  pending = true
  if C_Timer and C_Timer.After then
    local now = (GetTime and GetTime()) or 0
    C_Timer.After(math.max(0, lastRun + 0.2 - now), runRefresh)
  else
    runRefresh()
  end
end

hooksecurefunc(UIParent, "SetScale", function() ns.ScaleChanged() end)
if UIParent.SetIgnoreParentScale then
  hooksecurefunc(UIParent, "SetIgnoreParentScale", function() ns.ScaleChanged() end)
end

function Theme:C(name)
  local c = self.colors[name]
  local r, g, b, a = c[1], c[2], c[3], c[4]
  return r, g, b, a
end

function Theme:IconTint()
  local c = self.colors.icontint
  if c then return c[1], c[2], c[3], c[4] or 1 end
  return self:C("text")
end

function Theme:Thumb()
  local c = self.colors.thumb
  if c then return c[1], c[2], c[3], c[4] or 1 end
  return self:C("accentInk")
end

function Theme:Hex(name)
  local c = self.colors[name]
  local r, g, b = c[1], c[2], c[3]
  return string.format("%02x%02x%02x", r * 255 + 0.5, g * 255 + 0.5, b * 255 + 0.5)
end

local tracked = setmetatable({}, { __mode = "k" })
local function track(obj, fn) tracked[obj] = fn; return obj end
Theme.Track = function(_, obj, fn) return track(obj, fn) end

-- Three lists, one per thing the theme has to reach after the fact.
-- WINDOWS holds every window the addon draws, so the transparency option reaches a window built after its
-- last pass as well as the ones that stood when it ran; ART_FRAMES holds the windows a skin has drawn art
-- for, which is also the only kind whose art may be built lazily; PLATES holds the plate each window stands
-- its items on, so the plate option is one walk rather than a call per window.
local WINDOWS = setmetatable({}, { __mode = "k" })
local ART_FRAMES = setmetatable({}, { __mode = "k" })
local PLATES = setmetatable({}, { __mode = "k" })

function Theme:Restyle(name)
  self:Apply(name)
  for obj, fn in pairs(tracked) do ns.Guard("theme paint", fn, obj) end
  if ns.Bags and ns.Bags.Restyle then ns.Bags:Restyle() end
  if ns.Bank and ns.Bank.Restyle then ns.Bank:Restyle() end
  if ns.GuildBankSkin and ns.GuildBankSkin.Restyle then ns.GuildBankSkin:Restyle() end
  -- The cheap list measures its header and its insets from the theme on every paint, so a switch has to ask it
  -- for one: a textured band leaves a gap behind when its art goes, and a thicker skin has to push the rows in.
  if ns.Cheap and ns.Cheap.Restyle then ns.Cheap:Restyle() end
  local P = ns.CharPicker
  if P and P.frame and P.frame:IsShown() and P.Paint then P:Paint(true) end
  if ns.Profiles and ns.Profiles.ApplySkin then ns.Profiles:ApplySkin() end
  self:ApplyGridAlpha()
  self:ApplyWindowAlpha()
  if ns.Options and ns.Options.ReflowPages then ns.Options:ReflowPages() end
  -- The search-words sheet places its own header per skin, so it has to be refilled here: the repaint
  -- above moves its art to the new theme but leaves the numbers the last fill chose, and a sheet left
  -- open across a switch then showed the old theme's offsets until it was closed and reopened.
  if ns.RefreshSearchWords then ns.RefreshSearchWords() end
  for frame in pairs(WINDOWS) do ns.SnapWindowSoon(frame) end
end

function Theme:GridAlpha()
  local def = self:SkinDef()
  if def and def.gridAlpha ~= nil then return def.gridAlpha end
  local a = WarpeeDB and tonumber(WarpeeDB.gridAlpha)
  if a == nil then return 0 end
  return a
end

-- Whole-window transparency, one value for every window the addon draws. The settings, the profiles panel and
-- the two pickers stay solid -- see windowAlphaOf below -- since they are the addon's own control panels.
function Theme:WindowAlpha()
  local v = WarpeeDB and tonumber(WarpeeDB.transparency) or 0
  if v < 0 then v = 0 elseif v > 1 then v = 1 end
  return 1 - v
end

-- Where the plate stops at the top, and which frame it rides. The plate is the extra surface the
-- items stand on, laid over the window's own background, and it covers the window from top to bottom
-- -- header, grid and footer alike -- rather than leaving the window's background showing as a band
-- around it.
--
-- Where it is mounted is what keeps a skin's art alive. A skin draws pieces of its own: the band
-- across the top, the frame's edges and corners, the hairline under the band. Those live on the art
-- frame, which sits below the window, and a texture on the window beats every texture of a lower
-- frame whatever layer it is on -- so a plate riding the window paints them out. In a skin the plate
-- is therefore mounted on the art frame, above the body texture the skin fills with and under
-- everything the skin lays over it. A theme without a skin has no such pieces, so there the plate
-- rides the window itself. What it keeps off either way is the header strip a skin draws for itself.
-- The window's own background stays under the plate: the option adds surface, it never takes the
-- background away.
-- Above the body (BACKGROUND 0 or below) and under the band (3) and its hairline (4).
local PLATE_SUBLEVEL = 2

function Theme:PlateTop(frame)
  local def = self:SkinDef()
  if not def then return 0 end
  -- Only a window that draws a band keeps the room for it. A guest never draws one: the guild bank is the
  -- game's own frame, and the skin lays its art over it but no header (HeaderBand answers no guest). Held
  -- down by the measurement anyway, the plate stopped short of the top and left the window's own surface
  -- standing above it -- a second tone over a window that has to read as one.
  if frame and frame.wpeGuest then return 0 end
  -- The band is measured, not guessed: a window hands its own height to HeaderBand when it draws one,
  -- and the plate has to stop under the hairline that closes it off.
  if def.band then
    -- A window whose art was never built draws no band either, so there is nothing to stop under.
    if frame and not frame.wpeArt then return 0 end
    local h = (frame and frame.wpeBandH) or def.band
    return h + (frame and ns.PX(frame) or 0)
  end
  -- A skin that keeps no band keeps its title strip only where it draws that art. A window whose art was
  -- never built has no strip standing at its top, so a plate held down by the measurement would leave a
  -- band of the window's own background over it -- a second tone where it reads as one surface.
  if frame and not frame.wpeArt then return 0 end
  return def.inset or 0
end

-- Where a skin leaves the frame open, measured from the skin's own fill: the plain panel's surface
-- does not reach the frame's edges, and its border is drawn inside the frame over the band that is
-- left. A plate spanning the frame would paint there and read as spilling out of the window, so the
-- plate keeps to the fill instead. A skin that fills the frame, one whose fill is hidden, and every
-- theme without a skin keep the whole window -- except where the skin names a border width, which the
-- fill is never allowed to undercut. The art can sit off-centre, so each side is asked for on its own.
local PLATE_INSET_MAX = 24

local function surfaceInsets(frame, host, declared)
  local bg = host ~= frame and host.Bg
  if not (bg and bg.GetRect and bg:IsShown()) then return declared, declared, declared end
  local fl, fb, fw = frame:GetRect()
  local bl, bb, bw = bg:GetRect()
  if not (fl and bl and fw and bw) then return declared, declared, declared end
  -- Both rects are in the same coordinate space, so the differences are the offsets the plate wants.
  -- Rounded down to the pixel grid the window is laid out on: a plate edge between pixels would read
  -- as a faint second line beside the border, and rounding down rather than to the nearest pixel
  -- keeps the plate inside the border instead of a sliver over it.
  -- A skin can also say how wide its border is, and that is the floor here: a fill that reaches the
  -- frame's edge would otherwise measure zero and leave the plate riding over the border again.
  local low = declared > 0 and ns.PixelFloor(frame, declared) or 0
  local function edge(v)
    if v <= 0.001 or v > PLATE_INSET_MAX then return low end
    return math.max(ns.PixelFloor(frame, v), low)
  end
  return edge(bl - fl), edge((fl + fw) - (bl + bw)), edge(bb - fb)
end

-- A window that stays solid ignores the transparency. The settings, the profiles panel and the two pickers
-- are the addon's own control surfaces: the pass below fades a window's own surface but not the tabs, rows,
-- fields and buttons standing on it, so on them it left solid pieces on a see-through body -- worse than
-- either extreme, and the settings is the window the slider itself lives in. The settings and the profiles
-- panel ask for no plate either: the plate is the surface behind the items, and there are none there. The
-- two pickers keep theirs, since their rows stand on it.
local function windowAlphaOf(frame)
  if frame and frame.wpeSolid then return 1 end
  return Theme:WindowAlpha()
end

-- Fits one window's plate and hands it the current opacity, so where the plate reaches and how
-- solid it is can never drift apart. The art of a skin is built lazily, so it is asked for here the
-- same way Theme:WindowArt asks for it.
function Theme:FitPlate(plate, frame)
  if not (plate and frame) then return end
  local def = self:SkinDef()
  -- Asked for only where the window's art is the theme's to build: a guest the skin does not dress with art
  -- of its own (the guild bank) must never have a window art dropped over the game's frame.
  if def and not frame.wpeArt and ART_FRAMES[frame] and self.RefreshArt then self:RefreshArt(frame) end
  local host = (def and frame.wpeArt) or frame
  local onArt = host ~= frame
  if plate:GetParent() ~= host then plate:SetParent(host) end
  plate:SetDrawLayer("BACKGROUND", onArt and PLATE_SUBLEVEL or 1)
  local left, right, bottom = surfaceInsets(frame, host, (def and def.border) or 0)
  plate:ClearAllPoints()
  plate:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -self:PlateTop(frame))
  plate:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -right, bottom)
  plate:SetAlpha(self:GridAlpha() * windowAlphaOf(frame))
end

-- A plate a window hands in: the bags, the bank and the pocket lay theirs out with the grid and hand it in
-- here, so the two options below reach it without those three having to know about the slider at all. The
-- plate is fitted again whenever its window comes up: a window that sizes itself while hidden has no edges
-- to measure until then, and a spot measured on the old size leaves the surface short of the border.
function Theme:TrackPlate(frame, plate)
  if not (frame and plate) then return end
  PLATES[frame] = plate
  frame.wpePlate = plate
  if not frame.wpePlateHook and frame.HookScript then
    frame.wpePlateHook = true
    frame:HookScript("OnShow", function(s) Theme:FitPlateOf(s) end)
  end
  return plate
end

-- A plate for a window with no grid of its own: the bag-slots window, the search-words sheet, the two side
-- panels (the character and currency pickers) and the guild bank. Called after the window's own Panel and
-- art, so the plate knows which of them it rides. The settings and the profiles panel are not here: they are control panels with no
-- items to stand on a plate.
function Theme:Plate(frame)
  if not frame then return nil end
  local plate = PLATES[frame]
  if plate then return plate end
  plate = self:Rect(frame, "panel", "BACKGROUND")
  plate:SetDrawLayer("BACKGROUND", 1)
  self:TrackPlate(frame, plate)
  self:FitPlate(plate, frame)
  return plate
end

-- The plate of one window back over the surface it stands on. A window calls this after it has sized
-- itself; the OnShow hook above is the other way in.
function Theme:FitPlateOf(frame)
  local plate = frame and PLATES[frame]
  if plate then self:FitPlate(plate, frame) end
  return plate
end

function Theme:ApplyGridAlpha()
  -- Every plate in the addon from one list, so a window that is not a grid of cells is covered as well as
  -- the three that are. A plate riding a skin's art has to be moved with the art it stands on, and only the
  -- window can say where that is: a shown window is fitted here, a hidden one lays itself out, plate
  -- included, on its next show.
  for frame, plate in pairs(PLATES) do
    if frame:IsShown() then self:FitPlate(plate, frame)
    else plate:SetAlpha(self:GridAlpha() * windowAlphaOf(frame)) end
  end
  local P = ns.Pocket
  -- Which frame the plate rides follows the theme as well, and only the window can lay it out. The
  -- bags and the bank re-lay themselves on a restyle and pick it up there; the pocket has no restyle
  -- pass and would keep the art frame of the theme just left -- which the switch itself tears down,
  -- taking the plate with it -- so a theme move asks it for a layout here. Compared by skin, not by
  -- whether one is in use: two skins rebuild the art just as a skin and its absence do.
  -- A pocket held by a picker returns through Show, not Open, so it needs the layout while hidden too.
  if self.plateSkin ~= nil and self.plateSkin ~= self.skin then
    if P and P.gridBg and P.frame and (P.frame:IsShown() or P.hidden) then P:Layout() end
    if P and P.picksFrame and P.picksFrame:IsShown() then P:PickPaint() end
  end
  self.plateSkin = self.skin
end

-- One window's surface at the transparency in force: its own background, its border, and the art a skin
-- draws for it. The value is kept on the frame because ns.SetBg and ns.SetEdge multiply by it, so a colour
-- painted after this pass -- a theme switch, a slider move -- comes out at the same transparency instead of
-- going solid again.
local function applyWindowAlpha(frame)
  if not frame then return end
  local a = windowAlphaOf(frame)
  frame.wpeWinA = a
  local art = frame.wpeArt
  if art and art.SetAlpha then art:SetAlpha(a) end
  local bg = frame.wpeBg
  if bg and bg[4] ~= nil and frame.SetBackdropColor then
    frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] * a)
  end
  local ed = frame.wpeEdge
  if ed and frame.SetBackdropBorderColor then
    frame:SetBackdropBorderColor(ed[1], ed[2], ed[3], (ed[4] ~= nil and a ~= 1) and (ed[4] * a) or ed[4])
  end
end

function Theme:ApplyWindowAlpha()
  -- Every window the addon draws, from one list: the bags, the bank, the pocket, the bag-slots window and the
  -- search-words sheet fade; the settings, the profiles panel and the two side panels are in the list too,
  -- kept solid by the flag they carry. The guild bank is the game's own frame and is handed in by its skin, so
  -- it is asked for here by name.
  for frame in pairs(WINDOWS) do applyWindowAlpha(frame) end
  applyWindowAlpha(_G.GuildBankFrame)
  local B, K = ns.Bags, ns.Bank
  local function repaintHoles(pool)
    if not pool then return end
    for i = 1, #pool do
      local t = pool[i]
      if t and t.wpePaintBg and t.bg then t.wpePaintBg(t.bg) end
    end
  end
  if B then repaintHoles(B.catHoles); repaintHoles(B.tHoles) end
  if K and K.state then
    for _, st in pairs(K.state) do repaintHoles(st.catHoles); repaintHoles(st.tHoles) end
  end
  -- The plates follow both options, so the same walk is made here: a plate left at the surface it had before
  -- the slider moved would read as a rectangle of the old density inside a window that has gone see-through.
  for frame, plate in pairs(PLATES) do
    if frame:IsShown() then self:FitPlate(plate, frame)
    else plate:SetAlpha(self:GridAlpha() * windowAlphaOf(frame)) end
  end
end

-- Escape is the game's own key, not ours. A named frame only has to sit in
-- UISpecialFrames: the client's handler walks that whole list on one press and hides every
-- entry that is shown, so a single press still closes every Warpee window at once, the
-- frame's own OnHide carrying its cleanup, the bank's included. Asking for the keyboard
-- instead was the old shape, and it is the shape to avoid: a keyboard enabled frame that does
-- not propagate stops the WorldFrame from handling any binding, and the call that sets that
-- flag has been restricted for addons since 10.1.5,
-- so a window left holding it could not give the keyboard back until the fight ended.
function ns.EscClose(frame)
  if not frame or frame.wpeEsc then return frame end
  local name = frame.GetName and frame:GetName()
  if not (name and _G[name] == frame and type(UISpecialFrames) == "table") then return frame end
  frame.wpeEsc = true
  for i = 1, #UISpecialFrames do
    if UISpecialFrames[i] == name then return frame end
  end
  UISpecialFrames[#UISpecialFrames + 1] = name
  return frame
end

Theme.WINDOW_STRATA = "MEDIUM"
function Theme:Window(frame, escName)
  frame:SetFrameStrata(self.WINDOW_STRATA)
  frame:SetToplevel(true)
  if escName then ns.EscClose(frame) end
  self:WindowArt(frame)
  return frame
end

function Theme:Raise(frame)
  if frame and frame.Raise then frame:Raise() end
  local P = ns.CharPicker
  if P and P.frame and P.frame:IsShown() and P.frame ~= frame then
    local B, K = ns.Bags, ns.Bank
    if frame == (B and B.frame) or frame == (B and B.bagWindow)
      or frame == (K and K.frame) then
      P.frame:Raise()
    end
  end
end

function Theme:LiftArt(frame)
  local art = frame and frame.wpeArt
  if not art or art.wpeLifted then return end
  art.wpeLifted = { art:GetFrameStrata(), art:GetFrameLevel() }
  art:SetFrameStrata(frame:GetFrameStrata())
  art:SetFrameLevel(1)
end

function Theme:DropArt(frame)
  local art = frame and frame.wpeArt
  local s = art and art.wpeLifted
  if not (art and s) then return end
  art.wpeLifted = nil
  art:SetFrameStrata(s[1])
  art:SetFrameLevel(s[2])
end

function Theme:Rect(parent, colorKey, layer)
  local t = parent:CreateTexture(nil, layer or "ARTWORK")
  t:SetTexture(WHITE)
  if colorKey then
    t:SetVertexColor(self:C(colorKey))
    track(t, function(x) x:SetVertexColor(Theme:C(colorKey)) end)
  end
  return t
end

function Theme:Label(parent, size, colorKey, flags)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  -- Every label the addon draws is outlined, not thin: an outline holds its shape at any position,
  -- so text on a window mid-drag does not shimmer the way a bare glyph does, and it reads the same
  -- on light and dark. ns.OutlineFlags is the locale-safe source — "OUTLINE, SLUG" where SLUG is
  -- sound, plain "OUTLINE" on ruRU/CJK where SLUG would swap the face. A caller that passes its own
  -- flags (a deliberate thin readout, say) still gets exactly those.
  fs:SetFontObject(ns.Fonts:Object(size or 12, flags or ns.OutlineFlags()))
  local key = colorKey or "text"
  fs:SetTextColor(self:C(key))
  track(fs, function(x) x:SetTextColor(Theme:C(key)) end)
  return fs
end

function Theme:Title(parent, size, colorKey)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  fs:SetFontObject(ns.Fonts:Object(size or 15, ns.OutlineFlags()))
  local key = colorKey or "text"
  fs:SetTextColor(self:C(key))
  track(fs, function(x) x:SetTextColor(Theme:C(key)) end)
  return fs
end

function Theme:Shadow(fs, dark)
  local function paint(x)
    if not dark then
      local c = Theme.colors.shadow
      if c then x:SetShadowColor(c[1], c[2], c[3], c[4] or 0.85)
      else x:SetShadowColor(0, 0, 0, 0.85) end
    else x:SetShadowColor(0, 0, 0, 0.85) end
    x:SetShadowOffset(1, -1)
  end
  paint(fs)
  track(fs, paint)
  return fs
end

function Theme:Money(fs)
  if not fs then return end
  if self:IsLight() then
    fs:SetTextColor(1, 1, 1)
    fs:SetShadowColor(0, 0, 0, 0.85)
    fs:SetShadowOffset(1, -1)
  else
    fs:SetTextColor(self:C("text"))
    fs:SetShadowColor(0, 0, 0, 0)
  end
end

local TIP_BG   = [[Interface\Tooltips\UI-Tooltip-Background]]
local TIP_EDGE = [[Interface\Tooltips\UI-Tooltip-Border]]
local SLOT_ATLAS = "bags-item-slot64"
local ART_TEMPLATE = "DefaultPanelTemplate"
local ART_FALLBACK = "PortraitFrameTemplate"
local ART_HIDE = { "CloseButton", "PortraitContainer", "portrait", "PortraitFrame",
                   "Portrait", "TopTileStreaks", "Inset", "TitleBg" }

local function nineSlice(base)
  local function corner(name)
    return { layer = "OVERLAY", atlas = base .. "-Corner" .. name }
  end
  local function edge(prefix, name)
    return { layer = "OVERLAY", atlas = prefix .. base .. "-Edge" .. name,
             x = 0, y = 0, x1 = 0, y1 = 0 }
  end
  return {
    TopLeftCorner     = corner("TopLeft"),
    TopRightCorner    = corner("TopRight"),
    BottomLeftCorner  = corner("BottomLeft"),
    BottomRightCorner = corner("BottomRight"),
    TopEdge    = edge("_", "Top"),
    BottomEdge = edge("_", "Bottom"),
    LeftEdge   = edge("!", "Left"),
    RightEdge  = edge("!", "Right"),
  }
end

local FLAT_EDGE = nineSlice("OptionsFrame-NineSlice")
local EDGE_PIECES = { "TopLeftCorner", "TopRightCorner", "BottomLeftCorner",
                      "BottomRightCorner", "TopEdge", "BottomEdge", "LeftEdge", "RightEdge" }
local EDGE_HIDE = { "NineSlice", "TopLeftCorner", "TopRightCorner", "BotLeftCorner",
                    "BotRightCorner", "BottomLeftCorner", "BottomRightCorner",
                    "TopBorder", "BottomBorder", "LeftBorder", "RightBorder", "TitleBg" }

local SKINS = {
  -- inset is the strip a skin keeps for its own title band at the top; border is how far its art runs
  -- in from the frame's sides and bottom, where the frame's edge is art rather than window.
  blizzard     = { inset = 20, border = 4, grain = true, titleDrop = 10,
                   contentPad = { side = 8, top = 5, bottom = 8 } },
  blizzardflat = { inset = 4, drop = -5, edge = FLAT_EDGE, out = 14, band = 32,
                   bandAlpha = 0.80,
                   edgeTint = "stroke", plate = true, bodyGrain = 0.10, guestArt = true },
}

function Theme:SkinDef()
  return SKINS[self.skin or ""]
end

-- Forever's original panel needs room inside its rim; retail and flat skins keep their geometry.
function Theme:ContentPad(edge)
  local def = ns.IsForever and self:SkinDef()
  return (def and def.contentPad and def.contentPad[edge]) or 0
end

function Theme:Skinned()
  return SKINS[self.skin or ""] ~= nil
end

local atlasOK = {}

function Theme:SlotAtlas()
  local def = self:SkinDef()
  if not def then return nil end
  local name = def.slot or SLOT_ATLAS
  if atlasOK[name] == nil then
    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name)
    atlasOK[name] = (info ~= nil)
  end
  return atlasOK[name] and name or nil
end

local LOWER_STRATA = { TOOLTIP = "FULLSCREEN_DIALOG", FULLSCREEN_DIALOG = "DIALOG",
                       DIALOG = "HIGH", HIGH = "MEDIUM", MEDIUM = "LOW", LOW = "BACKGROUND" }

local function sinkArt(frame, art)
  local under = frame.wpeArtStrata or LOWER_STRATA[frame:GetFrameStrata() or ""] or "MEDIUM"
  art:SetFrameStrata(under)
  art:SetFrameLevel(1)
end

local function tintEdge(art, def)
  local edge = art.wpeEdge
  if not (edge and def.edgeTint) then return end
  local r, g, b = Theme:C(def.edgeTint)
  for _, piece in ipairs(EDGE_PIECES) do
    local part = edge[piece]
    if part and part.SetVertexColor then part:SetVertexColor(r, g, b) end
  end
end

local function dressEdge(art, def)
  for _, part in ipairs(EDGE_HIDE) do
    local region = art[part]
    if region and region.Hide then region:Hide() end
  end
  if art.wpeEdge ~= nil then return art.wpeEdge end
  local ok, edge = pcall(CreateFrame, "Frame", nil, art, "NineSliceCodeTemplate")
  if not ok or not edge then ok, edge = pcall(CreateFrame, "Frame", nil, art) end
  if not ok or not edge then art.wpeEdge = false; return false end
  local ox, oy = def.outX or def.out or 0, def.outY or def.out or 0
  edge:SetPoint("TOPLEFT", art, "TOPLEFT", -ox, oy)
  edge:SetPoint("BOTTOMRIGHT", art, "BOTTOMRIGHT", ox, -oy)
  edge:EnableMouse(false)
  for _, piece in ipairs(EDGE_PIECES) do
    if not edge[piece] then edge[piece] = edge:CreateTexture(nil, "OVERLAY") end
  end
  if NineSliceUtil and NineSliceUtil.ApplyLayout then
    pcall(NineSliceUtil.ApplyLayout, edge, def.edge)
  end
  art.wpeEdge = edge
  tintEdge(art, def)
  return edge
end

local function hideTitleBits(title)
  if not (title and title.GetRegions) then return end
  for _, r in ipairs({ title:GetRegions() }) do
    if r and r.Hide and r.SetTexture then r:Hide() end
  end
end

local function buildArt(frame, key, def)
  local cache = frame.wpeArts
  if not cache then cache = {}; frame.wpeArts = cache end
  if cache[key] ~= nil then return cache[key] end
  local ok, art = pcall(CreateFrame, "Frame", nil, frame, def.template or ART_TEMPLATE)
  if not ok or not art then
    ok, art = pcall(CreateFrame, "Frame", nil, frame, ART_FALLBACK)
  end
  if not ok or not art then return false end
  art:SetAllPoints(frame)
  art:EnableMouse(false)
  sinkArt(frame, art)
  for _, part in ipairs(ART_HIDE) do
    local region = art[part]
    if region then
      if region.EnableMouse then region:EnableMouse(false) end
      if region.Hide then region:Hide() end
    end
  end
  local title = art.TitleContainer
  if title then
    if title.TitleText then title.TitleText:SetText("") end
    hideTitleBits(title)
    if title.SetAlpha then title:SetAlpha(1) end
  end
  if def.body then
    local base = art:CreateTexture(nil, "BACKGROUND", nil, -8)
    base:SetTexture(WHITE)
    base:SetAllPoints(art)
    art.wpeBase = base
    local body = art:CreateTexture(nil, "BACKGROUND", nil, -7)
    if pcall(body.SetTexture, body, def.body, "REPEAT", "REPEAT") then
      body:SetHorizTile(true)
      body:SetVertTile(true)
      ns.SetInside(body, art, 2)
      art.wpeBody = body
    else
      body:Hide()
      art.wpeBody = false
    end
    if art.Bg then art.Bg:Hide() end
    if art.Center then art.Center:Hide() end
  end
  if def.plate then
    local plate = art:CreateTexture(nil, "BACKGROUND", nil, -8)
    plate:SetTexture(WHITE)
    plate:SetAllPoints(art)
    art.wpePlate = plate
    if art.Bg then
      if def.bodyGrain then
        art.Bg:ClearAllPoints()
        art.Bg:SetAllPoints(art)
      else
        art.Bg:Hide()
      end
    end
  end
  if def.edge then dressEdge(art, def) end
  cache[key] = art
  return art
end

local function dropForeignArt(frame, skin)
  local cache = frame.wpeArts
  if not cache then return end
  local stale = {}
  for key, other in pairs(cache) do
    if other and key ~= skin then stale[#stale + 1] = key end
  end
  for _, key in ipairs(stale) do
    local other = cache[key]
    cache[key] = nil
    if other then
      if other.wpeEdge and other.wpeEdge.Hide then pcall(other.wpeEdge.Hide, other.wpeEdge) end
      pcall(other.Hide, other)
      pcall(other.SetParent, other, nil)
    end
  end
end

function Theme:RefreshArt(frame)
  local def = self:SkinDef()
  if def then
    dropForeignArt(frame, self.skin)
    local art = buildArt(frame, self.skin, def)
    if art then
      sinkArt(frame, art)
      local a = (self.colors.bg and self.colors.bg[4]) or 1
      if art.wpeBase then
        art.wpeBase:SetVertexColor(self:C("bg"))
        art.wpeBase:SetAlpha(a)
        art.wpeBase:Show()
      end
      if art.wpeBody then
        art.wpeBody:SetVertexColor(self:C(def.bodyTint or "panel"))
        art.wpeBody:SetAlpha(a * (def.bodyAlpha or 1))
        art.wpeBody:Show()
      end
      if def.body then
        if art.Bg then art.Bg:Hide() end
        if art.Center then art.Center:Hide() end
      elseif art.wpePlate then
        local r, g, b = self:C("bg")
        art.wpePlate:SetVertexColor(r, g, b)
        art.wpePlate:SetAlpha(a)
        art.wpePlate:Show()
        if art.Bg and def.bodyGrain and not self:IsLight() then
          art.Bg:SetAlpha(a * def.bodyGrain)
          art.Bg:Show()
        elseif art.Bg then
          art.Bg:Hide()
        end
      elseif art.Bg then
        art.Bg:SetAlpha(a)
      end
      if not def.body and art.Center then art.Center:SetAlpha(a) end
      tintEdge(art, def)
      art:Show()
    end
    frame.wpeArt = art
    if art and frame.wpeWinA then art:SetAlpha(frame.wpeWinA) end
    if not frame.wpeGuest and (frame.wpeBandH or def.band) then self:HeaderBand(frame) end
    return art
  end
  dropForeignArt(frame, false)
  frame.wpeArt = nil
  if frame.wpeBand then frame.wpeBand:Hide() end
  if frame.wpeBandLine then frame.wpeBandLine:Hide() end
  return false
end

function Theme:WindowArt(frame)
  ART_FRAMES[frame] = true
  -- Registered on the way in: this is the one seam every window the addon draws goes through, the three
  -- grids and the bag-slots window included, so the transparency option can reach a window that was built
  -- after its last pass. The pass is applied straight away, so a window opens at the slider's own value.
  WINDOWS[frame] = true
  local fn = tracked[frame]
  if fn then fn(frame) else self:RefreshArt(frame) end
  applyWindowAlpha(frame)
  return frame
end

function Theme:HeaderBand(frame, height)
  if height then frame.wpeBandH = height end
  local def = self:SkinDef()
  local h = def and def.band and (frame.wpeBandH or def.band)
  local art = frame.wpeArt
  if not (h and h > 0 and art) then
    if frame.wpeBand then frame.wpeBand:Hide() end
    if frame.wpeBandLine then frame.wpeBandLine:Hide() end
    return
  end
  local a = (self.colors.bg and self.colors.bg[4]) or 1
  local band = frame.wpeBand
  if not band or band:GetParent() ~= art then
    band = art:CreateTexture(nil, "BACKGROUND", nil, 3)
    frame.wpeBand = band
  end
  if def.body and pcall(band.SetTexture, band, def.body, "REPEAT", "REPEAT") then
    band:SetHorizTile(true)
    band:SetVertTile(true)
  else
    band:SetTexture(WHITE)
  end
  band:ClearAllPoints()
  band:SetPoint("TOPLEFT", frame, "TOPLEFT")
  band:SetPoint("TOPRIGHT", frame, "TOPRIGHT")
  band:SetHeight(h)
  band:SetVertexColor(self:C(def.bandColor or "panelHi"))
  band:SetAlpha(a * (def.bandAlpha or 1))
  band:Show()
  local line = frame.wpeBandLine
  if not line or line:GetParent() ~= art then
    line = art:CreateTexture(nil, "BACKGROUND", nil, 4)
    line:SetTexture(WHITE)
    frame.wpeBandLine = line
  end
  line:ClearAllPoints()
  line:SetPoint("TOPLEFT", band, "BOTTOMLEFT")
  line:SetPoint("TOPRIGHT", band, "BOTTOMRIGHT")
  line:SetHeight(ns.PX(frame))
  line:SetVertexColor(self:C("stroke"))
  line:SetAlpha(a)
  line:Show()
  return h
end

local TITLE_STRIP = 20

function Theme:TopInset()
  local def = self:SkinDef()
  if not def then return 0 end
  return def.inset or TITLE_STRIP
end

function Theme:HeadDrop()
  local def = self:SkinDef()
  if not def then return 0 end
  return def.drop or 1
end

-- The pocket centers its title and close button in the top band on its own, and the
-- blizzard art puts that band lower than the plain themes draw it, so its skin says
-- how much further down the pair sits.
function Theme:TitleDrop()
  local def = self:SkinDef()
  return (def and def.titleDrop) or 0
end

function Theme:Panel(frame, bgKey, strokeKey, opaque)
  local bg, st = bgKey or "bg", strokeKey or "stroke"
  local function setBg(x)
    local r, g, b, a = Theme:C(bg)
    if opaque then a = 1 end
    ns.SetBg(x, r, g, b, a)
  end
  local function paint(x)
    if Theme:Skinned() then
      local def = Theme:SkinDef()
      local host = ART_FRAMES[x] or (x.wpeGuest and def and def.guestArt)
      local art = host and Theme:RefreshArt(x)
      if not art and x.wpeArt then x.wpeArt:Hide(); x.wpeArt = nil end
      if art then
        local tb = art.TitleBg
        if tb and tb.Hide then tb:Hide() end
        hideTitleBits(art.TitleContainer)
        if art.Bg then
          x:SetBackdrop(nil)
        else
          x:SetBackdrop({ bgFile = WHITE,
                          insets = { left = 4, right = 4, top = 4, bottom = 4 } })
          setBg(x)
        end
        return
      end
      x:SetBackdrop({ bgFile = TIP_BG, edgeFile = TIP_EDGE, tile = true, tileSize = 16,
                      edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
      setBg(x)
      ns.SetEdge(x, 1, 1, 1, 1)
      return
    end
    Theme:RefreshArt(x)
    x:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = ns.PX(x) })
    setBg(x)
    ns.SetEdge(x, Theme:C(st))
  end
  ns.PixelBackdrop(frame, paint)
  track(frame, paint)
  ns.PixelWindow(frame)
  return frame
end

ns.Fonts = {}
ns.Fonts.DEFAULT = "Friz Quadrata"
local MEDIA = [[Interface\AddOns\Warpee\Media\Fonts\]]
local GAME_FONT = [[Fonts\FRIZQT__.TTF]]

local function clientFont()
  local fo = _G.GameFontNormal
  local p = fo and fo.GetFont and fo:GetFont()
  if type(p) == "string" and p ~= "" then return p end
  return GAME_FONT
end

local SCRIPTS = {
  latin1 = {
    chars = { "ß", "ä", "ö", "ü", "ç", "é", "à", "ñ", "ó", "ã", "ì", "ÿ" },
  },
  cyrillic = {
    chars = { "\208\168", "\208\147", "\209\136", "\208\179", "\208\129", "\209\138" },
  },
  hangul = {
    chars = { "가", "한", "글", "자", "요" },
  },
  hanS = {
    chars = { "的", "是", "我", "你", "好" },
  },
  hanT = {
    chars = { "們", "個", "這", "沒", "麼" },
  },
}
local NEEDS = {
  deDE = "latin1", esES = "latin1", esMX = "latin1", frFR = "latin1",
  itIT = "latin1", ptBR = "latin1", ruRU = "cyrillic", koKR = "hangul",
  zhCN = "hanS", zhTW = "hanT",
}

local DECLARED, scriptOK, judging = {}, {}, {}
for k in pairs(SCRIPTS) do
  DECLARED[k], scriptOK[k], judging[k] = {}, {}, {}
end

local SHIPPED = {
  { name = "Rubik Bold",           file = "RubikBold.ttf",          has = { latin1 = true, cyrillic = true } },
  { name = "Russo One",            file = "RussoOne.ttf",           has = { latin1 = true, cyrillic = true } },
}
local BUILTIN = {
  { name = "Arial Narrow",  path = [[Fonts\ARIALN.TTF]] },
  { name = "Friz Quadrata", live = clientFont },
  { name = "Skurri",        path = [[Fonts\SKURRI.TTF]] },
  { name = "Morpheus",      path = [[Fonts\MORPHEUS.TTF]] },
}
for i = #SHIPPED, 1, -1 do
  local p = MEDIA .. SHIPPED[i].file
  local has = SHIPPED[i].has
  for k in pairs(SCRIPTS) do DECLARED[k][p] = has[k] and true or false end
  table.insert(BUILTIN, 1, { name = SHIPPED[i].name, path = p })
end
local function LSM() return _G.LibStub and _G.LibStub("LibSharedMedia-3.0", true) or nil end
do
  local m = LSM()
  if m and m.Register then
    for _, f in ipairs(SHIPPED) do m:Register("font", f.name, MEDIA .. f.file) end
  end
end

local needFilter

function ns.Fonts:List()
  local names, seen = {}, {}
  for _, f in ipairs(BUILTIN) do names[#names + 1] = f.name; seen[f.name] = true end
  local lsm = LSM()
  if lsm then
    for _, name in ipairs(lsm:List("font")) do
      if not seen[name] then names[#names + 1] = name; seen[name] = true end
    end
  end
  if needFilter then names = needFilter(names) end
  table.sort(names)
  return names
end

local function rawPath(name)
  for _, f in ipairs(BUILTIN) do
    if f.name == name then return f.live and f.live() or f.path end
  end
  local lsm = LSM()
  if lsm then local pth = lsm:Fetch("font", name, true); if pth then return pth end end
  return clientFont()
end

local glyphProbe, pathOK = nil, {}

local function freshString()
  return UIParent:CreateFontString(nil, "OVERLAY")
end

local function applied(fs, path, size)
  if not pcall(fs.SetFont, fs, path, size or 12, "") then return false end
  fs:SetText("Mg")
  return (fs:GetStringWidth() or 0) > 0
end

local function judgePath(path, size)
  local fs = freshString()
  if not pcall(fs.SetFont, fs, path, size or 12, "") then return false end
  fs:SetText("Mg")
  if (fs:GetStringWidth() or 0) > 0 then return true end
  return nil
end

local checking = {}

local function pathUsable(path)
  if not path then return false end
  local known = pathOK[path]
  if known ~= nil then return known end
  local now = judgePath(path)
  if now ~= nil then
    pathOK[path] = now
    return now
  end
  if not checking[path] then
    checking[path] = true
    C_Timer.After(0, function()
      checking[path] = nil
      local late = judgePath(path)
      if late ~= nil then
        pathOK[path] = late
        if ns.Fonts.Refresh then ns.Fonts:Refresh() end
      end
    end)
  end
  return true
end

local ABSENT = { "\239\183\144", "\239\183\145", "\226\191\160" }

local function measure(fs, s)
  fs:SetText(s)
  return fs:GetStringWidth() or 0
end

local function judgeScript(script, path)
  local set = SCRIPTS[script]
  if not set then return true end
  glyphProbe = freshString()
  if not applied(glyphProbe, path, 24) then return nil end
  local first, same = nil, true
  for _, ch in ipairs(set.chars) do
    local w = measure(glyphProbe, ch)
    if w <= 0 then return false end
    if not first then
      first = w
    elseif math.abs(w - first) > 0.5 then
      same = false
    end
  end
  if not same then return true end
  local ref = measure(glyphProbe, ABSENT[1])
  if ref <= 0 then return false end
  for i = 2, #ABSENT do
    if math.abs(measure(glyphProbe, ABSENT[i]) - ref) > 0.5 then return false end
  end
  return math.abs(first - ref) > 0.5
end

local function hasScript(script, path)
  if not path then return false end
  if not SCRIPTS[script] then return true end
  local declared = DECLARED[script][path]
  if declared ~= nil then return declared end
  local known = scriptOK[script][path]
  if known ~= nil then return known end
  local now = judgeScript(script, path)
  if now ~= nil then
    scriptOK[script][path] = now
    return now
  end
  if not judging[script][path] then
    judging[script][path] = true
    C_Timer.After(0, function()
      judging[script][path] = nil
      local late = judgeScript(script, path)
      if late ~= nil then scriptOK[script][path] = late end
    end)
  end
  return false
end

function ns.Fonts:Need()
  return NEEDS[(ns.LocalePick and ns.LocalePick()) or "enUS"]
end

function ns.Fonts:Covers(script, path)
  if not script then return true end
  return hasScript(script, path) and true or false
end

-- The list is not cut by the glyph probe: a font that has not been loaded yet cannot be
-- measured, and that reads as a refusal, so a font another addon registered could drop out
-- of the list for the rest of the session. Only the coverage our own fonts declare leaves one
-- out, and every other font is offered as it is.
needFilter = function(names)
  local need = ns.Fonts:Need()
  if not need then return names end
  local out = {}
  for _, n in ipairs(names) do
    if DECLARED[need][rawPath(n)] ~= false then out[#out + 1] = n end
  end
  return (#out > 0) and out or names
end

local function isListed(name)
  for _, f in ipairs(BUILTIN) do
    if f.name == name then return true end
  end
  local lsm = LSM()
  return (lsm and lsm:IsValid("font", name)) and true or false
end

-- A name the media list does not hold is not thrown away: the addon that brought the font can be
-- back at the next login, and the player's pick is worth more than one session's truth. Until then
-- the window draws in the addon's own default, which is the client font, so this names that and the
-- menu ticks it, while the saved name waits in the save for its file to return.
function ns.Fonts:Shown(name)
  if name and isListed(name) then return name end
  return self.DEFAULT
end

-- A name is drawn as it is. Nothing swaps a font behind the player's back, so the name in
-- the list and the text on screen stay the same thing. The client font is used only when the
-- file is not there at all, which is a fact and not a guess about its glyphs.
function ns.Fonts:Path(name)
  local p = rawPath(self:Shown(name))
  if not pathUsable(p) then return clientFont() end
  return p
end

-- A shipped font that has been dropped leaves a name that draws the client font while the
-- list no longer offers it, and a save or a profile can still be holding it.
local RETIRED = { ["Manrope Bold"] = true, ["Oswald"] = true,
                  ["Archivo"] = true, ["Fira Sans Condensed"] = true }

-- Another addon registers its fonts at whatever point in the login it likes, and a name
-- that resolved to the client font before that would stay wrong for the whole session. The
-- hook is attached once from Settle, which every login path reaches after ADDON_LOADED.
local mediaHooked = false
local function hookMedia()
  if mediaHooked then return end
  local lsm = LSM()
  if not (lsm and lsm.RegisterCallback) then return end
  local ok = pcall(lsm.RegisterCallback, addonName, "LibSharedMedia_Registered",
                   function(_, kind)
                     if kind == "font" then ns.Fonts:Refresh() end
                   end)
  if ok then mediaHooked = true end
end

-- The stored name is kept when it can still be drawn. It can name a font another addon has
-- not registered yet, and dropping it then would lose the player's pick over a file that
-- appears a moment later. A name that is retired, or that our own shipped font declares it
-- cannot draw on this client's language, is dropped: those two will not come back.
function ns.Fonts:Settle()
  local db = WarpeeDB
  if not db then return end
  hookMedia()
  if RETIRED[db.font] then db.font = nil end
  -- Our own fonts declare what they cover, so a language one of them cannot draw is not a
  -- guess: the client font is used instead of boxes for a name the list does not offer there.
  local need = self:Need()
  if need and db.font and DECLARED[need][rawPath(db.font)] == false then db.font = nil end
  if need and db.font and judgeScript(need, rawPath(db.font)) == false then db.font = nil end
  db.font = db.font or self.DEFAULT
  if ns.Bags then ns.Bags.font = db.font end
  self.active = nil
  return db.font
end

function ns.Fonts:Refresh()
  local name = (ns.Bags and ns.Bags.font) or (WarpeeDB and WarpeeDB.font) or self.DEFAULT
  local prev = self.active
  self.active = self:Path(name)
  if prev and prev ~= self.active and ns.Bags then
    ns.Bags.styleGen = (ns.Bags.styleGen or 0) + 1
  end
  self:Reapply()
  if ns.RefreshMoveBars then ns.RefreshMoveBars() end
  return self.active
end

function ns.Fonts:Current()
  return self.active or self:Refresh()
end

local objects = {}

local function dressObject(o, path, size, flags)
  o:SetFont(path, size, flags)
end

function ns.Fonts:Object(size, flags)
  size = math.max(6, math.floor(tonumber(size) or 12))
  flags = flags or ""
  local key = size .. ":" .. flags
  local o = objects[key]
  if not o then
    o = CreateFont("WarpeeFont" .. size .. flags)
    o.wpeSize, o.wpeFlags = size, flags
    o:SetTextColor(1, 1, 1)
    objects[key] = o
    dressObject(o, self:Current(), size, flags)
  end
  return o
end

function ns.Fonts:Reapply()
  local p = self:Current()
  for _, o in pairs(objects) do
    dressObject(o, p, o.wpeSize, o.wpeFlags)
  end
end

-- How much larger than the layout asks a heading is drawn, in points, set by the player on the
-- Appearance page under Font. Nothing about a face can be measured here: the client hands over a path,
-- a size and flags, and no glyph metrics at all, so a light cut and a bold cut saved under the same
-- filename are the same font to the API. Which weight a heading needs is therefore the player's call,
-- once per profile. Section captions, list heads, bag names and the group band all take these points;
-- body text keeps the size the layout asks for.
local HEAD_MAX = 4

function ns.HeadBoost()
  local v = tonumber(WarpeeDB and WarpeeDB.headingSize) or 0
  if v < 0 then v = 0 elseif v > HEAD_MAX then v = HEAD_MAX end
  return math.floor(v + 0.5)
end

function ns.HeadSize(base)
  return (tonumber(base) or 11) + ns.HeadBoost()
end
