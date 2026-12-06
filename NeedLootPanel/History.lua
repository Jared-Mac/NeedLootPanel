-- Need's roll history: every finished roll in this dungeon or raid, grouped by boss, oldest at
-- the top. It opens at the newest; scroll up to go back in time. Click an item to see
-- everyone's picks, click a boss to fold its loot away, and type a name or an item to find it.
-- It opens from the book on a list, the Need page, or /needui history.
--
-- Two looks, following the Look option. Match the game: the game's own loot history style, a
-- flat panel with item cards, fold-out boss headings and a slim scrollbar. Classic: a classic
-- window with plain lines.
local _, N = ...
local L = N.L -- the player's language (Locale.lua)
local Look = N.Look
local H = {}
N.History = H

local W, HEIGHT = 380, 480
local LIST_TOP, LIST_BOTTOM = 82, 10
local VIEW = HEIGHT - LIST_TOP - LIST_BOTTOM -- the height of the list, in pixels
local HEIGHTS = {
  modern = { boss = 30, item = 46, player = 18 },
  classic = { boss = 17, item = 17, player = 16 },
}
local WHEEL = 48 -- pixels per turn of the mouse wheel
local ARROW = "Interface\\ChatFrame\\ChatFrameExpandArrow"
local ICON_BORDER = "Interface\\Common\\WhiteIconFrame"
local GREY = "|cff9d9d9d"
local ORDER = { need = 1, transmog = 2, greed = 3, pass = 4 }

local expanded = setmetatable({}, { __mode = "k" }) -- items showing everyone's picks
local folded = setmetatable({}, { __mode = "k" })   -- bosses folded away, by their first item
H.expanded, H.folded, H.VIEW, H.HEIGHTS = expanded, folded, VIEW, HEIGHTS

local archive = false
local sample = false  -- showing the made-up example instead of this run
local sampleLog
local query = ""      -- the search, in lower case
local lines = {}      -- what the list shows, top to bottom, each with its place (y) and height (h)
local total = 0       -- the height of all the lines
local offset, want = 0, 0 -- pixels scrolled past at the top: now, and where it's gliding to
local dirty = true
local look            -- the look the window is showing: "modern" or "classic"

local function lookNow() return Look.isClassic() and "classic" or "modern" end

-- Words ---------------------------------------------------------------------------------------

-- "9:42 pm", or "21:42" when the game's clock is set to 24 hours.
local function clockText(t)
  if type(t) ~= "number" or type(date) ~= "function" then return "" end
  local h24 = N.call(GetCVarBool, "timeMgrUseMilitaryTime") == true
  local ok, s = pcall(date, h24 and "%H:%M" or "%I:%M %p", t)
  if not ok or type(s) ~= "string" then return "" end
  if not h24 then s = s:gsub("^0", ""):lower() end
  return s
end

-- A class's small icon, inside a line of text.
local function classMark(class)
  if type(class) ~= "string" then return "" end
  local atlas = "classicon-" .. class:lower()
  if not Look.isClassic() and Look.hasAtlas(atlas) then return "|A:" .. atlas .. ":13:13|a " end
  local c = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
  if type(c) == "table" then
    local function px(v) return math.floor(v * 256 + 0.5) end
    return ("|T%s:13:13:0:0:256:256:%d:%d:%d:%d|t "):format(Look.CLASSES, px(c[1]), px(c[2]), px(c[3]), px(c[4]))
  end
  return ""
end

-- The item's name in its quality color, without the brackets.
local function itemText(link)
  if type(link) ~= "string" then return L["Item"] end
  return (link:gsub("|h%[(.-)%]|h", "|h%1|h"))
end

local function itemIcon(e)
  if e.icon then return e.icon end
  if e.id then
    local icon = (C_Item and N.call(C_Item.GetItemIconByID, e.id)) or N.call(GetItemIcon, e.id)
    if icon then return icon end
  end
  return Look.QUESTION_MARK
end

-- The item's quality, for the color of its icon's edge. Nil if it can't be told.
local function quality(e)
  if type(e.q) == "number" then return e.q end
  local link = type(e.link) == "string" and e.link or nil
  local q = link and tonumber(link:match("|cnIQ(%d+):"))
  if q then return q end
  local info = link and N.ItemInfo(link)
  local iq = info and N.readable(info[3]) or nil
  if type(iq) == "number" then return iq end
  -- Older links carry the quality's color instead.
  local hex = link and link:match("|c[fF][fF](%x%x%x%x%x%x)")
  if hex and type(ITEM_QUALITY_COLORS) == "table" then
    hex = hex:lower()
    for qq, c in pairs(ITEM_QUALITY_COLORS) do
      if type(c) == "table" then
        local own = type(c.hex) == "string" and c.hex:match("(%x%x%x%x%x%x)$")
        if not own and type(c.r) == "number" then
          own = ("%02x%02x%02x"):format(math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255))
        end
        if own and own:lower() == hex then return qq end
      end
    end
  end
