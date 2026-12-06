-- Auction house prices on the line under a loot window: a red BOE for items that bind when
-- equipped, what the item sells for, and how old that price is.
--
-- The prices come from the auction addon the player already uses: Auctioneer, AuctionMaster,
-- Auctionator or TSM, through their public functions. Need only reads them. It never scans, searches or
-- touches the auction house.
local _, N = ...
local L = N.L -- the player's language (Locale.lua)
local Price = {}
N.Price = Price

local CALLER = (...) -- how Need names itself to Auctionator
local call, readable = N.call, N.readable

local BIND_ON_PICKUP, BIND_ON_EQUIP = 1, 2
local HOUR, DAY = 3600, 86400
local OLD_DAYS = 7    -- a price this many days old is shown in orange
local KEEP, RETRY = 60, 5 -- seconds a price is kept; how soon to ask again when there was none

-- The item's bind type (1 bind on pickup, 2 bind on equip). Nil until the item has loaded.
local function bindType(link)
  local info = N.ItemInfo(link)
  local bind = info and readable(info[14]) or nil
  return type(bind) == "number" and bind or nil
end
Price.BindType = bindType

local function wholeCopper(value)
  value = readable(value)
  if type(value) ~= "number" or value < 1 then return nil end
  return math.floor(value + 0.5)
end

-- Auctioneer ----------------------------------------------------------------------------------
-- Its market value for the item. The time of its last scan lives in its scan data, which it
-- loads only when it needs it (at the auction house, or for its tooltips). Need never loads
-- it: it reads the time while it's loaded and remembers it for this realm.

local function realmKey()
  return tostring(call(GetRealmName) or "") .. "|" .. tostring(call(UnitFactionGroup, "player") or "")
end

local function scanDataLoaded()
  if C_AddOns and type(C_AddOns.IsAddOnLoaded) == "function" then
    return call(C_AddOns.IsAddOnLoaded, "Auc-ScanData") and true or false
  end
  return call(IsAddOnLoaded, "Auc-ScanData") and true or false
end

local function auctioneerAPI()
  local api = type(AucAdvanced) == "table" and AucAdvanced.API
  if type(api) == "table" and type(api.GetMarketValue) == "function" then return api end
end

-- When Auctioneer last scanned (server time), or nil if Need has never seen it.
function Price.AuctioneerScan()
  local api = auctioneerAPI()
  if api and type(api.GetScanStats) == "function" and scanDataLoaded() then
    local ok, stats = pcall(api.GetScanStats)
    if ok and type(stats) == "table" then
      local at = readable(stats.LastFullScan)
      if type(at) ~= "number" then at = readable(stats.LastScan) end
      if type(at) == "number" and at > 0 and type(NeedLootPanelState) == "table" then
        if type(NeedLootPanelState.scans) ~= "table" then NeedLootPanelState.scans = {} end
        NeedLootPanelState.scans[realmKey()] = at
      end
    end
  end
  local scans = type(NeedLootPanelState) == "table" and NeedLootPanelState.scans
  local at = type(scans) == "table" and scans[realmKey()]
  return type(at) == "number" and at or nil
end

local function auctioneer(link)
  local api = auctioneerAPI()
  if not api then return nil end
  local ok, value = pcall(api.GetMarketValue, link)
  local copper = ok and wholeCopper(value) or nil
  if not copper then return nil end
  local scanned, now = Price.AuctioneerScan(), call(time)
  local age = (scanned and type(now) == "number") and math.max(0, now - scanned) or nil
  return copper, age, false
end

-- AuctionMaster -------------------------------------------------------------------------------
-- The lowest price at its latest scan and how old that scan is, through its read-only API
-- (AuctionMaster.API, described in its API.md). If it has no lowest price, its typical price
-- over time, which has no age. It wants a link for gear, which is what Need gives it.

local function auctionMasterAPI()
  local api = type(AuctionMaster) == "table" and AuctionMaster.API
  if type(api) == "table" and (type(api.GetLowestPrice) == "function" or type(api.GetMarketPrice) == "function") then
    return api
  end
end

local function askAuctionMaster(fn, link)
  if type(fn) ~= "function" then return nil end
  local ok, value = pcall(fn, link)
  if not ok then return nil end
  return readable(value)
end

local function auctionMaster(link)
  local api = auctionMasterAPI()
  if not api then return nil end
  local copper = wholeCopper(askAuctionMaster(api.GetLowestPrice, link))
  if copper then
    local age = askAuctionMaster(api.GetDataAge, link)
    return copper, (type(age) == "number" and age >= 0) and age or nil, false
  end
  copper = wholeCopper(askAuctionMaster(api.GetMarketPrice, link))
  if copper then return copper, nil, false end
