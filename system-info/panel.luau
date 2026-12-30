--!nonstrict
-- System Info panel, in three tabs:
--   Overview  fastfetch's report, one label / value row per module.
--   Pulse     live monitors with graphs (pulse.luau, from SystemPulse).
--   Load      a heatmap of CPU threads and GPU engines (load.luau).
-- IP addresses on both tabs show as asterisks until the eye button next to
-- one is pressed; that shows (or hides) all of them, on both tabs, until
-- the panel is closed.
--
-- Overview runs fastfetch without its logo. fastfetch reads the user's own
-- config, so the rows are whatever modules (and labels) that config lists,
-- in its order.
--
-- `fastfetch --pipe --logo none` prints, per line:
--   user@host            the title module
--   ---------            the separator module
--   Key: Value           every other module
-- plus blank or colour-only lines (break, colors), which are skipped.

local pulse = require("./pulse.luau")
local load = require("./load.luau")

local rows = {} -- { { key = string, value = string } }
local title = ""
local status = "loading" -- "loading" | "ready" | "missing" | "failed"
local errorText = ""
local copied = false
local running = false
local showClose = true
local tab = "overview" -- "overview" | "pulse" | "load"
local ipVisible = false
local MASK = "********"

-- fastfetch's address modules: "Local IP", "Local IP (eno1)", "Public IP".
local function isAddress(key: string): boolean
  return string.find(key, "IP", 1, true) ~= nil
end

local function shown(key: string, value: string): string
  if isAddress(key) and not ipVisible then
    return MASK
  end
  return value
end

local function trim(s: string): string
  return noctalia.string.trim(s)
end

local function parse(out: string)
  local parsed = {}
  local heading = ""
  for _, raw in string.split(out, "\n") do
    local line = trim(raw)
    if line == "" or string.match(line, "^%-+$") then
      continue
    end
    local colon = string.find(line, ": ", 1, true)
    if colon then
      table.insert(parsed, {
        key = trim(string.sub(line, 1, colon - 1)),
        value = trim(string.sub(line, colon + 2)),
      })
    elseif heading == "" and #parsed == 0 and string.find(line, "@", 1, true) then
      heading = line
    end
  end
  return parsed, heading
end

local function asText(): string
  local lines = {}
  if title ~= "" then
    table.insert(lines, title)
  end
  for _, row in rows do
    table.insert(lines, `{row.key}: {shown(row.key, row.value)}`)
  end
  return table.concat(lines, "\n")
end

local render -- forward declaration

local function refresh()
  if running then
    return
  end
  if not noctalia.commandExists("fastfetch") then
    status = "missing"
    render()
    return
  end
  running = true
  copied = false
  if #rows == 0 then
    status = "loading"
  end
  render()

  local extra = noctalia.getConfig("fastfetch_args")
  local cmd = "fastfetch --pipe --logo none"
  if type(extra) == "string" and extra ~= "" then
    cmd = `{cmd} {extra}`
  end

  noctalia.runAsync(cmd, function(result)
    running = false
    if result.exitCode == 0 and not result.timedOut then
      rows, title = parse(result.stdout)
      status = "ready"
    else
      status = "failed"
      errorText = trim(result.stderr ~= "" and result.stderr or (result.timedOut and "timed out" or `exit {result.exitCode}`))
    end
    render()
  end, 20000)
end

local function toggleIp()
  ipVisible = not ipVisible
  render()
end

local function eyeButton()
  return ui.button({
    glyph = ipVisible and "eye-off" or "eye",
    variant = "ghost",
    controlSize = "sm",
    tooltip = noctalia.tr(ipVisible and "panel.hide_ip" or "panel.show_ip"),
    onClick = toggleIp,
  })
end

local function row(key: string, value: string)
  local address = isAddress(key)
  local children = {
    ui.label({ text = key, width = 170, color = "primary", fontWeight = "medium", maxLines = 1 }),
    -- An address doesn't stretch, so the eye button sits right after it.
    ui.label({ text = shown(key, value), flexGrow = address and 0 or 1, color = "on_surface", maxLines = 4 }),
  }
  if address then
    table.insert(children, eyeButton())
    table.insert(children, ui.spacer({ flexGrow = 1 }))
  end
  return ui.row({ key = key, gap = 16, align = address and "center" or "start" }, children)
end

local function openShellSettings()
  noctalia.runAsync("noctalia msg settings-open", function(_result) end, 5000)
  panel.close()
end

-- The snowflake glows while the pointer is on it: three nested rings, each
-- a little more opaque towards the middle, in the theme's primary colour.
-- The glow fades in and out over GLOW_FADE_MS, driven by the panel's frame
-- ticks, which run only while it fades. The rings' padding stays when the
-- glow is off, so nothing shifts on hover. (A blurred glow would need the
-- compositing props of plugin API 52.)
local GLOW_FADE_MS = 180
local logoGlow = 0 -- 0 (off) .. 1 (full)
local logoGlowTarget = 0

