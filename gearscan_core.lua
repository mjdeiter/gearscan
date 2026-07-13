-- gearscan_core.lua
-- Project Lazarus – Shared scan logic for GearScan (controller + agent)
-- Version: 1.8.0
--
-- CHANGELOG:
-- v1.0.0 - Initial release
-- v1.1.0 - Added ignore list: loadIgnoreList/saveIgnoreList/isIgnored. scanBagsForForsaken
--          and scanIniForForsaken now accept an ignoreList and filter matches against it.
--          scanAndBroadcast() loads the current ignore list fresh on every call.
-- v1.2.0 - Added findMissingFromIni(bagItems, iniMentions): given one character's already
--          ignore-filtered results, returns bag items with no matching ini mention line.
--          Pure string comparison, no mq calls, safe to call from anywhere including GUI draw.
-- v1.3.0 - Wired findMissingFromIni() into scanAndBroadcast(): missing items are now sent
--          as MISSING:: reports (same wire format as BAG/INI), computed from the already
--          ignore-filtered bag/ini lists so the ignore list is honored automatically.
--          DONE detail extended from "bagCount,iniCount" to "bagCount,iniCount,missingCount".
-- v1.4.0 - Reduced group chat spam via batched /gsay messages (superseded by v1.5.0 below --
--          batching still visibly spammed group chat, just less of it).
-- v1.5.0 - REMOVED /gsay entirely. All boxed characters already share one MacroQuest
--          install/config folder, so agents now write their results to a plain Lua file
--          in that shared folder via writeReport() instead of shouting them into group
--          chat; the controller polls for each character's file by name via readReport().
--          scanAndBroadcast() replaced with scanAndReport().
-- v1.6.0 - Generalized beyond the single hardcoded 'forsaken' string. Added SEARCH_TERMS
--          config file + loadSearchTerms()/saveSearchTerms(), same load/save pattern as
--          the ignore list. scanBagsForForsaken/scanIniForForsaken renamed to scanBags/
--          scanIni and now take a `terms` list, matching an item/line if it contains ANY
--          configured term (still substring, case-insensitive). Defaults to {'forsaken'}
--          when no terms file exists yet, so existing setups behave identically until a
--          term is added or removed via the GUI. scanLocal() now loads terms alongside
--          the ignore list on every call, same as before.
-- v1.6.1 - Fixed 'attempt to call field unpack (a nil value)' crash on loadSearchTerms():
--          table.unpack() is Lua 5.2+, MQNext's Lua runtime is 5.1-based and doesn't
--          have it. Replaced with a manual copyList() helper.
-- v1.7.0 - Scan only ever covered bag container slots (23-32) -- worn/equipped items
--          (weapon, armor, jewelry, etc.) were never checked at all. Added scanWorn(),
--          which checks worn slots 0-22 against the same terms/ignore list, and
--          scanItems(), which combines scanWorn()+scanBags() into one list -- this is
--          now what scanLocal() calls instead of scanBags() alone. findMissingFromIni()
--          updated to extract the item name from either entry format (" -- Bag# SlotX"
--          or " -- Worn (SlotName)"). writeReport()'s 'bag' field renamed to 'items'
--          to reflect that it's no longer bags-only.
--          DEFAULT_TERMS changed from {'forsaken'} to {} -- a first-time install (no
--          gearscan_terms.lua yet) now starts with zero search terms instead of
--          being preloaded with "forsaken". GUI no longer blocks removing the last term.
-- v1.8.0 - Renamed project from ForsakenScan to GearScan (scan target had already
--          generalized past "Forsaken" in v1.6.0/v1.7.0; the name hadn't caught up).
--          File renamed forsakenscan_core.lua -> gearscan_core.lua. Config file paths
--          renamed to match: forsakenscan_ignore.lua -> gearscan_ignore.lua,
--          forsakenscan_terms.lua -> gearscan_terms.lua, forsakenscan_reports/ ->
--          gearscan_reports/. NOTE: this means existing ignore lists, search terms, and
--          in-flight report files under the old forsakenscan_* names are NOT picked up
--          automatically -- they're still on disk under the old filenames but nothing
--          reads them anymore. Re-add any configured ignore entries/search terms once
--          after upgrading, or manually rename the three config files/folder.

local mq = require('mq')

local core = {}

core.INI_DIR      = 'C:\\Games\\MacroQuest\\config\\e3 Bot Inis'
core.IGNORE_FILE  = mq.configDir .. '/gearscan_ignore.lua'
core.TERMS_FILE   = mq.configDir .. '/gearscan_terms.lua'
core.REPORT_DIR   = mq.configDir .. '/gearscan_reports'
core.DEFAULT_TERMS = {}   -- no preloaded term -- a fresh install scans for nothing until
                          -- terms are added via the GUI

-- Standard EQ worn-equipment slot order (invslot 0-22). Bag/container slots start at 23,
-- which is what scanBags() already covers -- these are the slots scanBags() does NOT see.
core.WORN_SLOT_NAMES = {
    [0]  = 'Charm',        [1]  = 'Left Ear',     [2]  = 'Head',
    [3]  = 'Face',         [4]  = 'Right Ear',    [5]  = 'Neck',
    [6]  = 'Shoulder',     [7]  = 'Arms',         [8]  = 'Back',
    [9]  = 'Left Wrist',   [10] = 'Right Wrist',  [11] = 'Range',
    [12] = 'Hands',        [13] = 'Primary',      [14] = 'Secondary',
    [15] = 'Left Finger',  [16] = 'Right Finger', [17] = 'Chest',
    [18] = 'Legs',         [19] = 'Feet',         [20] = 'Waist',
    [21] = 'Power Source', [22] = 'Ammo',
}

local reportDirEnsured = false
local function ensureReportDir()
    if reportDirEnsured then return end
    -- Shared config folder across all boxed characters -- same mechanism the ignore
    -- list already relies on. 2>nul silences the harmless "already exists" case.
    os.execute('mkdir "' .. core.REPORT_DIR:gsub('/', '\\') .. '" 2>nul')
    reportDirEnsured = true
end

function core.loadIgnoreList()
    local f = io.open(core.IGNORE_FILE, 'r')
    if not f then return {} end
    local content = f:read('*a')
    f:close()
    local chunk = load(content)
    if not chunk then return {} end
    local ok, data = pcall(chunk)
    if ok and type(data) == 'table' and type(data.ignored) == 'table' then
        return data.ignored
    end
    return {}
end

function core.saveIgnoreList(list)
    local f = io.open(core.IGNORE_FILE, 'w')
    if not f then return false end
    f:write('return {\n  ignored = {\n')
    for _, entry in ipairs(list) do
        f:write(string.format('    %q,\n', entry))
    end
    f:write('  }\n}\n')
    f:close()
    return true
end

-- table.unpack is Lua 5.2+ only; MQNext's Lua runtime is 5.1-based and doesn't have
-- it (unpack is a global there instead, and not guaranteed either) -- copy manually.
local function copyList(list)
    local out = {}
    for i, v in ipairs(list) do out[i] = v end
    return out
end

-- Search terms: what to scan bags/worn items/inis FOR (as opposed to the ignore list,
-- which is what to exclude from matches). Same load/save shape as the ignore list.
-- Falls back to DEFAULT_TERMS (empty) when the file doesn't exist yet, so a fresh
-- install starts with nothing configured rather than being preloaded with a term.
function core.loadSearchTerms()
    local f = io.open(core.TERMS_FILE, 'r')
    if not f then return copyList(core.DEFAULT_TERMS) end
    local content = f:read('*a')
    f:close()
    local chunk = load(content)
    if not chunk then return copyList(core.DEFAULT_TERMS) end
    local ok, data = pcall(chunk)
    if ok and type(data) == 'table' and type(data.terms) == 'table' and #data.terms > 0 then
        return data.terms
    end
    return copyList(core.DEFAULT_TERMS)
end

function core.saveSearchTerms(list)
    local f = io.open(core.TERMS_FILE, 'w')
    if not f then return false end
    f:write('return {\n  terms = {\n')
    for _, entry in ipairs(list) do
        f:write(string.format('    %q,\n', entry))
    end
    f:write('  }\n}\n')
    f:close()
    return true
end

function core.isIgnored(text, ignoreList)
    if not ignoreList or #ignoreList == 0 then return false end
    local lower = text:lower()
    for _, entry in ipairs(ignoreList) do
        if entry ~= '' and lower:find(entry:lower(), 1, true) then
            return true
        end
    end
    return false
end

-- True if `text` contains ANY of the configured search terms (substring, case-insensitive).
local function matchesAnyTerm(text, terms)
    if not terms or #terms == 0 then return false end
    local lower = text:lower()
    for _, term in ipairs(terms) do
        if term ~= '' and lower:find(term:lower(), 1, true) then
            return true
        end
    end
    return false
end

function core.scanBags(terms, ignoreList)
    local found = {}
    for bagSlot = 23, 32 do
        local bagItem = mq.TLO.Me.Inventory(bagSlot)
        if bagItem() then
            local slots = bagItem.Container()
            if slots and slots > 0 then
                for i = 1, slots do
                    local item = bagItem.Item(i)
                    if item() and item.Name() then
                        local name = item.Name()
                        if matchesAnyTerm(name, terms) and not core.isIgnored(name, ignoreList) then
                            table.insert(found, string.format('%s -- Bag%d Slot%d', name, bagSlot - 22, i))
                        end
                    end
                end
            end
        end
    end
    return found
end

-- Checks the 23 worn/equipped slots (weapon, armor, jewelry, etc.) -- these are
-- direct items, not containers, so no sub-slot loop like scanBags() needs.
function core.scanWorn(terms, ignoreList)
    local found = {}
    for slot = 0, 22 do
        local item = mq.TLO.Me.Inventory(slot)
        if item() and item.Name() then
            local name = item.Name()
            if matchesAnyTerm(name, terms) and not core.isIgnored(name, ignoreList) then
                local slotName = core.WORN_SLOT_NAMES[slot] or ('Slot' .. slot)
                table.insert(found, string.format('%s -- Worn (%s)', name, slotName))
            end
        end
    end
    return found
end

-- Combines worn-equipment and bag-container matches into one list. This is what
-- scanLocal() calls now -- scanBags()/scanWorn() stay separately callable for
-- anything that only cares about one or the other.
function core.scanItems(terms, ignoreList)
    local found = core.scanWorn(terms, ignoreList)
    for _, entry in ipairs(core.scanBags(terms, ignoreList)) do
        table.insert(found, entry)
    end
    return found
end

function core.scanIni(terms, ignoreList)
    local mentions = {}
    local myName  = mq.TLO.Me.Name() or ''
    local iniPath = core.INI_DIR .. '/' .. myName .. '_Lazarus.ini'

    local f = io.open(iniPath, 'r')
    if not f then
        table.insert(mentions, '(could not open ' .. iniPath .. ')')
        return mentions
    end

    local section = '(top)'
    local lineNum = 0
    for line in f:lines() do
        lineNum = lineNum + 1
        local sec = line:match('^%[(.-)%]%s*$')
        if sec then
            section = sec
        elseif matchesAnyTerm(line, terms) then
            local trimmed = line:match('^%s*(.-)%s*$')
            if not core.isIgnored(trimmed, ignoreList) then
                table.insert(mentions, string.format('[%s] L%d: %s', section, lineNum, trimmed))
            end
        end
    end
    f:close()
    return mentions
end

-- Given one character's already ignore-filtered items and ini mentions, return the
-- subset of items whose item name has no matching ini mention line. Entries can be
-- either format scanItems() produces: "Name -- Bag# Slot#" or "Name -- Worn (Slot)".
function core.findMissingFromIni(items, iniMentions)
    local missing = {}
    for _, itemEntry in ipairs(items) do
        local itemName = itemEntry:match('^(.-) %-%- ') or itemEntry
        local found = false
        for _, iniEntry in ipairs(iniMentions) do
            if iniEntry:lower():find(itemName:lower(), 1, true) then
                found = true
                break
            end
        end
        if not found then
            table.insert(missing, itemEntry)
        end
    end
    return missing
end

-- Runs the scan and returns results directly with no side effects at all. Use this
-- when the caller already has (or is about to locally record) its own data and has
-- no need to write or send anything anywhere.
function core.scanLocal()
    local myName       = mq.TLO.Me.Name() or 'Unknown'
    local terms         = core.loadSearchTerms()
    local ignoreList    = core.loadIgnoreList()
    local items         = core.scanItems(terms, ignoreList)
    local iniMentions   = core.scanIni(terms, ignoreList)
    local missingItems  = core.findMissingFromIni(items, iniMentions)
    return myName, items, iniMentions, missingItems
end

-- Writes one character's scan results to the shared report folder as a plain Lua
-- table (same load()/pcall() pattern already used for the ignore list). No chat
-- involved at all.
function core.writeReport(charName, items, iniMentions, missingItems)
    ensureReportDir()
    local path = core.REPORT_DIR .. '/' .. charName .. '.lua'
    local f = io.open(path, 'w')
    if not f then return false end

    local function writeList(fieldName, list)
        f:write('  ' .. fieldName .. ' = {\n')
        for _, entry in ipairs(list) do
            f:write(string.format('    %q,\n', entry))
        end
        f:write('  },\n')
    end

    f:write('return {\n')
    f:write(string.format('  character = %q,\n', charName))
    f:write(string.format('  timestamp = %d,\n', os.time()))
    writeList('items', items)
    writeList('ini', iniMentions)
    writeList('missing', missingItems)
    f:write('}\n')
    f:close()
    return true
end

-- Reads back one character's report file. Returns nil if it doesn't exist yet or is
-- malformed (e.g. still mid-write) -- callers should just try again on a later poll.
function core.readReport(charName)
    local path = core.REPORT_DIR .. '/' .. charName .. '.lua'
    local f = io.open(path, 'r')
    if not f then return nil end
    local content = f:read('*a')
    f:close()
    local chunk = load(content)
    if not chunk then return nil end
    local ok, data = pcall(chunk)
    if ok and type(data) == 'table' then
        return data
    end
    return nil
end

-- Runs the scan and writes the results to this character's report file. Used by
-- remote agents, who have no other way to get their data back to the controller.
-- The controller's own contribution should use scanLocal() directly instead -- it
-- doesn't need to round-trip through a file just to read its own data back.
function core.scanAndReport()
    local myName, items, iniMentions, missingItems = core.scanLocal()
    core.writeReport(myName, items, iniMentions, missingItems)
    return myName, items, iniMentions, missingItems
end

return core
