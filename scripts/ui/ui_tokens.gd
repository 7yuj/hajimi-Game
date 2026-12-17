extends RefCounted

const ABYSS := Color("#060a14")
const PANEL := Color("#0e1626")
const RAISED := Color("#16223a")
const TEXT := Color("#dce4f5")
const SECONDARY := Color("#8fa0c0")
const MUTED := Color("#5a6b8c")
const CYAN := Color("#5ce6ff")
const MINT := Color("#6bf0b4")
const AMBER := Color("#ff8c4a")
const RED := Color("#ff2e38")
const GOLD := Color("#f2d94d")

const CAPTION := 12
const SECONDARY_SIZE := 14
const BODY_SIZE := 16
const SUBHEADING := 20
const HEADING := 28
const READOUT := 40
const SPACING := [4, 8, 12, 16, 24, 32]
const TOUCH_TARGET := 64.0
const MODAL_TOUCH_HEIGHT := 50.0

static func font_size(base: int) -> int:
	return roundi(base * 1.25) if OS.has_feature("mobile") else base