end

-- Who won and how: "[class] Brakka  [dice] 87", or "Everyone passed".
local function winnerText(e)
  if e.passed then return GREY .. L["Everyone passed"] .. "|r" end
  if type(e.wn) ~= "string" then return "" end
  local roll, kind
  for _, p in ipairs(e.players or {}) do
    if p.w then roll, kind = p.r, p.k end
  end
  local pick = (kind and kind ~= N.PASS and Look.KIND[kind]) and (Look.inline(kind) .. " ") or ""
  local text = classMark(e.wc) .. Look.colored(e.wme and L["You"] or e.wn, e.wc)
  if roll then text = text .. "   " .. pick .. "|cffffffff" .. roll .. "|r" end
  return text
end

-- Everyone on an item, the way the list under a loot window shows them: the winner, then Need
-- (main spec, then off spec), Greed and Pass, high rolls first.
local function sorted(e)
  local list = {}
  for _, p in ipairs(e.players or {}) do list[#list + 1] = p end
  table.sort(list, function(a, b)
    if (a.w == true) ~= (b.w == true) then return a.w == true end
    local ao = (ORDER[a.k] or 9) + (a.s == "off" and 0.5 or 0)
    local bo = (ORDER[b.k] or 9) + (b.s == "off" and 0.5 or 0)
    if ao ~= bo then return ao < bo end
    local ra, rb = a.r or -1, b.r or -1
    if ra ~= rb then return ra > rb end
    return (a.n or "") < (b.n or "")
  end)
  return list
end

local function specText(p)
  if not N.ShowSpec() then return "" end
  if p.k == N.NEED and p.s == "main" then return "|cff9fd78f" .. L["Main spec"] .. "|r" end
  if p.k == N.NEED and p.s == "off" then return GREY .. L["Off spec"] .. "|r" end
  return ""
end

-- Search ----------------------------------------------------------------------------------------

local function has(text, q)
  return type(text) == "string" and text:lower():find(q, 1, true) ~= nil
end

-- Whether an item shows for the search. When it shows because of who rolled on it, also which
-- players matched, so their lines show under it.
local function matches(e)
  if query == "" then return true end
  if has(Look.itemName(e.link), query) then return true end
  local hits
  for _, p in ipairs(e.players or {}) do
    if has(p.n, query) or (p.me and has("you", query)) then
      hits = hits or {}
      hits[p] = true
    end
  end
  if hits then return true, hits end
  return has(e.wn, query)
end

-- The lines ---------------------------------------------------------------------------------------

local function source()
  if sample then
    sampleLog = sampleLog or N:SampleLog()
    return sampleLog
  end
  return archive and N.ArchivedRolls() or N.Log()
end

-- Turns the history into lines: a heading for each boss (loot in a row from the same boss
-- shares one), its items, and under an opened item everyone's pick.
local function build()
  lines = {}
  local section, lastBoss
  for _, e in ipairs(source()) do
    local boss = e.boss or false
    if not section or boss ~= lastBoss then
      section = { boss = e.boss, key = e, t = e.t, total = 0, shown = 0 }
      lastBoss = boss
    end
    section.total = section.total + 1
    local ok, hits = matches(e)
    if ok then
      if not section.line then
        section.line = { kind = "boss", s = section }
        lines[#lines + 1] = section.line
      end
      section.shown = section.shown + 1
      if query ~= "" or not folded[section.key] then
        lines[#lines + 1] = { kind = "item", e = e }
        for _, p in ipairs((expanded[e] or hits) and sorted(e) or {}) do
          if expanded[e] or hits[p] then
            lines[#lines + 1] = { kind = "player", e = e, p = p, hit = hits and hits[p] or nil }
          end
        end
      end
    end
  end
end

-- Where each line sits, for this look.
local function measure()
  local heights, y = HEIGHTS[look or "modern"], 0
  for _, line in ipairs(lines) do
    line.y, line.h = y, heights[line.kind]
    y = y + line.h
  end
  total = y
end

local function most() return math.max(0, total - VIEW) end

-- The windows ------------------------------------------------------------------------------------
-- One for each look. What's inside (the search, the list, the bar) moves to whichever is in use.

local shells = {}
local function makeShell(kind)
  local name = kind == "modern" and "NeedLootPanelHistoryFrame" or "NeedLootPanelHistoryClassicFrame"
  local template = kind == "modern" and "DefaultPanelFlatTemplate" or "BasicFrameTemplateWithInset"
  local ok, f = pcall(CreateFrame, "Frame", name, UIParent, template)
  if not ok or not f then
    f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if f.SetBackdrop then
      f:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
      })
    end
  end
  f:SetSize(W, HEIGHT)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  pcall(f.SetDontSavePosition, f, true)
  f:Hide()

  local title = (type(f.TitleContainer) == "table" and f.TitleContainer.TitleText) or f.TitleText
  if type(title) ~= "table" then
    title = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOP", f, "TOP", 0, -6)
  end
  title:SetText(L["Roll history"])
  f.title = title
  if type(f.CloseButton) ~= "table" then
    local closeOk, x = pcall(CreateFrame, "Button", nil, f, kind == "modern" and "UIPanelCloseButtonDefaultAnchors" or "UIPanelCloseButton")
    if not closeOk or not x then closeOk, x = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton") end
    if closeOk and x and kind ~= "modern" then x:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4) end
    f.CloseButton = x
  end
  -- Escape closes it, like the game's own windows.
  if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, name) end
  shells[kind] = f
  return f
