local addonName, ns = ...

local TICK = 0.5

-- A timed swap not active after this long was dropped. Stays under the shortest interval of 2 s.
local TAKE_TIME = 1.5
local MISSES_TO_BLOCK = 2

local NEEDS_SPELLS = "needs two ticked tracking spells this character knows"
local ON_COOLDOWN = "on cooldown"

-- Blizzard's popup for ADDON_ACTION_FORBIDDEN offers to disable the addon as its first button.
local FORBIDDEN_HINT = " Choose Ignore in Blizzard's warning."

-- Both ranks share one key, so a tick holds on every character. Other spells use their spell ID.
local KIND_BY_SPELL = { [2383] = "herb", [8387] = "herb", [2580] = "ore", [8388] = "ore" }

-- Movement and steering bindings. A key that starts travel skips the standing still check.
local INPUT_FUNCTIONS = {
  { name = "MoveForwardStart", startsMoving = true },
  { name = "MoveBackwardStart", startsMoving = true },
  { name = "StrafeLeftStart", startsMoving = true },
  { name = "StrafeRightStart", startsMoving = true },
  { name = "MoveAndSteerStart", startsMoving = true },
  { name = "TurnLeftStart" },
  { name = "TurnRightStart" },
  { name = "JumpOrAscendStart" },
  { name = "TurnOrActionStart" },
  { name = "CameraOrSelectOrMoveStart" },
}

local ticker
local lastSwap = 0
local swapping = false
local inputMode = false
local blocked = false
local pendingKey, pendingAt, misses = nil, 0, 0

local function TrackingKey(spellID)
  return KIND_BY_SPELL[spellID] or spellID
end

