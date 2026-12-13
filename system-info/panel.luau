--!nonstrict
-- System Info panel: runs fastfetch without its logo and lays each module out
-- as a label / value row. fastfetch reads the user's own config, so the rows
-- are whatever modules (and labels) that config lists, in its order.
--
-- `fastfetch --pipe --logo none` prints, per line:
--   user@host            the title module
--   ---------            the separator module
--   Key: Value           every other module
-- plus blank or colour-only lines (break, colors), which are skipped.

local rows = {} -- { { key = string, value = string } }
local title = ""
local status = "loading" -- "loading" | "ready" | "missing" | "failed"
local errorText = ""
local copied = false
local running = false
local showClose = true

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
    table.insert(lines, `{row.key}: {row.value}`)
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

local function row(key: string, value: string)
  return ui.row({ gap = 16, align = "start" }, {
    ui.label({ text = key, width = 170, color = "primary", fontWeight = "medium", maxLines = 1 }),
    ui.label({ text = value, flexGrow = 1, color = "on_surface", maxLines = 4 }),
  })
end

render = function()
  local header = {
    ui.image({ path = "assets/snowflake-rainbow.svg", width = 40, height = 35, fit = "contain" }),
    ui.column({ gap = 2, flexGrow = 1 }, {
      ui.label({ text = title ~= "" and title or noctalia.tr("panel.title"), fontSize = 16, fontWeight = "bold", color = "on_surface" }),
      ui.label({ text = noctalia.tr("panel.subtitle"), color = "on_surface_variant" }),
    }),
    ui.button({ glyph = "refresh", tooltip = noctalia.tr("panel.refresh"), onClick = "onRefreshClicked" }),
    ui.button({ glyph = copied and "check" or "copy", tooltip = noctalia.tr("panel.copy"), onClick = "onCopyClicked" }),
  }
  if showClose then
    table.insert(header, ui.button({ glyph = "close", onClick = "onCloseClicked" }))
  end

  local body
  if status == "ready" then
    local items = {}
    for _, r in rows do
      table.insert(items, row(r.key, r.value))
    end
    body = ui.scroll({ flexGrow = 1, gap = 10 }, items)
  else
    local message = noctalia.tr(`panel.{status}`)
    if status == "failed" and errorText ~= "" then
      message = `{message}\n{errorText}`
    end
    body = ui.column({ flexGrow = 1, align = "center", justify = "center" }, {
      ui.label({ text = message, color = status == "loading" and "on_surface_variant" or "error", textAlign = "center" }),
    })
  end

  panel.render(ui.column({ flexGrow = 1, gap = 14 }, {
    ui.row({ align = "center", gap = 10 }, header),
    ui.separator({}),
    body,
  }))
end

function onOpen(_context)
  showClose = noctalia.getSetting("shell.show_close_buttons") ~= false
  refresh() -- the last result shows at once; fresh values replace it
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