end

-- Auctionator ---------------------------------------------------------------------------------
-- The lowest price at its last scan, and how many days ago it last saw the item.

local function auctionatorAPI()
  local api = type(Auctionator) == "table" and type(Auctionator.API) == "table" and Auctionator.API.v1
  if type(api) == "table" and type(api.GetAuctionPriceByItemLink) == "function" then return api end
end

local function auctionator(link)
  local api = auctionatorAPI()
  if not api then return nil end
  local ok, value = pcall(api.GetAuctionPriceByItemLink, CALLER, link)
  local copper = ok and wholeCopper(value) or nil
  if not copper then return nil end
  local age
  if type(api.GetAuctionAgeByItemLink) == "function" then
    local okAge, days = pcall(api.GetAuctionAgeByItemLink, CALLER, link)
    days = okAge and readable(days) or nil
    if type(days) == "number" and days >= 0 then age = days * DAY end
  end
  return copper, age, true
end

-- TSM -----------------------------------------------------------------------------------------
-- The lowest price at its last scan, or its market value. TSM doesn't say how old they are.

local TSM_SOURCES = { "DBMinBuyout", "DBMarket" }

local function tsmAPI()
  local api = type(TSM_API) == "table" and TSM_API
  if api and type(api.ToItemString) == "function" and type(api.GetCustomPriceValue) == "function" then return api end
end

local function tsm(link)
  local api = tsmAPI()
  if not api then return nil end
  local ok, itemString = pcall(api.ToItemString, link)
  itemString = ok and readable(itemString) or nil
  if type(itemString) ~= "string" then return nil end
  for _, source in ipairs(TSM_SOURCES) do
    local okValue, value = pcall(api.GetCustomPriceValue, source, itemString)
    local copper = okValue and wholeCopper(value) or nil
    if copper then return copper, nil, false end
  end
end

-- The first one installed with a price wins. All but TSM say how old theirs is.
local function bootyBayBroker()
  local ace = LibStub and LibStub("AceAddon-3.0", true)
  return ace and ace:GetAddon("BootyBayBroker", true)
end

local function brokerPrice(link)
  local broker = bootyBayBroker()
  local id = N.ItemID(link)
  if broker and id then return wholeCopper(call(broker.ItemUnitValue, broker, id)), nil, false end
end

local SOURCES = {
  { name = "Auctioneer", get = auctioneer, installed = function() return auctioneerAPI() ~= nil end },
  { name = "AuctionMaster", get = auctionMaster, installed = function() return auctionMasterAPI() ~= nil end },
  { name = "Auctionator", get = auctionator, installed = function() return auctionatorAPI() ~= nil end },
  { name = "TSM", get = tsm, installed = function() return tsmAPI() ~= nil end },
  { name = "BootyBayBroker", get = brokerPrice, installed = function() return bootyBayBroker() ~= nil end },
}