end
makeShell("modern")
makeShell("classic")
H.shells = shells
H.frame = shells.modern

local body = CreateFrame("Frame", nil, shells.modern)
body:SetAllPoints(shells.modern)
H.body = body

-- Which dungeon or raid, and how many items.
body.sub = body:CreateFontString(nil, "ARTWORK", "GameFontNormal")
body.sub:SetPoint("TOPLEFT", body, "TOPLEFT", 16, -32)
body.sub:SetPoint("TOPRIGHT", body, "TOPRIGHT", -16, -32)
body.sub:SetJustifyH("LEFT")

-- Find a player or an item.
local okBox, box = pcall(CreateFrame, "EditBox", "NeedLootPanelHistorySearch", body, "SearchBoxTemplate")
if not okBox or not box then box = CreateFrame("EditBox", "NeedLootPanelHistorySearch", body, "InputBoxTemplate") end
box:SetSize(W - 44, 20)
box:SetPoint("TOPLEFT", body, "TOPLEFT", 22, -52)
box:SetAutoFocus(false)
if type(box.Instructions) == "table" then
  box.Instructions:SetText(L["Find a player or item"])
else
  box.hint = box:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  box.hint:SetPoint("LEFT", box, "LEFT", 4, 0)
  box.hint:SetText(L["Find a player or item"])
end
body.search = box

-- The list. Lines slide under its edges as it scrolls.
local list = CreateFrame("Frame", nil, body)
list:SetPoint("TOPLEFT", body, "TOPLEFT", 10, -LIST_TOP)
list:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -26, LIST_BOTTOM)
if list.SetClipsChildren then list:SetClipsChildren(true) end
body.list = list

-- The bar on the right: where you are, and it can be dragged. The game's slim scrollbar art for
-- Match the game, a slim gold bar for Classic.
local bar = CreateFrame("Slider", nil, body)
bar:SetWidth(12)
bar:SetPoint("TOPRIGHT", body, "TOPRIGHT", -9, -LIST_TOP)
bar:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -9, LIST_BOTTOM)
pcall(bar.SetOrientation, bar, "VERTICAL")
bar.thumb = bar:CreateTexture(nil, "OVERLAY")
bar.thumb:SetSize(8, 40)
bar.thumb:SetColorTexture(0, 0, 0, 0)
pcall(bar.SetThumbTexture, bar, bar.thumb)
pcall(bar.SetValueStep, bar, 1)
bar.classicArt, bar.modernArt = {}, {}
do
  local track = bar:CreateTexture(nil, "BACKGROUND")
  track:SetColorTexture(1, 1, 1, 0.08)
  track:SetWidth(4)
  track:SetPoint("TOP", bar, "TOP", 0, 0)
  track:SetPoint("BOTTOM", bar, "BOTTOM", 0, 0)
  local thumb = bar:CreateTexture(nil, "ARTWORK")
  thumb:SetColorTexture(1, 0.82, 0, 0.6)
  thumb:SetWidth(6)
  thumb:SetPoint("TOP", bar.thumb, "TOP", 0, 0)
  thumb:SetPoint("BOTTOM", bar.thumb, "BOTTOM", 0, 0)
  bar.classicArt = { track, thumb }
  -- Three pieces each: top, a stretch, bottom.
  local function threePiece(layer, top, middle, bottom, holder)
    local a = bar:CreateTexture(nil, layer)
    a:SetAtlas(top, true)
    a:SetPoint("TOP", holder, "TOP", 0, 0)
    local c = bar:CreateTexture(nil, layer)
    c:SetAtlas(bottom, true)
    c:SetPoint("BOTTOM", holder, "BOTTOM", 0, 0)
    local b = bar:CreateTexture(nil, layer)
    b:SetAtlas(middle, true)
    b:SetPoint("TOP", a, "BOTTOM", 0, 0)
    b:SetPoint("BOTTOM", c, "TOP", 0, 0)
    return a, b, c
  end
  local t1, t2, t3 = threePiece("BACKGROUND", "minimal-scrollbar-track-top", "!minimal-scrollbar-track-middle", "minimal-scrollbar-track-bottom", bar)
  local h1, h2, h3 = threePiece("ARTWORK", "minimal-scrollbar-small-thumb-top", "minimal-scrollbar-small-thumb-middle", "minimal-scrollbar-small-thumb-bottom", bar.thumb)
  bar.modernArt = { t1, t2, t3, h1, h2, h3 }
