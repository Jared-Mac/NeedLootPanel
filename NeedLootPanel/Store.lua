local _, N = ...
local limit = 100
local copies = setmetatable({}, { __mode = "k" })

local function legacyEntry(r)
    local entry = {
        t = r.time, link = r.link, id = N.ItemID(r.link), wn = r.winner,
        icon = r.icon, boss = r.boss or r.zone, passed = r.result == "passed", players = {},
    }
    for _, p in ipairs(r.players or {}) do
        local kind, spec = p.choice
        if kind == "main" or kind == "off" then spec, kind = kind, N.NEED end
        if kind == "disenchant" then kind = N.GREED end
        local won = p.won or (r.winner and r.winner == p.name)
        entry.players[#entry.players+1] = { n=p.name, c=p.class, k=kind or N.WAITING,
            s=spec, r=p.roll, w=won, me=p.mine }
        if won then entry.wc, entry.wme = p.class, p.mine end
    end
    return entry
end

local function upgradeSettings(old, state)
    for from, to in pairs({price="ah", boe="boe", spec="spec"}) do
        if type(old[from]) == "boolean" then state[to] = old[from] and "show" or "hide" end
    end
    if type(old.rightMin) == "boolean" then state.rightMin = old.rightMin and "on" or "off" end
    if type(old.highlight) == "boolean" then state.fun = old.highlight and "on" or "off" end
    if type(old.quietChat) == "boolean" then state.chat = old.quietChat and "hide" or "show" end
    if type(old.combat) == "boolean" then state.combat = old.combat and "wait" or "show" end
    state.size, state.details, state.linger, state.picked = old.scale, old.details, old.linger, old.afterPick
    if type(old.textSize) == "number" then
        state.listSize = math.max(.6, math.min(1.6, math.floor(old.textSize / 13 * 10 + .5) / 10))
    end
    if old.position == "custom" and type(old.x) == "number" and type(old.cardTop or old.y) == "number" then
        state.spot = "free"
        state.pos = {point="TOPLEFT", x=old.x * UIParent:GetWidth() - 138 * (old.scale or 1),
            y=(old.cardTop or old.y) * UIParent:GetHeight()}
    end
end

function N.UpgradeSavedData()
    if type(NeedLootPanelDB) ~= "table" then NeedLootPanelDB = {} end
    local db = NeedLootPanelDB
    if type(NeedLootPanelState) ~= "table" then
        NeedLootPanelState = {}
        if type(db.settings) == "table" then upgradeSettings(db.settings, NeedLootPanelState) end
    end
    if type(db.archive) ~= "table" then
        local converted = {}
        local previous = type(db.history) == "table" and db.history or {}
        for i = math.min(#previous, limit), 1, -1 do
            if type(previous[i]) == "table" then converted[#converted+1] = legacyEntry(previous[i]) end
        end
        db.archive = converted
    end
end

function N.ArchivedRolls()
    return NeedLootPanelDB and NeedLootPanelDB.archive or {}
end

function N.ArchiveRoll(entry)
    local log = NeedLootPanelDB and NeedLootPanelDB.archive
    if not log then return end
    local record = copies[entry]
    if not record then
        record = {}
        copies[entry] = record
        log[#log+1] = record
        if #log > limit then table.remove(log, 1) end
    end
    -- Later history events can change the winner or a roll. Store independent
    -- tables so the per-run log and the long-lived archive serialize separately.
    record.t, record.link, record.id, record.icon = entry.t, entry.link, entry.id, entry.icon
    record.boss, record.passed, record.q = entry.boss, entry.passed, entry.q
    record.wn, record.wc, record.wme = entry.wn, entry.wc, entry.wme
    record.players = {}
    for i, player in ipairs(entry.players) do
        local row = {}
        for k,v in pairs(player) do row[k] = v end
        record.players[i] = row
    end
end
