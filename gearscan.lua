-- gearscan.lua
-- Project Lazarus – Group-wide scan for configurable search terms + per-character ini cross-reference
-- Version: 1.8.0
-- Author: Alektra <Lederhosen>
--
-- CHANGELOG:
-- v1.0.0 - Initial release
-- v1.0.1 - Fixed ini path (exact CharName_Lazarus.ini) and onData payload parsing
-- v1.1.0 - "Scan Group" now launches gearscan_agent.lua on every other boxed character
--          via '/e3bcg /lua run gearscan_agent'. Shared scan logic moved to
--          gearscan_core.lua.
-- v1.1.1 - Fixed "Cannot delay from non-yieldable thread" crash: button handlers no longer
--          call core.scanAndBroadcast() directly. Buttons now just set a pending-action
--          flag; the actual scan+broadcast runs from mainLoop().
-- v1.2.0 - Added Ignore List section: add/remove item name substrings to exclude from
--          future scans. Shared config file (gearscan_ignore.lua), so it filters
--          every boxed character's agent scan too, not just the controller.
-- v1.3.0 - Added "Missing from INI" reporting: every scan now also shows which matched
--          bag items have no matching mention anywhere in the character's ini, using
--          core.findMissingFromIni(). Honors the ignore list automatically since it's
--          computed from the already ignore-filtered bag/ini results.
-- v1.4.0 - Fixed SCRIPT_VERSION constant not being bumped in v1.3.0 (window title was
--          stuck on an old version). Reduced group chat spam via batched /gsay messages
--          (superseded by v1.5.0 below).
-- v1.5.0 - Removed /gsay-based reporting entirely. All boxed characters already share
--          one MacroQuest config folder, so remote agents write their results to a file
--          there via core.scanAndReport() instead of shouting them into chat. The
--          controller polls for each expected character's report file by name in
--          mainLoop() instead of listening for a chat event. Zero group chat output.
-- v1.6.0 - No longer hardcoded to "Forsaken". Added a Search Terms panel (same
--          add/remove UI pattern as the Ignore List) backed by core.loadSearchTerms()/
--          saveSearchTerms(), so any set of item/ini substrings can be scanned for --
--          defaults to {'forsaken'} until you add your own. Header text and section
--          labels generalized from "Forsaken items" to "matched items" accordingly.
-- v1.7.0 - Scan previously only checked bag slots, never worn/equipped items -- core
--          v1.7.0's scanItems() (worn + bags combined) fixes that, so results here
--          now include equipped gear too. Report field renamed from 'bag' to 'items'
--          to match core's new writeReport() (pollGroupReports() and recordLocal()
--          updated accordingly). "Bag items:" display label changed to "Items:" since
--          it's no longer bags-only. Search Terms panel no longer blocks removing the
--          last term -- a fresh install now starts with zero terms configured (core
--          v1.7.0's DEFAULT_TERMS is empty), so an empty list is the normal starting
--          state, not an error state. Added a hint line when no terms are configured.
-- v1.8.0 - Renamed project from ForsakenScan to GearScan. File renamed
--          forsakenscan.lua -> gearscan.lua; require() updated to gearscan_core;
--          launch command updated to '/e3bcg /lua run gearscan_agent'. SCRIPT_NAME
--          changed to 'GearScan' (window title, startup print). No logic changes --
--          see gearscan_core.lua v1.8.0 for the corresponding config file renames.

local mq    = require('mq')
local ImGui = require('ImGui')
local core  = require('gearscan_core')

local SCRIPT_NAME    = 'GearScan'
local SCRIPT_VERSION = '1.8.0'

local results           = {}
local resultOrder       = {}
local scanInProgress    = false
local expectedReporters = 0
local pendingAction     = nil
local pendingGroupNames = {}
local scanStartTime     = 0

local ignoreList     = core.loadIgnoreList()
local newIgnoreText   = ''

local searchTerms     = core.loadSearchTerms()
local newTermText     = ''

local function resetResults()
    results = {}
    resultOrder = {}
    pendingGroupNames = {}
end

local function ensureCharEntry(name)
    if not results[name] then
        results[name] = { items = {}, ini = {}, missing = {}, done = false }
        table.insert(resultOrder, name)
    end
    return results[name]
end

local function recordLocal(charName, msgType, detail)
    local entry = ensureCharEntry(charName)
    if msgType == 'ITEM' then
        table.insert(entry.items, detail)
    elseif msgType == 'INI' then
        table.insert(entry.ini, detail)
    elseif msgType == 'MISSING' then
        table.insert(entry.missing, detail)
    elseif msgType == 'DONE' then
        entry.done = true
    end
end

-- Records a full scan result (own or a polled-in remote character's) into the
-- results table in one go. No chat, no network -- just populating local state.
local function recordScanLocally(charName, items, iniMentions, missingItems)
    for _, item in ipairs(items)        do recordLocal(charName, 'ITEM', item) end
    for _, m    in ipairs(iniMentions)  do recordLocal(charName, 'INI', m) end
    for _, m    in ipairs(missingItems) do recordLocal(charName, 'MISSING', m) end
    recordLocal(charName, 'DONE', '')
end

local function addIgnoreEntry()
    local trimmed = newIgnoreText:match('^%s*(.-)%s*$')
    if trimmed == '' then return end
    for _, existing in ipairs(ignoreList) do
        if existing:lower() == trimmed:lower() then
            newIgnoreText = ''
            return
        end
    end
    table.insert(ignoreList, trimmed)
    core.saveIgnoreList(ignoreList)
    newIgnoreText = ''
end

local function removeIgnoreEntry(idx)
    table.remove(ignoreList, idx)
    core.saveIgnoreList(ignoreList)
end

local function addSearchTerm()
    local trimmed = newTermText:match('^%s*(.-)%s*$')
    if trimmed == '' then return end
    for _, existing in ipairs(searchTerms) do
        if existing:lower() == trimmed:lower() then
            newTermText = ''
            return
        end
    end
    table.insert(searchTerms, trimmed)
    core.saveSearchTerms(searchTerms)
    newTermText = ''
end

local function removeSearchTerm(idx)
    table.remove(searchTerms, idx)
    core.saveSearchTerms(searchTerms)
end

local open = true

local function requestGroupScan()
    resetResults()
    scanInProgress = true
    local memberCount = mq.TLO.Group.Members() or 0
    expectedReporters = memberCount + 1
    pendingGroupNames = {}
    for i = 1, memberCount do
        local nm = mq.TLO.Group.Member(i).Name()
        if nm then table.insert(pendingGroupNames, nm) end
    end
    scanStartTime = os.time()
    pendingAction = 'GROUP'
end

local function requestSelfScan()
    resetResults()
    scanInProgress = true
    expectedReporters = 1
    pendingAction = 'SELF'
end

local function reportedCount()
    local n = 0
    for _, name in ipairs(resultOrder) do
        if results[name].done then n = n + 1 end
    end
    return n
end

local function InputTextValue(label, current, maxlen)
    maxlen = maxlen or 64
    local a, b = ImGui.InputText(label, current, maxlen)
    if type(a) == 'boolean' then
        return b, a
    end
    return a, b
end

local function drawGUI()
    open, _ = ImGui.Begin(SCRIPT_NAME .. ' v' .. SCRIPT_VERSION, open)
    if not open then
        ImGui.End()
        return
    end

    if ImGui.Button('Scan Group') then requestGroupScan() end
    ImGui.SameLine()
    if ImGui.Button('Scan Me Only') then requestSelfScan() end
    ImGui.SameLine()
    if ImGui.Button('Clear') then
        resetResults()
        scanInProgress = false
        pendingAction = nil
    end

    if scanInProgress then
        ImGui.Text(string.format('Reporting: %d / %d', reportedCount(), expectedReporters))
        if expectedReporters > 0 and reportedCount() >= expectedReporters then
            scanInProgress = false
        end
    end

    ImGui.Separator()

    if ImGui.CollapsingHeader('Search Terms (' .. #searchTerms .. ')') then
        local newVal, changed = InputTextValue('##termInput', newTermText, 128)
        if changed then newTermText = newVal end
        ImGui.SameLine()
        if ImGui.Button('Add##termAdd') then addSearchTerm() end

        if #searchTerms == 0 then
            ImGui.TextColored(0.7, 0.7, 0.7, 1.0, '  No search terms configured -- add one above to scan.')
        else
            for i, entry in ipairs(searchTerms) do
                ImGui.Text('  ' .. entry)
                ImGui.SameLine()
                if ImGui.Button('Remove##term' .. i) then
                    removeSearchTerm(i)
                    break
                end
            end
        end
    end

    if ImGui.CollapsingHeader('Ignore List (' .. #ignoreList .. ')') then
        local newVal, changed = InputTextValue('##ignoreInput', newIgnoreText, 128)
        if changed then newIgnoreText = newVal end
        ImGui.SameLine()
        if ImGui.Button('Add##ignoreAdd') then addIgnoreEntry() end

        if #ignoreList == 0 then
            ImGui.Text('  (none)')
        else
            for i, entry in ipairs(ignoreList) do
                ImGui.Text('  ' .. entry)
                ImGui.SameLine()
                if ImGui.Button('Remove##ignore' .. i) then
                    removeIgnoreEntry(i)
                    break
                end
            end
        end
    end

    ImGui.Separator()

    for _, charName in ipairs(resultOrder) do
        local entry = results[charName]
        local statusTag = entry.done and '' or ' (scanning...)'
        if ImGui.CollapsingHeader(string.format('%s%s -- %d item(s), %d ini mention(s), %d missing',
                charName, statusTag, #entry.items, #entry.ini, #entry.missing)) then
            if #entry.items > 0 then
                ImGui.TextColored(1.0, 0.85, 0.3, 1.0, 'Items:')
                for _, item in ipairs(entry.items) do
                    ImGui.Text('  ' .. item)
                end
            end
            if #entry.ini > 0 then
                ImGui.TextColored(0.4, 0.8, 1.0, 1.0, 'INI mentions:')
                for _, m in ipairs(entry.ini) do
                    ImGui.TextWrapped('  ' .. m)
                end
            end
            if #entry.missing > 0 then
                ImGui.TextColored(1.0, 0.35, 0.3, 1.0, 'Missing from INI:')
                for _, m in ipairs(entry.missing) do
                    ImGui.TextWrapped('  ' .. m)
                end
            end
            if #entry.items == 0 and #entry.ini == 0 then
                ImGui.Text('  No matched items or ini mentions.')
            end
        end
    end

    ImGui.End()
end

mq.imgui.init(SCRIPT_NAME, drawGUI)

print('\at' .. SCRIPT_NAME .. ' v' .. SCRIPT_VERSION .. ' loaded')
print('\atOriginally created by Alektra <Lederhosen>')

-- Checks each remaining expected character's shared report file. Once a file shows
-- up with a timestamp from this scan (not a stale one from an earlier run), record
-- it and stop waiting on that character.
local function pollGroupReports()
    for i = #pendingGroupNames, 1, -1 do
        local nm = pendingGroupNames[i]
        local report = core.readReport(nm)
        if report and (report.timestamp or 0) >= scanStartTime then
            recordScanLocally(nm, report.items or {}, report.ini or {}, report.missing or {})
            table.remove(pendingGroupNames, i)
        end
    end
end

local function mainLoop()
    while open do
        mq.doevents()

        if pendingAction == 'GROUP' then
            -- Own data never needs to leave this client -- record it directly.
            recordScanLocally(core.scanLocal())
            -- Other boxed characters write their own report file (core v1.5.0+);
            -- pollGroupReports() below picks each one up once it appears.
            mq.cmd('/e3bcg /lua run gearscan_agent')
            pendingAction = nil
        elseif pendingAction == 'SELF' then
            recordScanLocally(core.scanLocal())
            pendingAction = nil
        end

        if #pendingGroupNames > 0 then
            pollGroupReports()
        end

        mq.delay(100)
    end
end

mainLoop()