end
body.bar = bar

-- Shown when there's nothing to list.
body.empty = list:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
body.empty:SetPoint("TOP", list, "TOP", 0, -40)
body.empty:SetWidth(W - 80)
body.empty:SetJustifyH("CENTER")
local okEx, example = pcall(CreateFrame, "Button", nil, list, "UIPanelButtonTemplate")
if not okEx or not example then
  example = CreateFrame("Button", nil, list)
  example:SetNormalFontObject(GameFontNormal)
end
example:SetSize(140, 22)
example:SetPoint("TOP", body.empty, "BOTTOM", 0, -16)
example:SetText(L["Show an example"])
example:SetScript("OnClick", function() H:Open(true) end)
body.example = example

-- Lines on screen -------------------------------------------------------------------------------------
-- Only the lines in view have a frame; frames are reused as the list scrolls.

local pools = { modern = { boss = {}, item = {}, player = {} }, classic = { line = {} } }
local active = {} -- line -> its frame
H.active = active

local function behave(r)
  pcall(r.RegisterForClicks, r, "LeftButtonUp")
  r:SetScript("OnClick", function(self)
    local line = self.line
    if not line then return end
    if line.kind == "boss" then
      -- While searching, everything that matches shows.
      if query ~= "" then return end
      local key = line.s.key
      folded[key] = not folded[key] or nil
      H:Rebuild()
      return
    end
    local e = line.e
    -- Shift-click an item to link it in chat.
    if line.kind == "item" and type(e.link) == "string" and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
      HandleModifiedItemClick(e.link)
      return
    end
    expanded[e] = not expanded[e] or nil
    H:Rebuild(nil, expanded[e] and e or nil)
  end)
  r:SetScript("OnEnter", function(self)
    local line = self.line
    if not line or line.kind == "player" or (line.kind == "boss" and query ~= "") then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if line.kind == "item" then
      local link = line.e.link
      if type(link) == "string" and link:find("item:", 1, true) then
        pcall(GameTooltip.SetHyperlink, GameTooltip, link)
      else
        GameTooltip:SetText(Look.itemName(link))
      end
      GameTooltip:AddLine(expanded[line.e] and L["Click to hide the rolls"] or L["Click to see everyone's rolls"], 0.6, 0.6, 0.6)
    else
      GameTooltip:SetText(folded[line.s.key] and L["Click to show this loot"] or L["Click to fold this loot away"])
    end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  if r.EnableMouseWheel then r:EnableMouseWheel(true) end
  r:SetScript("OnMouseWheel", function(_, delta) H:Scroll(delta) end)
  r:Hide()
  return r
end

local function text(parent, font, justify)
  local fs = parent:CreateFontString(nil, "ARTWORK", font)
  fs:SetJustifyH(justify or "LEFT")
  return fs
end

-- Match the game ------------------------------------------------------------------------------

-- A boss: the game's fold-out heading (as in its options), its arrow showing open or folded.
local function modernBoss()
  local r = CreateFrame("Button", nil, list)
  r:SetHeight(HEIGHTS.modern.boss)
  local art = Look.hasAtlas("Options_ListExpand_Left")
  local function slices(layer)
    local L, R, M = r:CreateTexture(nil, layer), r:CreateTexture(nil, layer), r:CreateTexture(nil, layer)
    L:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -4)
    R:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -4)
    if art then
      L:SetAtlas("Options_ListExpand_Left", true)
      R:SetAtlas("Options_ListExpand_Right_Expanded", true)
      M:SetAtlas("_Options_ListExpand_Middle")
    else
      L:SetSize(1, 26)
      R:SetSize(1, 26)
      M:SetColorTexture(1, 0.82, 0, 0.12)
    end
    M:SetPoint("TOPLEFT", L, "TOPRIGHT", 0, 0)
    M:SetPoint("BOTTOMRIGHT", R, "BOTTOMLEFT", 0, 0)
    return L, M, R
  end
  r.L, r.M, r.R = slices("BACKGROUND")
  r.hL, r.hM, r.hR = slices("HIGHLIGHT")
  for _, t in ipairs({ r.hL, r.hM, r.hR }) do
    t:SetBlendMode("ADD")
    t:SetAlpha(0.4)
  end
  r.name = text(r, "GameFontNormal")
  r.name:SetPoint("LEFT", r.L, "LEFT", 10, 0)
  r.info = text(r, "GameFontDisableSmall", "RIGHT")
  r.info:SetPoint("RIGHT", r.R, "LEFT", -2, 0)
  return behave(r)
