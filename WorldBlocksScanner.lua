--[[===========================================================================
  WORLD SCANNER - dump every tile in the world to text    Lucifer Lua (v2.86)

  Run it once in the world you want copied.  It writes two files:

    <WORLD>_totals.txt   NAME|AMOUNT|ITEM_ID|as_fg|as_bg     <- the shopping list
    <WORLD>_blocks.txt   x|y|fg|bg|flags                     <- the blueprint

  The blueprint is everything a rebuild script needs: it carries the world
  name, its size, and one line per non-empty tile.  Empty tiles are left out
  on purpose, so a rebuilder can treat "missing" as "nothing there".

  ITEM NAMES: the v2.86 API I have does not document any id -> name call.
  The script probes for one at runtime and uses it if your build has it;
  otherwise names come out as ITEM_1234.  Names are cosmetic - the ids and
  the coordinates are what a rebuild needs, and those are always correct.
=============================================================================]]

----------------------------------------------------------------------------
-- CONTROLS
----------------------------------------------------------------------------

local SAVE_DIR        = "C:\\Users\\thepo\\Downloads\\Lucifer v2.89"
local TOTALS_SUFFIX   = "_totals.txt"
local BLOCKS_SUFFIX   = "_blocks.txt"

local SKIP_EMPTY      = true    -- leave fg=0 bg=0 tiles out of the blueprint
local RECORD_FLAGS    = true    -- 5th column: tile flags (64 = dragon gate open)
local RECORD_DROPS    = true    -- also list loose items lying on the ground

local ROWS_PER_YIELD  = 4       -- breathe every N rows so the client keeps up
local YIELD_MS        = 60      -- how long to breathe for
local LINES_PER_FLUSH = 400     -- append to disk in chunks of this many lines
local PROGRESS_EVERY  = 10      -- log progress every N percent

----------------------------------------------------------------------------
-- SETUP
----------------------------------------------------------------------------

local bot = getBot()
local function log(t) print("[scan] " .. t) end
local function stamp()
  if os and os.date then return os.date("%Y-%m-%d %H:%M:%S") end
  return "?"
end

if bot == nil then log("no bot") return end
if not bot:isInWorld() then log("not in a world - join one first") return end

local world = bot:getWorld()
if world == nil then log("could not read the world") return end

local world_name = tostring(world.name or "UNKNOWN")
local width      = tonumber(world.x) or 0
local height     = tonumber(world.y) or 0

if width <= 0 or height <= 0 then
  log("the world reports a size of " .. tostring(world.x) .. " x " .. tostring(world.y))
  log("cannot scan without dimensions - stopping")
  return
end

-- A filename-safe version of the world name.
local safe_name = world_name:gsub("[^%w_%-]", "_")
local function joinPath(suffix) return SAVE_DIR .. "\\" .. safe_name .. suffix end

local totals_path = joinPath(TOTALS_SUFFIX)
local blocks_path = joinPath(BLOCKS_SUFFIX)

----------------------------------------------------------------------------
-- ITEM NAMES  (best effort - see the note at the top)
----------------------------------------------------------------------------

-- Try every id->name call a Lucifer build might expose.  The first one that
-- returns a non-empty string for a known item (6 = Dirt) wins.
local nameOf
local function pickNameSource()
  local candidates = {
    { "getItemName(id)", function(id)
        if getItemName then return getItemName(id) end end },
    { "getItemInfo(id).name", function(id)
        if getItemInfo then local i = getItemInfo(id); return i and i.name end end },
    { "ItemInfo(id).name", function(id)
        if ItemInfo then local i = ItemInfo(id); return i and i.name end end },
    { "world:getItemName(id)", function(id)
        if world.getItemName then return world:getItemName(id) end end },
    { "bot:getItemName(id)", function(id)
        if bot.getItemName then return bot:getItemName(id) end end },
  }
  for _, c in ipairs(candidates) do
    local ok, value = pcall(c[2], 6)          -- 6 = Dirt, present in every build
    if ok and type(value) == "string" and value ~= "" then
      log("item names via " .. c[1])
      return c[2]
    end
  end
  log("no id->name call in this build - names will be ITEM_<id>")
  return nil
end

local name_source = pickNameSource()
local name_cache  = {}

nameOf = function(id)
  if id == 0 then return "Blank" end
  local cached = name_cache[id]
  if cached ~= nil then return cached end
  local result = "ITEM_" .. id
  if name_source ~= nil then
    local ok, value = pcall(name_source, id)
    if ok and type(value) == "string" and value ~= "" then
      result = (value:gsub("[|\r\n]", " "))   -- keep the pipe delimiter safe
    end
  end
  name_cache[id] = result
  return result
end

----------------------------------------------------------------------------
-- FILE WRITING
----------------------------------------------------------------------------

-- write() first so the file is replaced, then append() in chunks.  If the
-- folder path is rejected, fall back to a bare filename next to the bot.
local function openFile(path, header, fallback)
  local ok = write(path, header)
  if ok == false then
    log("could not write " .. path .. " - falling back to " .. fallback)
    ok = write(fallback, header)
    if ok == false then return nil end
    return fallback
  end
  return path
end

local function flush(path, buffer)
  if #buffer == 0 then return end
  append(path, table.concat(buffer, "\n") .. "\n")
  for i = #buffer, 1, -1 do buffer[i] = nil end
end

----------------------------------------------------------------------------
-- THE SCAN
----------------------------------------------------------------------------