-- The names of the auction addons Need can read prices from, in the order it asks them.
function Price.Installed()
  local out = {}
  for _, source in ipairs(SOURCES) do
    if source.installed() then out[#out + 1] = source.name end
  end
  return out
end

local cache, cached = {}, 0

function Price.Forget()
  cache, cached = {}, 0
end

-- { copper, age (seconds, or nil), coarse (age only to the day), source } or nil.
function Price.Lookup(link)
  if type(link) ~= "string" then return nil end
  local now = N.Now()
  local hit = cache[link]
  if hit and now - hit.at < (hit.copper and KEEP or RETRY) then return hit.copper and hit or nil end
  if not hit then
    cached = cached + 1
    if cached > 200 then Price.Forget() end
  end
  hit = { at = now }
  for _, source in ipairs(SOURCES) do
    local copper, age, coarse = source.get(link)
    if copper then
      hit.copper, hit.age, hit.coarse, hit.source = copper, age, coarse, source.name
      break
    end
  end
  cache[link] = hit
  return hit.copper and hit or nil
end

-- Words -----------------------------------------------------------------------------------------

-- An amount with the game's gold, silver or copper coin after it, the way the game writes
-- money (its own GOLD_AMOUNT_TEXTURE and the rest). With the game's colorblind mode on, a
-- letter instead, as the game does.
local COINS = {
  gold = { template = "GOLD_AMOUNT_TEXTURE", icon = "Interface\\MoneyFrame\\UI-GoldIcon", letter = "|cffffd700g|r" },
  silver = { template = "SILVER_AMOUNT_TEXTURE", icon = "Interface\\MoneyFrame\\UI-SilverIcon", letter = "|cffc7c7cfs|r" },
  copper = { template = "COPPER_AMOUNT_TEXTURE", icon = "Interface\\MoneyFrame\\UI-CopperIcon", letter = "|cffeda55fc|r" },
}

local function colorblind()
  if ENABLE_COLORBLIND_MODE == "1" then return true end
  return C_CVar and call(C_CVar.GetCVarBool, "colorblindMode") == true or false
end

-- size: the coin's size (0: as tall as the text).
local function coin(amount, kind, size)
  local c = COINS[kind]
  if colorblind() then return amount .. c.letter end
  local template = _G[c.template]
  if type(template) == "string" then
    local ok, text = pcall(string.format, template, amount, size, size)
    if ok and type(text) == "string" then return text end
  end
  return amount .. "|T" .. c.icon .. ":" .. size .. ":" .. size .. ":2:0|t"
end

-- 12 gold, 4 gold 50 silver, 35 silver, 7 silver 20 copper, 80 copper (each with its coin):
-- short enough for under an icon. size: the coins' size (0 or nil: as tall as the text).
function Price.Money(copper, size)
  copper, size = math.floor(copper + 0.5), size or 0
  local g, s, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
  if g >= 10 then return coin(g, "gold", size) end
  if g >= 1 then return s > 0 and (coin(g, "gold", size) .. " " .. coin(s, "silver", size)) or coin(g, "gold", size) end
  if s >= 10 then return coin(s, "silver", size) end
  if s >= 1 then return c > 0 and (coin(s, "silver", size) .. " " .. coin(c, "copper", size)) or coin(s, "silver", size) end
  return coin(c, "copper", size)
end

-- today, 3d ago (to the day); <1h ago, 5h ago, 2d ago (to the hour). Grey, orange once old.
function Price.Age(age, coarse)
  if type(age) ~= "number" then return nil end
  local days = math.floor(age / DAY)
  local text
  if coarse then
    text = days == 0 and L["today"] or L["%dd ago"]:format(days)
  elseif age < HOUR then
    text = L["<1h ago"]
  elseif age < DAY then
    text = L["%dh ago"]:format(math.floor(age / HOUR))
  else
    text = L["%dd ago"]:format(days)
  end
  return (days >= OLD_DAYS and "|cffff9933" or "|cff9d9d9d") .. text .. "|r"
end

local BOE = "|cffff3333BOE|r"

-- What there is to show for an item: whether it binds when equipped (if the BOE tag is on),
-- and its price (if prices are on; none for bind on pickup items: they can't be sold).
local function facts(drop)
  local showBoe, showPrice = N.Get("boe") ~= "hide", N.Get("ah") ~= "hide"
  if not (showBoe or showPrice) or type(drop) ~= "table" then return false, nil end
  local link = readable(drop.link)
  if type(link) ~= "string" then return false, nil end
  local bind = bindType(link)
  local soulbound = bind == BIND_ON_PICKUP or (bind == nil and drop.bop == true)
  return showBoe and bind == BIND_ON_EQUIP, showPrice and not soulbound and Price.Lookup(link) or nil
end

local ICON_COIN = 10 -- the coins under the icon, a little smaller than the numbers

-- The price and how old it is, for under the item's icon ("5g 50s  1d ago", with coins), or nil.
function Price.IconText(drop)
  local _, price = facts(drop)
  if not price then return nil end
  local money, age = Price.Money(price.copper, ICON_COIN), Price.Age(price.age, price.coarse)
  return age and (money .. "  " .. age) or money
end

-- The words on the right of an item's line, longest first, for a line with less room. With the
-- price under the item's icon: just BOE. Without (a line on its own): BOE, price and age; BOE
-- and price; BOE. Empty when there's nothing to say.
function Price.Tags(drop, onIcon)
  local boe, price = facts(drop)
  local out = {}
  local function add(...)
    local parts = {}
    for i = 1, select("#", ...) do
      local part = select(i, ...)
      if part then parts[#parts + 1] = part end
    end
    if #parts > 0 then out[#out + 1] = table.concat(parts, "  ") end
  end
  if price and not onIcon then
    local money, age = Price.Money(price.copper), Price.Age(price.age, price.coarse)
    if age then add(boe and BOE or nil, money, age) end
    if boe then add(BOE, money) else add(money) end
  end
  if boe then add(BOE) end
  return out
end

-- A new scan may have come in at the auction house: ask again, and note Auctioneer's scan time.
local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:SetScript("OnEvent", function()
  Price.Forget()
  Price.AuctioneerScan()
end)
Price.events = events