end

-- An item: a card like the game's loot history, with the icon edged in the item's quality color,
-- its name, and who won.
local function modernItem()
  local r = CreateFrame("Button", nil, list)
  r:SetHeight(HEIGHTS.modern.item)
  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
  r.bg:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 4)
  if Look.hasAtlas("looting_itemcard_bg") then r.bg:SetAtlas("looting_itemcard_bg") else r.bg:SetColorTexture(0.08, 0.08, 0.08, 0.9) end
  -- An opened card is lit a little.
  r.open = r:CreateTexture(nil, "BORDER")
  r.open:SetAllPoints(r.bg)
  r.open:SetColorTexture(1, 0.82, 0, 0.07)
  r.glow = r:CreateTexture(nil, "HIGHLIGHT")
  r.glow:SetAllPoints(r.bg)
  r.glow:SetColorTexture(1, 1, 1, 0.06)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(32, 32)
  r.icon:SetPoint("LEFT", r.bg, "LEFT", 6, 0)
  r.edge = r:CreateTexture(nil, "OVERLAY")
  r.edge:SetTexture(ICON_BORDER)
  r.edge:SetAllPoints(r.icon)
  r.name = text(r, "GameFontNormal")
  r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, -2)
  r.name:SetPoint("RIGHT", r.bg, "RIGHT", -8, 0)
  pcall(r.name.SetWordWrap, r.name, false)
  r.win = text(r, "GameFontHighlightSmall")
  r.win:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 2)
  r.win:SetPoint("RIGHT", r.bg, "RIGHT", -8, 0)
  pcall(r.win.SetWordWrap, r.win, false)
  return behave(r)
end

-- Someone's pick under an opened card: pick, roll, class, name, a check for the winner, and
-- the spec on the right.
local function modernPlayer()
  local r = CreateFrame("Button", nil, list)
  r:SetHeight(HEIGHTS.modern.player)
  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetPoint("TOPLEFT", r, "TOPLEFT", 14, 0)
  r.bg:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -4, 0)
  r.bg:SetColorTexture(0, 0, 0, 0.35)
  r.band = r:CreateTexture(nil, "BORDER")
  r.band:SetAllPoints(r.bg)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(14, 14)
  r.icon:SetPoint("LEFT", r, "LEFT", 22, 0)
  r.roll = text(r, "GameFontNormal", "RIGHT")
  r.roll:SetWidth(26)
  r.roll:SetPoint("LEFT", r, "LEFT", 38, 0)
  r.class = r:CreateTexture(nil, "ARTWORK")
  r.class:SetSize(14, 14)
  r.class:SetPoint("LEFT", r.roll, "RIGHT", 6, 0)
  r.name = text(r, "GameFontHighlight")
  r.name:SetPoint("LEFT", r.class, "RIGHT", 4, 0)
  r.check = r:CreateTexture(nil, "ARTWORK")
  r.check:SetSize(14, 14)
  r.check:SetPoint("LEFT", r.name, "RIGHT", 3, 0)
  r.right = text(r, "GameFontDisableSmall", "RIGHT")
  r.right:SetPoint("RIGHT", r, "RIGHT", -10, 0)
  return behave(r)
end

-- Classic ---------------------------------------------------------------------------------------
-- One kind of line for all three: a boss heading, an item, or someone's pick. A small gold arrow
-- shows whether a boss or an item is open.