local header = table.concat({
  "# Growtopia world dump written by world_scanner.lua",
  "# world|" .. world_name .. "|" .. width .. "|" .. height,
  "# saved|" .. stamp(),
  "# columns: x|y|fg|bg" .. (RECORD_FLAGS and "|flags" or ""),
  "# x and y are tile coordinates, 0,0 is the top left, y grows downward",
  "# tiles not listed are empty (fg 0, bg 0)",
}, "\n") .. "\n"

local blocks_file = openFile(blocks_path, header, safe_name .. BLOCKS_SUFFIX)
if blocks_file == nil then log("SAVE FAILED - cannot write the blueprint") return end

log(string.format("scanning %s  %dx%d  (%d tiles)", world_name, width, height,
  width * height))
log("writing " .. blocks_file)

local fg_count, bg_count, seen = {}, {}, {}
local buffer      = {}
local written     = 0
local unreadable  = 0
local next_report = PROGRESS_EVERY

for y = 0, height - 1 do
  for x = 0, width - 1 do
    local tile = world:getTile(x, y)
    if tile == nil then
      unreadable = unreadable + 1
    else
      local fg = tonumber(tile.fg) or 0
      local bg = tonumber(tile.bg) or 0

      if fg ~= 0 then
        fg_count[fg] = (fg_count[fg] or 0) + 1
        seen[fg] = true
      end
      if bg ~= 0 then
        bg_count[bg] = (bg_count[bg] or 0) + 1
        seen[bg] = true
      end

      if not (SKIP_EMPTY and fg == 0 and bg == 0) then
        local line = x .. "|" .. y .. "|" .. fg .. "|" .. bg
        if RECORD_FLAGS then line = line .. "|" .. (tonumber(tile.flags) or 0) end
        buffer[#buffer + 1] = line
        written = written + 1
        if #buffer >= LINES_PER_FLUSH then flush(blocks_file, buffer) end
      end
    end
  end

  -- Let the client catch its breath; a tight 6000-tile loop can stall it.
  if (y % ROWS_PER_YIELD) == 0 then sleep(YIELD_MS) end

  local percent = math.floor(((y + 1) / height) * 100)
  if percent >= next_report then
    log(string.format("%d%%  (row %d of %d, %d tiles saved)",
      percent, y + 1, height, written))
    next_report = next_report + PROGRESS_EVERY
  end
end

flush(blocks_file, buffer)

----------------------------------------------------------------------------
-- LOOSE ITEMS ON THE GROUND
----------------------------------------------------------------------------

local drops = 0
if RECORD_DROPS then
  local ok, objects = pcall(function() return world:getObjects() end)
  if ok and type(objects) == "table" then
    local lines = { "# dropped items: drop|x|y|item_id|count" }
    for _, o in ipairs(objects) do
      -- Field names vary between builds, so take whichever is present.
      local id    = tonumber(o.id or o.itemID or o.item or 0) or 0
      local count = tonumber(o.count or o.amount or 1) or 1
      local ox    = o.x or o.posx or o.oldPosX
      local oy    = o.y or o.posy or o.oldPosY
      -- Object positions come back in pixels on most builds; 32 px to a tile.
      if type(ox) == "number" and ox > width  then ox = math.floor(ox / 32) end
      if type(oy) == "number" and oy > height then oy = math.floor(oy / 32) end
      if id ~= 0 then
        lines[#lines + 1] = string.format("drop|%s|%s|%d|%d",
          tostring(ox or "?"), tostring(oy or "?"), id, count)
        drops = drops + 1
      end
    end
    if drops > 0 then
      append(blocks_file, table.concat(lines, "\n") .. "\n")
    end
  else
    log("could not read ground objects - skipping that section")
  end
end

----------------------------------------------------------------------------
-- THE TOTALS FILE
----------------------------------------------------------------------------

local ids = {}
for id in pairs(seen) do ids[#ids + 1] = id end
table.sort(ids, function(a, b)
  local ta = (fg_count[a] or 0) + (bg_count[a] or 0)
  local tb = (fg_count[b] or 0) + (bg_count[b] or 0)
  if ta ~= tb then return ta > tb end      -- most common first
  return a < b
end)

local totals = {
  "# Growtopia item totals written by world_scanner.lua",
  "# world|" .. world_name .. "|" .. width .. "|" .. height,
  "# saved|" .. stamp(),
  "# NAME|AMOUNT|ITEM_ID|as_foreground|as_background",
}
for _, id in ipairs(ids) do
  local fgn, bgn = fg_count[id] or 0, bg_count[id] or 0
  totals[#totals + 1] = string.format("%s|%d|%d|%d|%d",
    nameOf(id), fgn + bgn, id, fgn, bgn)
end

local totals_file = openFile(totals_path, table.concat(totals, "\n") .. "\n",
  safe_name .. TOTALS_SUFFIX)

----------------------------------------------------------------------------
-- DONE
----------------------------------------------------------------------------

log("-------- scan complete --------")
log(string.format("world      : %s  (%d x %d)", world_name, width, height))
log(string.format("tiles saved: %d of %d", written, width * height))
log(string.format("distinct   : %d item ids", #ids))
if drops > 0      then log(string.format("ground     : %d dropped stacks", drops)) end
if unreadable > 0 then log(string.format("unreadable : %d tiles", unreadable)) end
log("blueprint  : " .. blocks_file)
log("totals     : " .. tostring(totals_file))

function on_stop(err)
  if err ~= nil and err ~= "" then print("[scan] error: " .. err) end
end
