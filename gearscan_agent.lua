-- gearscan_agent.lua
-- Project Lazarus – Lightweight GearScan agent (no GUI)
-- Launched remotely via '/e3bcg /lua run gearscan_agent' by the controller.
-- Scans this character's worn items + bags + ini for configured search terms, writes
-- the results to this character's shared report file, then exits.
-- Version: 1.2.0
--
-- CHANGELOG:
-- v1.0.0 - Initial release. Reported via core.scanAndBroadcast() (/gsay).
-- v1.1.0 - core.scanAndBroadcast() was removed in gearscan_core.lua v1.5.0 (no more
--          /gsay reporting -- all boxed characters share one MacroQuest config folder,
--          so results go to a file there instead). Switched to core.scanAndReport(),
--          which writes this character's results to that shared report file for the
--          controller to poll. Zero chat output now.
-- v1.2.0 - Renamed from forsakenscan_agent.lua to gearscan_agent.lua (project renamed
--          ForsakenScan -> GearScan since it now scans configurable terms across worn
--          items + bags, not just a hardcoded "Forsaken" bag check). require() updated
--          to gearscan_core; no logic changes.

local mq   = require('mq')
local core = require('gearscan_core')

core.scanAndReport()

print('\atGearScan agent: report written for ' .. (mq.TLO.Me.Name() or '?'))
-- No main loop -- script terminates here once the report is written.
