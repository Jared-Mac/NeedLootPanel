-- Need's words in the player's language. Need is written in English, and each language file
-- (Locale_deDE.lua and the rest) hands over its words for the English ones. L["Roll history"]
-- is "Roll history" in English and "Würfelverlauf" in German; anything a language doesn't
-- have shows in English. The words from the game itself (loot lines in chat, item names) are
-- already in the player's language.
local _, N = ...

N.LANGS = N.LANGS or {} -- every language's words, by the game's locale ("deDE")
local words = {}        -- the player's language

N.L = setmetatable({}, {
  __index = function(_, english)
    local said = words[english]
    if type(said) == "string" and said ~= "" then return said end
    return english
  end,
})

-- One Spanish for Spain and Latin America.
local SAME = { esMX = "esES" }

function N.SetLocale(locale)
  N.LOCALE = type(locale) == "string" and locale or "enUS"
  words = N.LANGS[N.LOCALE] or N.LANGS[SAME[N.LOCALE] or ""] or {}
end

-- Each language file: Need.AddLanguage("deDE", { ["Roll history"] = "Würfelverlauf", ... }).
function N.AddLanguage(locale, list)
  N.LANGS[locale] = list
  N.SetLocale(N.LOCALE)
end

do
  local ok, locale = pcall(function() return GetLocale() end)
  N.SetLocale(ok and locale or "enUS")
end

-- A count in words: N.Count(3, "%d item", "%d items") is "3 items". Russian has a third form
-- for 2 to 4 (and 22 to 24...), kept under the many form's words with "|few" after them;
-- French counts 0 as one.
function N.Count(n, one, many)
  n = tonumber(n) or 0
  local form = many
  if N.LOCALE == "ruRU" then
    local last, lastTwo = n % 10, n % 100
    if last == 1 and lastTwo ~= 11 then
      form = one
    elseif last >= 2 and last <= 4 and (lastTwo < 12 or lastTwo > 14) then
      form = words[many .. "|few"] and (many .. "|few") or many
    end
  elseif N.LOCALE == "frFR" then
    if n <= 1 then form = one end
  elseif n == 1 then
    form = one
  end
  return (words[form] or N.L[form]):format(n)
end