local function onLogoHover(state)
  local target = state == "true" and 1 or 0
  if target ~= logoGlowTarget then
    logoGlowTarget = target
    panel.setNeedsFrameTick(true)
  end
end

function onFrameTick(deltaMs)
  local step = (tonumber(deltaMs) or 16) / GLOW_FADE_MS
  if logoGlow < logoGlowTarget then
    logoGlow = math.min(logoGlowTarget, logoGlow + step)
  else
    logoGlow = math.max(logoGlowTarget, logoGlow - step)
  end
  if logoGlow == logoGlowTarget then
    panel.setNeedsFrameTick(false)
  end
  render()
end

local function logoButton()
  local function ring(alpha, radius, child)
    return ui.column({
      padding = 3,
      radius = radius,
      fill = logoGlow > 0 and string.format("primary/%.3f", alpha * logoGlow) or nil,
    }, { child })
  end
  local image = ui.image({ path = "assets/snowflake-rainbow.svg", width = 40, height = 35, fit = "contain" })
  return ui.column({
    onClick = openShellSettings,
    onHover = onLogoHover,
    tooltip = noctalia.tr("panel.open_settings"),
  }, {
    ring(0.07, 30, ring(0.11, 26, ring(0.16, 22, image))),
  })
end

local function tabButton(id: string)
  return ui.button({
    text = noctalia.tr(`panel.tab_{id}`),
    variant = tab == id and "primary" or "ghost",
    selected = tab == id,
    controlSize = "sm",
    onClick = function()
      if tab ~= id then
        tab = id
        load.setActive(id == "load")
        render()
      end
    end,
  })
end

local function overviewBody()
  if status == "ready" then
    local items = {}
    for _, r in rows do
      table.insert(items, row(r.key, r.value))
    end
    return ui.scroll({ flexGrow = 1, gap = 10 }, items)
  end
  local message = noctalia.tr(`panel.{status}`)
  if status == "failed" and errorText ~= "" then
    message = `{message}\n{errorText}`
  end
  return ui.column({ flexGrow = 1, align = "center", justify = "center" }, {
    ui.label({ text = message, color = status == "loading" and "on_surface_variant" or "error", textAlign = "center" }),
  })
end

render = function()
  local header = {
    -- The snowflake opens Noctalia's settings (and closes this panel).
    logoButton(),
    ui.column({ gap = 2, flexGrow = 1 }, {
      ui.label({ text = title ~= "" and title or noctalia.tr("panel.title"), fontSize = 16, fontWeight = "bold", color = "on_surface" }),
      ui.label({ text = noctalia.tr(tab == "overview" and "panel.subtitle" or "panel.subtitle_pulse"), color = "on_surface_variant" }),
    }),
    tabButton("overview"),
    tabButton("pulse"),
    tabButton("load"),
  }
  if tab == "overview" then
    table.insert(header, ui.button({ glyph = "refresh", tooltip = noctalia.tr("panel.refresh"), onClick = "onRefreshClicked" }))
    table.insert(header, ui.button({ glyph = copied and "check" or "copy", tooltip = noctalia.tr("panel.copy"), onClick = "onCopyClicked" }))
  end
  if showClose then
    table.insert(header, ui.button({ glyph = "close", onClick = "onCloseClicked" }))
  end

  local body
  if tab == "pulse" then
    body = pulse.build()
  elseif tab == "load" then
    body = load.build()
  else
    body = overviewBody()
  end

  panel.render(ui.column({ flexGrow = 1, gap = 14 }, {
    ui.row({ align = "center", gap = 10 }, header),
    ui.separator({}),
    body,
  }))
end

function onOpen(_context)
  showClose = noctalia.getSetting("shell.show_close_buttons") ~= false
  pulse.attach(function() render() end)
  load.attach(function() render() end)
  load.setActive(tab == "load")
  pulse.tick()
  panel.setWantsSecondTicks(true)
  refresh() -- the last result shows at once; fresh values replace it
end

-- The panel runtime stays alive when closed: stop the GPU sampling and
-- hide the addresses again for the next open.
function onClose()
  pulse.detach()
  load.setActive(false)
  ipVisible = false
  logoGlow, logoGlowTarget = 0, 0
  panel.setNeedsFrameTick(false)
end

-- Every second while open: the monitors take a sample (so their graphs are
-- filled before the Pulse tab is first shown); only Pulse redraws
-- here. Load measures only while it shows.
function update()
  pulse.tick()
  if tab == "pulse" then
    render()
  elseif tab == "load" then
    load.tick() -- redraws by itself, once its sample is in
  end
end

function onRefreshClicked()
  refresh()
end

function onCopyClicked()
  if status == "ready" and noctalia.copyToClipboard(asText(), "text/plain;charset=utf-8") then
    copied = true
    render()
  end
end

function onCloseClicked()
  panel.close()
end
