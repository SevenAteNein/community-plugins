--!nonstrict
-- The Load tab: a heatmap of what the processor and the graphics cards are
-- doing. One tile per CPU thread, grouped by core; per GPU one tile for each
-- engine (graphics, compute, copy, video) and one small square per compute
-- unit. Pointing at a tile lists what loads it, and by how much.
--
-- scripts/load.sh takes the samples, one after another while the tab shows.

local M = {}

local INTERVAL_S = 0.8
local CPU_COLUMNS = 4
local UNIT_COLUMNS = 32
local MAX_ROWS = 14

-- The engine names of the kernel's DRM usage stats, for several drivers.
local ENGINES = {
  { id = "gfx", names = { "gfx", "render" } },
  { id = "compute", names = { "compute" } },
  { id = "copy", names = { "dma", "copy" } },
  { id = "video", names = { "dec", "enc", "enc_1", "jpeg", "video", "video-enhance", "vcn" } },
}

local rerender = function() end
local active = false
local running = false
local failed = false
local sample = nil
local hovered = nil -- key of the tile under the pointer

local function tr(key, args)
  return noctalia.tr(`load.{key}`, args)
end

-- Colours: from the theme's quiet surface through its primary to its error
-- colour, mixed here, so the scale follows the palette.
local function rgb(role, fallback)
  local hex = noctalia.getColor(role) or fallback
  return {
    tonumber(string.sub(hex, 2, 3), 16) or 0,
    tonumber(string.sub(hex, 4, 5), 16) or 0,
    tonumber(string.sub(hex, 6, 7), 16) or 0,
  }
end

local function mix(a, b, t)
  return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

local function toHex(c)
  return string.format("#%02x%02x%02x", math.floor(c[1] + 0.5), math.floor(c[2] + 0.5), math.floor(c[3] + 0.5))
end

local function luminance(c)
  return 0.299 * c[1] + 0.587 * c[2] + 0.114 * c[3]
end

local scale -- refreshed at every build

local function heat(percent)
  local t = math.clamp((percent or 0) / 100, 0, 1)
  if t < 0.6 then
    return mix(scale.cold, scale.warm, t / 0.6)
  end
  return mix(scale.warm, scale.hot, (t - 0.6) / 0.4)
end

-- Black or white, whichever reads better on the tile.
local function inkOn(c)
  return luminance(c) > 140 and "#000000" or "#ffffff"
end

-- NixOS runs programs through wrappers, and the kernel cuts names at 15
-- characters: ".zen-beta-wrapp" is zen-beta.
local function cleanName(name)
  local inner = string.match(name or "", "^%.(.+)$")
  if inner == nil then
    return name ~= "" and name or "?"
  end
  for length = 8, 1, -1 do
    local tail = string.sub("-wrapped", 1, length)
    if #inner > length and string.sub(inner, -length) == tail then
      return string.sub(inner, 1, -length - 1)
    end
  end
  return inner
end

local function engineOf(name)
  for _, engine in ENGINES do
    if table.find(engine.names, name) then
      return engine.id
    end
  end
  return nil
end

-- Adds `percent` to the process' entry in `list`, making one if need be.
local function addTo(list, pid, name, detail, percent)
  for _, entry in list do
    if entry.pid == pid then
      entry.percent += percent
      if percent > entry.top then
        entry.top, entry.detail = percent, detail
      end
      return
    end
  end
  table.insert(list, { pid = pid, name = name, detail = detail, percent = percent, top = percent })
end

local function byLoad(a, b)
  if a.percent ~= b.percent then
    return a.percent > b.percent
  end
  return a.pid < b.pid
end