-- Known tracking spells in menu order and the active one, read fresh because indices can shift.
function ns.ReadTracking()
  local spells, seen, active = {}, {}, nil
  for index = 1, C_Minimap.GetNumTrackingTypes() do
    local info = C_Minimap.GetTrackingInfo(index)
    if info and info.type == "spell" and info.spellID then
      info.index, info.key = index, TrackingKey(info.spellID)
      if not seen[info.key] then
        seen[info.key] = true
        spells[#spells + 1] = info
      end
      if info.active then active = info end
    end
  end
  return spells, active
end

local function TickedSpells(spells)
  local ticked = {}
  for _, info in ipairs(spells) do
    if ns.db.ticked[info.key] then ticked[#ticked + 1] = info end
  end
  return ticked
end

-- The ticked spell after the active one, wrapping round, or the first when none of them is on.
local function NextSpell(ticked, active)
  for position, info in ipairs(ticked) do
    if active and info.key == active.key then return ticked[position % #ticked + 1] end
  end
  return ticked[1]
end

-- A secret cast name cannot be compared, so it counts as a cast in progress.
local function IsCasting()
  local casting, channeling = UnitCastingInfo("player"), UnitChannelInfo("player")
  return not ns.CanAccess(casting) or not ns.CanAccess(channeling) or casting ~= nil or channeling ~= nil
end

local function IsEnemy(unit)
  return UnitCanAttack("player", unit) and not UnitIsDead(unit)
end

-- isActive is never secret and covers the global cooldown too.
local function OnCooldown(spellID)
  local cooldown = C_Spell.GetSpellCooldown(spellID)
  return cooldown and cooldown.isActive
end

local function WaitReason(ticked, active, target, startsMoving)
  if blocked then return "Blizzard blocks it until you type /reload" end
  if #ticked < 2 then return NEEDS_SPELLS end
  if active and not ns.db.ticked[active.key] then return "another tracking is on" end
  if InCombatLockdown() or UnitAffectingCombat("player") then return "in combat" end
  if UnitIsDeadOrGhost("player") then return "dead or a ghost" end
  if UnitOnTaxi("player") then return "on a flight" end
  if IsInInstance() then return "in an instance" end
  if IsResting() then return "resting in a town or inn" end
  if not startsMoving and not IsPlayerMoving() then return "standing still" end
  if IsCasting() then return "casting" end
  if LootFrame:IsShown() then return "looting" end
  -- A pull should never start on a global cooldown the swap spent.
  if IsEnemy("target") or IsEnemy("mouseover") then return "an enemy is targeted or under the cursor" end
  if OnCooldown(target.spellID) then return ON_COOLDOWN end
end

local function Plan(startsMoving)
  local spells, active = ns.ReadTracking()
  local ticked = TickedSpells(spells)
  local target = NextSpell(ticked, active)
  return WaitReason(ticked, active, target, startsMoving), target
end

-- Every swap starts a global cooldown, so a cooldown reads as running, not as waiting.
function ns.StatusText()
  if not ns.db.enabled then return "Swap is off." end
  local reason = Plan()
  if reason and reason ~= ON_COOLDOWN then return "Swap waits: " .. reason .. "." end
  return inputMode and "Swapping on your movement keys." or "Swapping."
end

local function TrySwap(startsMoving)
  -- Half a tick of slack keeps the swap on its interval when a tick lands early.
  if GetTime() - lastSwap < ns.db.interval - TICK / 2 then return end

  local reason, target = Plan(startsMoving)
  if reason then return end

  lastSwap = GetTime()

  -- Set before the call, because the cast event or a block can arrive inside it.
  if not inputMode then pendingKey, pendingAt = target.key, lastSwap end
  swapping = true
  C_Minimap.SetTracking(target.index, true)
  swapping = false
end

local function EnterInputMode(line)
  inputMode = true
  pendingKey = nil
  ns.ApplySwap()

  for _, input in ipairs(INPUT_FUNCTIONS) do
    hooksecurefunc(input.name, function()
      if ns.db.enabled then TrySwap(input.startsMoving) end
    end)
  end
  ns.Print(line)
end

-- A timed swap the client drops without an event counts as a miss, misses in a row as a block.
local function CheckTaken()
  if not pendingKey or GetTime() - pendingAt < TAKE_TIME then return end

  local _, active = ns.ReadTracking()
  local took = active and active.key == pendingKey
  pendingKey = nil
  misses = took and 0 or misses + 1
  if misses >= MISSES_TO_BLOCK then
    EnterInputMode("Timed swaps did not take, so the swap now runs on your movement keys.")
  end
end

local function OnTick()
  CheckTaken()
  if not inputMode then TrySwap() end
end

-- The cast event confirms a swap before the tracking list does. A secret spell ID confirms nothing.
local function OnCastSucceeded(spellID)
  if pendingKey and ns.CanAccess(spellID) and TrackingKey(spellID) == pendingKey then
    pendingKey, misses = nil, 0
  end
end

-- The first block moves the swap to the movement keys, a block there stops it until /reload.
local function OnBlocked(event, blockedAddon)
  if not swapping or blockedAddon ~= addonName then return end

  local hint = event == "ADDON_ACTION_FORBIDDEN" and FORBIDDEN_HINT or ""
  if not inputMode then
    EnterInputMode("Blizzard blocked timed swaps, so the swap now runs on your movement keys." .. hint)
  elseif not blocked then
    blocked = true
    ns.Print("Blizzard blocks the swap on movement keys too, so it stays off until you type /reload." .. hint)
  end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
events:SetScript("OnEvent", function(_, event, ...)
  if event == "UNIT_SPELLCAST_SUCCEEDED" then
    OnCastSucceeded(select(3, ...))
  else
    OnBlocked(event, ...)
  end
end)

-- The ticker runs only while the swap is on and timed swaps work.
function ns.ApplySwap()
  local wanted = ns.db.enabled and not inputMode
  if wanted and not ticker then
    pendingKey, misses = nil, 0
    ticker = C_Timer.NewTicker(TICK, OnTick)
  elseif not wanted and ticker then
    ticker:Cancel()
    ticker = nil
  end
end

function ns.ToggleSwap()
  ns.db.enabled = not ns.db.enabled
  ns.ApplySwap()
  ns.RefreshSettings()

  if not ns.db.enabled then
    ns.Print("Swap off.")
  elseif blocked then
    ns.Print("Swap stays off until you type /reload, because Blizzard blocks it.")
  elseif Plan() == NEEDS_SPELLS then
    ns.Print("Swap " .. NEEDS_SPELLS .. ". Tick them in the settings.")
  else
    ns.Print("Swap on.")
  end
end

ns.OnSettingsLoaded(ns.ApplySwap)
