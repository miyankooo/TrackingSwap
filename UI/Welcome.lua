local addonName, ns = ...

-- Blizzard sends every click on an addon link to all addons through SetItemRef.
local LINK = LinkTypes.AddOn .. ":" .. addonName

local function SurfaceLink(label)
  return NORMAL_FONT_COLOR:WrapTextInColorCode(LinkUtil.FormatLink(LinkTypes.AddOn, "[" .. label .. "]", addonName))
end

function ns.PrintWelcome()
  ns.Print("Swaps your tracking spells as you move, such as Find Herbs and Find Minerals. Open the "
    .. SurfaceLink(SETTINGS) .. " or type /ts to turn it on.")
end

-- A link from restricted content can be secret, so it is checked before the comparison.
EventRegistry:RegisterCallback("SetItemRef", function(_, link)
  if ns.CanAccess(link) and link == LINK then ns.OpenSettings() end
end, ns)

EventUtil.ContinueOnPlayerLogin(function()
  if ns.firstRun then ns.PrintWelcome() end
end)