local function parse(out)
  local result = { cores = {}, threads = {}, gpus = {} }
  local coreByKey, gpuById = {}, {}
  local function gpu(id)
    if gpuById[id] == nil then
      gpuById[id] = { id = id, vram = 0, busy = nil, engines = {}, units = 0, holders = {} }
      table.insert(result.gpus, gpuById[id])
    end
    return gpuById[id]
  end

  for _, line in string.split(out, "\n") do
    local f = string.split(line, "\t")
    local kind = f[1]
    if kind == "T" then
      local key = `{f[3]}/{f[4]}`
      if coreByKey[key] == nil then
        coreByKey[key] = { package = tonumber(f[3]) or 0, id = tonumber(f[4]) or 0, threads = {} }
        table.insert(result.cores, coreByKey[key])
      end
      local thread = { cpu = f[2], percent = 0, processes = {} }
      result.threads[f[2]] = thread
      table.insert(coreByKey[key].threads, thread)
    elseif kind == "C" and result.threads[f[2]] then
      result.threads[f[2]].percent = tonumber(f[3]) or 0
    elseif kind == "P" and result.threads[f[2]] then
      local process, task = cleanName(f[5]), cleanName(f[6])
      addTo(result.threads[f[2]].processes, f[4], process, task ~= process and task or nil, tonumber(f[3]) or 0)
    elseif kind == "G" then
      local g = gpu(f[2])
      g.vram, g.busy = tonumber(f[3]) or 0, tonumber(f[4])
    elseif kind == "E" then
      local id = engineOf(f[3])
      if id then
        local engines = gpu(f[2]).engines
        engines[id] = engines[id] or { percent = 0, processes = {} }
        local percent = tonumber(f[4]) or 0
        engines[id].percent += percent
        addTo(engines[id].processes, f[5], cleanName(f[6]), nil, percent)
      end
    elseif kind == "K" then
      gpu(f[2]).units = tonumber(f[3]) or 0
    elseif kind == "O" then
      local held = tonumber(f[3]) or 0
      if held > 0 then
        table.insert(gpu(f[2]).holders, { pid = f[4], name = cleanName(f[5]), units = held })
      end
    end
  end

  table.sort(result.cores, function(a, b)
    if a.package ~= b.package then
      return a.package < b.package
    end
    return a.id < b.id
  end)
  for _, thread in pairs(result.threads) do
    table.sort(thread.processes, byLoad)
  end
  -- The card with the most memory of its own first.
  table.sort(result.gpus, function(a, b)
    if a.vram ~= b.vram then
      return a.vram > b.vram
    end
    return a.id < b.id
  end)
  for _, g in result.gpus do
    for _, engine in pairs(g.engines) do
      table.sort(engine.processes, byLoad)
    end
    table.sort(g.holders, function(a, b)
      return a.units > b.units
    end)
  end
  return result
end

local function measure()
  if not active or running then
    return
  end
  local dir = noctalia.pluginDir()
  if dir == nil then
    return
  end
  running = true
  local quoted = "'" .. string.gsub(dir, "'", "'\\''") .. "'"
  noctalia.runAsync(`sh {quoted}/scripts/load.sh {INTERVAL_S}`, function(result)
    running = false
    if not active then
      return
    end
    if result.exitCode == 0 and not result.timedOut then
      sample, failed = parse(result.stdout), false
    else
      failed = true
    end
    rerender()
  end, 10000)
end

function M.attach(fn)
  rerender = fn
end

-- Called with true while the tab is on screen: only then does it measure.
function M.setActive(on)
  active = on
  if on then
    measure()
  else
    hovered = nil
  end
end

function M.tick()
  measure()
end

local function hoverHandler(key)
  return function(state)
    if state == "true" then
      hovered = key
    elseif hovered == key then
      hovered = nil
    else
      return
    end
    rerender()
  end
end

local function percentText(p)
  return p > 0 and p < 1 and "<1%" or string.format("%d%%", math.floor(p + 0.5))
end

local function tile(key, title, percent, height)
  local colour = heat(percent)
  local ink = inkOn(colour)
  return ui.column({
    key = key,
    flexGrow = 1,
    height = height,
    fill = toHex(colour),
    radius = 8,
    border = hovered == key and "on_surface" or "outline_variant/0.3",
    borderWidth = hovered == key and 2 or 1,
    align = "center",
    justify = "center",
    onHover = hoverHandler(key),
  }, {
    ui.label({ text = title, fontSize = 10, color = ink, maxLines = 1 }),
    ui.label({ text = percentText(percent), fontSize = 14, fontWeight = "bold", color = ink, maxLines = 1 }),
  })
end

local function heading(text, value)
  return ui.row({ justify = "space_between", align = "center" }, {
    ui.label({ text = text, fontSize = 15, fontWeight = "bold", maxLines = 1 }),
    ui.label({ text = value, fontSize = 13, fontWeight = "bold", color = "primary" }),
  })
end