local function classicLine()
  local r = CreateFrame("Button", nil, list)
  r:SetHeight(HEIGHTS.classic.item)
  r.band = r:CreateTexture(nil, "BACKGROUND")
  r.band:SetAllPoints(r)
  r.band:Hide()
  r.glow = r:CreateTexture(nil, "HIGHLIGHT")
  r.glow:SetAllPoints(r)
  r.glow:SetColorTexture(1, 1, 1, 0.06)
  r.arrow = r:CreateTexture(nil, "ARTWORK")
  r.arrow:SetTexture(ARROW)
  r.arrow:SetSize(10, 10)
  r.arrow:SetPoint("LEFT", r, "LEFT", 5, 0)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.right = text(r, "GameFontHighlightSmall", "RIGHT")
  r.right:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  r.left = text(r, "GameFontHighlightSmall")
  pcall(r.left.SetWordWrap, r.left, false)
  r.roll = text(r, "GameFontHighlightSmall", "RIGHT")
  r.roll:SetWidth(24)
  r.roll:SetPoint("LEFT", r, "LEFT", 55, 0)
  r.class = r:CreateTexture(nil, "ARTWORK")
  r.class:SetSize(13, 13)
  r.class:SetPoint("LEFT", r.roll, "RIGHT", 6, 0)
  r.name = text(r, "GameFontHighlightSmall")
  r.name:SetPoint("LEFT", r.class, "RIGHT", 4, 0)
  r.check = r:CreateTexture(nil, "ARTWORK")
  r.check:SetSize(13, 13)
  r.check:SetPoint("LEFT", r.name, "RIGHT", 3, 0)
  return behave(r)
end

-- Puts a classic line's pieces where that kind of line has them.
local function classicLayout(r, kind)
  if r.kind == kind then return end
  r.kind = kind
  r:SetHeight(HEIGHTS.classic[kind])
  r.icon:ClearAllPoints()
  r.left:ClearAllPoints()
  local item, player = kind == "item", kind == "player"
  if item then
    r.icon:SetSize(15, 15)
    r.icon:SetPoint("LEFT", r, "LEFT", 20, 0)
    r.left:SetPoint("LEFT", r, "LEFT", 40, 0)
  elseif player then
    r.icon:SetSize(13, 13)
    r.icon:SetPoint("LEFT", r, "LEFT", 40, 0)
  else
    r.left:SetPoint("LEFT", r, "LEFT", 20, 0)
  end
  r.left:SetPoint("RIGHT", r.right, "LEFT", -8, 0)
  r.left:SetFontObject(kind == "boss" and GameFontNormal or GameFontHighlightSmall)
  r.right:SetFontObject(kind == "boss" and GameFontDisableSmall or GameFontHighlightSmall)
  r.arrow:SetShown(not player)
  r.left:SetShown(not player)
  r.icon:SetShown(kind ~= "boss")
  r.roll:SetShown(player)
  r.class:SetShown(player)
  r.name:SetShown(player)
  r.check:SetShown(player)
end

-- Points the arrow right (folded) or down (open).
local function point(arrow, open)
  if arrow.SetRotation then arrow:SetRotation(open and -math.pi / 2 or 0) end
  arrow.open = open
end

local makers = {
  modern = { boss = modernBoss, item = modernItem, player = modernPlayer },
  classic = { line = classicLine },
}

-- Filling a line ------------------------------------------------------------------------------------

local function fillPlayer(r, p, hit)
  r.icon:SetTexCoord(0, 1, 0, 1)
  if Look.KIND[p.k] then Look.setArt(r.icon, Look.KIND[p.k]) else r.icon:Hide() end
  r.roll:SetText(p.r and tostring(p.r) or "")
  Look.setClassIcon(r.class, p.c)
  r.name:SetText(Look.colored(p.me and L["You"] or (p.n or "?"), p.c))
  if p.w then Look.setArt(r.check, Look.KIND.check) else r.check:Hide() end
  r.right:SetText(specText(p))
  -- The winner's line is lit gold; a player you searched for, softly.
  if p.w then
    r.band:SetColorTexture(1, 0.82, 0, 0.14)
    r.band:Show()
  elseif hit then
    r.band:SetColorTexture(1, 1, 1, 0.08)
    r.band:Show()
  else
    r.band:Hide()
  end
end

local function bossInfo(s)
  local count = query ~= "" and s.shown or s.total
  return N.Count(count, "%d item", "%d items") .. "   " .. clockText(s.t)
end

local function fill(r, line)
  r.line = line
  local kind = line.kind
  if look == "classic" then
    classicLayout(r, kind)
    if kind == "boss" then
      local s = line.s
      point(r.arrow, not (folded[s.key] and query == ""))
      r.left:SetText(s.boss or L["Other loot"])
      r.right:SetText(bossInfo(s))
      r.band:SetColorTexture(1, 0.82, 0, 0.09)
      r.band:Show()
    elseif kind == "item" then
      local e = line.e
      point(r.arrow, expanded[e] and true or false)
      r.icon:SetTexture(itemIcon(e))
      r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      r.icon:Show()
      r.left:SetText(itemText(e.link))
      r.right:SetText(winnerText(e))
      r.band:Hide()
    else
      fillPlayer(r, line.p, line.hit)
    end
    return
  end
  if kind == "boss" then
    local s = line.s
    local atlas = (folded[s.key] and query == "") and "Options_ListExpand_Right" or "Options_ListExpand_Right_Expanded"
    if Look.hasAtlas(atlas) then
      r.R:SetAtlas(atlas, true)
      r.hR:SetAtlas(atlas, true)
    end
    r.folded = folded[s.key] and query == "" or false
    r.name:SetText(s.boss or L["Other loot"])
    r.info:SetText(bossInfo(s))
  elseif kind == "item" then
    local e = line.e
    r.icon:SetTexture(itemIcon(e))
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local q = quality(e)
    if q then
      r.edge:SetVertexColor(Look.qualityColor(q))
      r.edge:Show()
    else
      r.edge:Hide()
    end
    r.name:SetText(itemText(e.link))
    local won = winnerText(e)
    if not e.passed and won ~= "" then won = Look.inline("check") .. " " .. won end
    r.win:SetText(won)
    r.open:SetShown(expanded[e] and true or false)
  else
    fillPlayer(r, line.p, line.hit)
  end
