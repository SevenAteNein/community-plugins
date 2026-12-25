--!nonstrict
-- System Info bar button: the snowflake, in the colour of the bar's other
-- icons (the palette's on_surface), toggles the dropdown panel.
--
-- setImage draws an SVG as it is, without tinting it, so the snowflake is
-- written out in the wanted colour. Each colour has its own file, so a new
-- one is also a new path, and the bar loads it at once.

local PANEL_ID = "sevenatenein/system-info:panel"
local DEFAULT_ICON = "assets/snowflake-white.svg"
local COLOR_CHECK_MS = 1000 -- plugins aren't told when the palette changes

local source: string? = nil
local tintedColor = ""
local tintedPath = DEFAULT_ICON

local function tintedIcon(): string
  local color = noctalia.getColor("on_surface")
  if type(color) ~= "string" or color:match("^#%x%x%x%x%x%x$") == nil then
    return tintedPath
  end
  color = color:lower()
  if color == tintedColor then
    return tintedPath
  end
  tintedColor = color
  tintedPath = DEFAULT_ICON -- white: right as it is, and the fallback
  if color ~= "#ffffff" then
    source = source or noctalia.readFile(DEFAULT_ICON)
    local dir = noctalia.pluginDataDir()
    if type(source) == "string" and type(dir) == "string" then
      local path = dir .. "/snowflake-1-" .. color:sub(2) .. ".svg"
      -- Already there: another bar's button wrote it, and may be loading it.
      if noctalia.fileExists(path) or noctalia.writeFile(path, (source:gsub("#ffffff", color))) then
        tintedPath = path
      end
    end
  end
  return tintedPath
end

local function iconPath(): string
  local custom = noctalia.getConfig("icon_path")
  if type(custom) == "string" and custom ~= "" then
    return custom
  end
  return tintedIcon()
end

local shownPath = ""
local shownSize = 0

local function render()
  local size = tonumber(noctalia.getConfig("icon_size")) or 18
  local path = iconPath()
  if path ~= shownPath or size ~= shownSize then
    shownPath, shownSize = path, size
    barWidget.setImage(path, false, size)
  end
  barWidget.setTooltip(noctalia.tr("bar.tooltip"))
end

-- Picks up a new palette and new settings.
function update()
  noctalia.setUpdateInterval(COLOR_CHECK_MS)
  render()
end

function onClick()
  noctalia.togglePanel(PANEL_ID)
end