local function cpuSection()
  local rows, current = {}, nil
  local total, count = 0, 0
  for i, core in sample.cores do
    if (i - 1) % CPU_COLUMNS == 0 then
      current = {}
      table.insert(rows, current)
    end
    local tiles = {}
    for _, thread in core.threads do
      total += thread.percent
      count += 1
      table.insert(tiles, tile(`cpu:{thread.cpu}`, #core.threads > 1 and tr("thread", { n = thread.cpu }) or tr("core", { n = i - 1 }), thread.percent, 58))
    end
    local content = ui.row({ gap = 4, align = "stretch" }, tiles)
    if #core.threads > 1 then
      content = ui.column({ gap = 3 }, {
        ui.label({ text = tr("core", { n = i - 1 }), fontSize = 10, color = "on_surface_variant" }),
        content,
      })
    end
    table.insert(current, ui.column({ key = `core:{i}`, flexGrow = 1, align = "stretch" }, { content }))
  end
  local children = { heading(tr("cpu"), percentText(count > 0 and total / count or 0)) }
  for i, cells in rows do
    -- Empty cells keep a short last row on the grid.
    while #rows > 1 and #cells < CPU_COLUMNS do
      table.insert(cells, ui.spacer({ flexGrow = 1 }))
    end
    table.insert(children, ui.row({ key = `cpu-row:{i}`, gap = 8, align = "stretch" }, cells))
  end
  return ui.column({ key = "cpu", gap = 8 }, children)
end

local function gpuName(index)
  if #sample.gpus == 1 then
    return noctalia.tr("pulse.gpu")
  end
  if #sample.gpus == 2 then
    return noctalia.tr(index == 1 and "pulse.gpu_discrete" or "pulse.gpu_integrated")
  end
  return `GPU {index}`
end

local function gpuSection(index, g)
  local tiles, busiest = {}, 0
  for _, engine in ENGINES do
    local load = g.engines[engine.id]
    local percent = load and math.min(load.percent, 100) or 0
    busiest = math.max(busiest, percent)
    table.insert(tiles, tile(`gpu:{index}:{engine.id}`, tr(`engine_{engine.id}`), percent, 50))
  end
  local children = {
    heading(gpuName(index), percentText(g.busy or busiest)),
    ui.row({ gap = 8, align = "stretch" }, tiles),
  }
  if g.units > 0 then
    -- The driver counts the units in use without naming them, so the first
    -- squares stand for that many, not for particular ones.
    local key = `gpu:{index}:units`
    local held = 0
    for _, holder in g.holders do
      held += holder.units
    end
    held = math.min(held, g.units)
    local lit, dark = toHex(heat(100 * held / g.units)), toHex(scale.cold)
    local rows, cells = {}, nil
    for unit = 1, g.units do
      if (unit - 1) % UNIT_COLUMNS == 0 then
        cells = {}
        table.insert(rows, ui.row({ gap = 3 }, cells))
      end
      table.insert(cells, ui.box({ width = 14, height = 14, radius = 3, fill = unit <= held and lit or dark }))
    end
    table.insert(children, ui.column({
      key = key,
      gap = 3,
      padding = 5,
      radius = 8,
      border = hovered == key and "on_surface" or "outline_variant/0.3",
      borderWidth = hovered == key and 2 or 1,
      onHover = hoverHandler(key),
    }, {
      ui.label({ text = tr("units", { used = held, total = g.units }), fontSize = 10, color = "on_surface_variant" }),
      ui.column({ gap = 3 }, rows),
    }))
  end
  return ui.column({ key = `gpu:{g.id}`, gap = 8 }, children)
end

local function legend()
  local steps = {}
  for p = 0, 100, 10 do
    table.insert(steps, ui.box({ width = 16, height = 10, fill = toHex(heat(p)) }))
  end
  return ui.row({ gap = 8, align = "center" }, {
    ui.label({ text = "0%", fontSize = 10, color = "on_surface_variant" }),
    ui.row({ gap = 0 }, steps),
    ui.label({ text = "100%", fontSize = 10, color = "on_surface_variant" }),
  })
end

-- What the list on the right shows: the tile under the pointer, else the
-- busiest processes of the whole processor.
local function details()
  local cpu = hovered and string.match(hovered, "^cpu:(.+)$")
  if cpu and sample.threads[cpu] then
    local thread = sample.threads[cpu]
    local rest = thread.percent
    for _, p in thread.processes do
      rest -= p.percent
    end
    return tr("on_thread", { n = cpu }), percentText(thread.percent), thread.processes, rest >= 3 and rest or nil, tr("hint_cpu")
  end
  local index, part = string.match(hovered or "", "^gpu:(%d+):(.+)$")
  local g = index and sample.gpus[tonumber(index)]
  if g and part == "units" then
    local list, held = {}, 0
    for _, holder in g.holders do
      held += holder.units
      table.insert(list, { pid = holder.pid, name = holder.name, percent = 100 * holder.units / g.units, value = tr("unit_count", { n = holder.units }) })
    end
    return tr("compute_units"), `{math.min(held, g.units)}/{g.units}`, list, nil, tr("hint_units")
  elseif g then
    local load = g.engines[part]
    return `{gpuName(tonumber(index))}: {tr(`engine_{part}`)}`, percentText(load and load.percent or 0), load and load.processes or {}, nil, tr("hint_gpu")
  end

  local all, total, count = {}, 0, 0
  for _, thread in pairs(sample.threads) do
    total += thread.percent
    count += 1
    for _, p in thread.processes do
      addTo(all, p.pid, p.name, nil, p.percent)
    end
  end
  for _, p in all do
    p.percent /= math.max(count, 1)
  end
  table.sort(all, byLoad)
  return tr("busiest"), percentText(count > 0 and total / count or 0), all, nil, tr("hint_point")
end

local function detailPanel()
  local title, value, list, rest, hint = details()
  local rows = {}
  for i, p in list do
    if i > MAX_ROWS then
      table.insert(rows, ui.label({ text = tr("more", { n = #list - MAX_ROWS }), fontSize = 11, color = "on_surface_variant" }))
      break
    end
    local names = {
      ui.label({ text = p.name, fontSize = 12, fontWeight = "medium", maxLines = 1, maxWidth = 170 }),
    }
    if p.detail then
      table.insert(names, ui.label({ text = p.detail, fontSize = 10, color = "on_surface_variant", maxLines = 1, maxWidth = 170 }))
    end
    table.insert(rows, ui.column({ key = `p:{p.pid}`, gap = 3 }, {
      ui.row({ gap = 8, align = "center" }, {
        ui.column({ flexGrow = 1, gap = 0 }, names),
        ui.label({ text = p.value or percentText(p.percent), fontSize = 12, fontWeight = "bold" }),
      }),
      ui.progress({ progress = math.clamp(p.percent / 100, 0, 1), height = 4, radius = 2, fill = toHex(heat(p.percent)), track = "outline_variant/0.3" }),
    }))
  end
  if rest then
    table.insert(rows, ui.row({ gap = 8, justify = "space_between" }, {
      ui.label({ text = tr("unassigned"), fontSize = 11, color = "on_surface_variant", maxLines = 2, maxWidth = 170 }),
      ui.label({ text = percentText(rest), fontSize = 11, color = "on_surface_variant" }),
    }))
  end
  if #rows == 0 then
    table.insert(rows, ui.label({ text = tr("idle"), fontSize = 12, color = "on_surface_variant" }))
  end
  return ui.column({ width = 250, gap = 10, padding = 12, radius = 10, fill = "surface_container/0.4", border = "outline_variant/0.2", borderWidth = 1 }, {
    ui.row({ justify = "space_between", align = "center", gap = 8 }, {
      ui.label({ text = title, fontSize = 13, fontWeight = "bold", maxLines = 2, maxWidth = 170 }),
      ui.label({ text = value, fontSize = 13, fontWeight = "bold", color = "primary" }),
    }),
    ui.column({ gap = 8, flexGrow = 1 }, rows),
    ui.label({ text = hint, fontSize = 10, color = "on_surface_variant", maxLines = 6, maxWidth = 226 }),
  })
end

function M.build()
  if sample == nil then
    return ui.column({ flexGrow = 1, align = "center", justify = "center" }, {
      ui.label({ text = tr(failed and "failed" or "measuring"), color = failed and "error" or "on_surface_variant" }),
    })
  end
  scale = {
    cold = rgb("surface_container", "#303030"),
    warm = rgb("primary", "#d0a060"),
    hot = rgb("error", "#e05050"),
  }
  local sections = { cpuSection() }
  for index, g in sample.gpus do
    table.insert(sections, gpuSection(index, g))
  end
  table.insert(sections, legend())
  return ui.row({ flexGrow = 1, gap = 14, align = "stretch" }, {
    ui.scroll({ flexGrow = 1, gap = 18 }, sections),
    detailPanel(),
  })
end

return M