end

local function take(kind)
  local key = look == "classic" and "line" or kind
  local pool = pools[look][key]
  local r = table.remove(pool) or makers[look][key]()
  r.poolLook, r.poolKey = look, key
  return r
end

local function give(r)
  r:Hide()
  r:ClearAllPoints()
  r.line, r.top = nil, nil
  local pool = pools[r.poolLook][r.poolKey]
  pool[#pool + 1] = r
end

local function releaseAll()
  for line, r in pairs(active) do
    give(r)
    active[line] = nil
  end
end

-- The first line that reaches into view.
local function firstInView()
  local lo, hi = 1, #lines
  while lo < hi do
    local mid = math.floor((lo + hi) / 2)
    local line = lines[mid]
    if line.y + line.h <= offset then lo = mid + 1 else hi = mid end
  end
  return lo
end

-- Puts the lines in view on screen at the scroll offset, and takes the rest off.
local seen = {}
local function place()
  for line in pairs(seen) do seen[line] = nil end
  for i = firstInView(), #lines do
    local line = lines[i]
    if line.y >= offset + VIEW then break end
    if line.y + line.h > offset then
      local r = active[line]
      if not r then
        r = take(line.kind)
        fill(r, line)
        active[line] = r
      end
      seen[line] = true
      local top = -math.floor(line.y - offset + 0.5)
      if r.top ~= top then
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", list, "TOPLEFT", 0, top)
        r:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, top)
        r.top = top
      end
      r:Show()
    end
  end
  for line, r in pairs(active) do
    if not seen[line] then
      give(r)
      active[line] = nil
    end
  end
end

local function updateBar()
  local top = most()
  bar:SetShown(top > 0)
  if top > 0 then
    bar.setting = true
    bar:SetMinMaxValues(0, top)
    bar:SetValue(offset)
    bar.setting = nil
    bar.thumb:SetHeight(math.max(24, VIEW * VIEW / total))
  end
end

-- Nothing to list: say why.
local function updateEmpty()
  local none = #lines == 0
  body.empty:SetShown(none)
  body.example:SetShown(none and not sample and not archive and query == "")
  if not none then return end
  if query ~= "" then
    body.empty:SetText(L["Nothing matches \"%s\"."]:format(box:GetText() or query))
  else
    if archive then body.empty:SetText("No saved rolls yet."); return end
    body.empty:SetText(L["No loot rolls yet in this dungeon or raid."] .. "\n\n" .. L["Each roll shows up here once it's decided, and stays until you go into a different dungeon or raid."])
  end
end

-- Scrolling -----------------------------------------------------------------------------------------

-- Where the list is, in pixels from the top (the oldest). glide: move there smoothly.
function H:ScrollTo(px, glide)
  want = math.max(0, math.min(most(), tonumber(px) or 0))
  if not glide then
    offset = want
    place()
    updateBar()
  end
end

function H:Scroll(delta)
  self:ScrollTo(want - (delta or 0) * WHEEL, true)
end

function H:Offset() return offset end
function H:Target() return want end
function H:Lines() return lines end
function H:Most() return most() end

-- Builds the lines again and puts them on.
-- how: "end" jumps to the newest; "follow" glides to the newest if it was there (new rolls
-- coming in); otherwise it stays put, keeping an opened item (focus) in view.
function H:Rebuild(how, focus)
  local wasEnd = want >= most() - 0.5
  build()
  measure()
  dirty = false
  if sample then
    body.sub:SetText(L["Example"] .. GREY .. "  " .. L["(made up; your own rolls show here)"] .. "|r")
  else
    local n = #source()
    body.sub:SetText((archive and "Saved rolls" or N.RunName() or L["This dungeon or raid"]) .. GREY .. "   " .. N.Count(n, "%d item", "%d items") .. "|r")
  end
  releaseAll()
  if how == "end" then
    want = most()
    offset = want
  elseif how == "follow" and wasEnd then
    want = most()
  elseif focus then
    -- An item just opened: bring its lines into view if they ran off the bottom.
    for i, line in ipairs(lines) do
      if line.kind == "item" and line.e == focus then
        local last = line
        local j = i + 1
        while lines[j] and lines[j].kind == "player" and lines[j].e == focus do
          last = lines[j]
          j = j + 1
        end
        local bottom = last.y + last.h
        if bottom > want + VIEW then want = math.min(line.y, bottom - VIEW) end
        if line.y < want then want = line.y end
        break
      end
    end
  end
  want = math.max(0, math.min(most(), want))
  offset = math.max(0, math.min(most(), offset))
  place()
  updateBar()
  updateEmpty()
