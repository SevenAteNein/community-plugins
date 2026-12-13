--!nonstrict
-- System Info bar button: a white snowflake that toggles the dropdown panel.
-- setImage draws the SVG as it is (no palette tint), so the white stays white.

local PANEL_ID = "sevenatenein/system-info:panel"
local DEFAULT_ICON = "assets/snowflake-white.svg"

local function iconPath(): string
  local custom = noctalia.getConfig("icon_path")
  if type(custom) == "string" and custom ~= "" then
    return custom
  end
  return DEFAULT_ICON
end

local function render()
  local size = tonumber(noctalia.getConfig("icon_size")) or 18
  barWidget.setImage(iconPath(), false, size)
  barWidget.setTooltip(noctalia.tr("bar.tooltip"))
end

-- Nothing here changes on its own; the long interval only picks up new
-- settings without a reload.
function update()
  noctalia.setUpdateInterval(60000)
  render()
end

function onClick()
  noctalia.togglePanel(PANEL_ID)
end