end

-- Looks ------------------------------------------------------------------------------------------------

-- Puts what's inside into the window for the current look. When the look changes while it's
-- open, the other window takes its place.
function H:Host()
  local kind = lookNow()
  if look == kind then return shells[kind] end
  local from, to = look and shells[look], shells[kind]
  local wasOpen = from and from:IsShown()
  releaseAll()
  look = kind
  if body.SetParent then body:SetParent(to) end
  body:ClearAllPoints()
  body:SetAllPoints(to)
  -- Above the window's own background.
  local level = to:GetFrameLevel()
  if type(level) == "number" then body:SetFrameLevel(level + 5) end
  local modern = kind == "modern" and Look.hasAtlas("minimal-scrollbar-small-thumb-middle")
  for _, t in ipairs(bar.classicArt) do t:SetShown(not modern) end
  for _, t in ipairs(bar.modernArt) do t:SetShown(modern) end
  H.frame = to
  if wasOpen and from ~= to then
    local left, top = from:GetLeft(), from:GetTop()
    if type(left) == "number" and type(top) == "number" then
      to:ClearAllPoints()
      to:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end
    from:Hide()
    to:Show()
    -- Keep the same place in the list, as near as the new line heights allow.
    local share = most() > 0 and offset / most() or 1
    measure()
    offset = share * most()
    want = offset
    self:Rebuild()
  end
  return to
end

-- Typing in the search filters straight away.
local function searched(self)
  local typed = self:GetText()
  typed = type(typed) == "string" and typed:match("^%s*(.-)%s*$"):lower() or ""
  if box.hint then box.hint:SetShown(typed == "") end
  if typed == query then return end
  query = typed
  H:Rebuild("end")
end
if box.HookScript then
  box:HookScript("OnTextChanged", searched)
  box:HookScript("OnEnterPressed", function(self) self:ClearFocus() end)
end
H.searched = searched

if list.EnableMouseWheel then list:EnableMouseWheel(true) end
list:SetScript("OnMouseWheel", function(_, delta) H:Scroll(delta) end)
if bar.EnableMouseWheel then bar:EnableMouseWheel(true) end
bar:SetScript("OnMouseWheel", function(_, delta) H:Scroll(delta) end)
bar:SetScript("OnValueChanged", function(self, value)
  if self.setting then return end
  want = math.max(0, math.min(most(), tonumber(value) or 0))
  offset = want
  place()
end)

-- Every frame while it's open: follow a change of look, take in new rolls (a few times a second
-- at most), and glide the scroll.
local since = 0
body:SetScript("OnUpdate", function(_, elapsed)
  elapsed = elapsed or 0
  if look ~= lookNow() then H:Host() end
  since = since + elapsed
  if dirty and since >= 0.25 then
    since = 0
    H:Rebuild("follow")
  end
  if offset ~= want then
    local v = offset + (want - offset) * math.min(1, elapsed * 14)
    if math.abs(want - v) < 0.5 then v = want end
    offset = v
    place()
    updateBar()
  end
end)

-- Opening and closing ----------------------------------------------------------------------------

-- example: the made-up raid instead of this run's rolls.
function H:Open(example)
  archive = example == "archive"
  sample = example == true
  if sample then sampleLog = N:SampleLog() end
  query = ""
  box:SetText("")
  if box.hint then box.hint:Show() end
  local f = self:Host()
  for kind, shell in pairs(shells) do
    if kind ~= look then shell:Hide() end
  end
  f:Show()
  self:Rebuild("end")
end

function H:IsOpen() return shells.modern:IsShown() or shells.classic:IsShown() end

function H:Toggle(example)
  example = example and true or false
  if self:IsOpen() and not archive and sample == example then self:Close() else self:Open(example) end
end

function H:Close()
  for _, shell in pairs(shells) do shell:Hide() end
end

function H:IsExample() return sample end
function H:Look() return look end

-- Something changed (a roll finished, a new run, the look): the list catches up.
function H:Changed() dirty = true end
