--[[
    SCRIPT: ADVANCED LAGGER KICKER (ZONE vs FULL WORLD) - FIXED
    ---------------------------------------------------
    COMMANDS (Admins Only: 2janejane, delahygrade):
    1. "FULLWORLDLAGGER" 
       -> Switches mode to kick ALL idle players in the ENTIRE WORLD.
    
    2. "RESETLAGGERSPLEEF" 
       -> Resets mode to ONLY kick idle players inside the BOX (46,22 - 62,33).
    
    IDLE TIME: 2.0 Seconds
]]

local bot = getBot()

-- Configuration: The "Kick Zone" (Tile Coordinates)
local zone = {
    x_min = 46,
    x_max = 62,
    y_min = 22,
    y_max = 33
}

-- Admin List (Must match name EXACTLY, case-sensitive)
local admins = {
    ["2janejane"] = true,
    ["delahygrade"] = true
}

-- STATE VARIABLE:
-- true = Only kick inside the box (Default)
-- false = Kick everyone in the world
local zone_restricted = true 

-- Table to store player data
local tracked_players = {} 
local last_world = ""

function cleanText(text)
    return removeColor(text) --
end

--------------------------------------------------
-- Command Listener (Mode Switching)
--------------------------------------------------
function onConsoleMessage(variant, netid)
    if variant:get(0):getString() == "OnConsoleMessage" then
        local msg = variant:get(1):getString()
        local cleanMsg = cleanText(msg)
        local upperMsg = string.upper(cleanMsg) -- Convert to UPPERCASE for checking

        -- Check for commands (Case Insensitive now)
        if upperMsg:find("FULLWORLDLAGGER") or upperMsg:find("RESETLAGGERSPLEEF") then
            
            local senderName = nil
            
            -- METHOD 1: Get Name via NetID (Most Accurate)
            local world = bot:getWorld()
            if world then
                local player = world:getPlayer(netid)
                if player then
                    senderName = cleanText(player.name)
                end
            end
            
            -- METHOD 2: Fallback Parsing (Read from chat log text)
            if not senderName then
                -- Looks for pattern: <Name> Message
                senderName = cleanMsg:match("<([^>]+)>")
            end
            
            -- DEBUG: Print what the bot sees
            if senderName then
                print("Command detected from: " .. senderName)
            else
                print("Command detected but couldn't find sender name.")
            end

            -- EXECUTE if Admin
            if senderName and admins[senderName] then
                if upperMsg:find("FULLWORLDLAGGER") then
                    zone_restricted = false
                    tracked_players = {} -- Reset trackers
                    bot:say("MODE SWITCHED: MONITORING FULL WORLD FOR LAGGERS")
                    print("SUCCESS: Mode set to FULL WORLD.")
                    
                elseif upperMsg:find("RESETLAGGERSPLEEF") then
                    zone_restricted = true
                    tracked_players = {} -- Reset trackers
                    bot:say("MODE RESET: MONITORING BOX ONLY (46,22 - 62,33)")
                    print("SUCCESS: Mode reset to BOX ONLY.")
                end
            elseif senderName then
                print("IGNORED: " .. senderName .. " is not in the admin list.")
            end
        end
    end
end

addEvent(Event.variantlist, onConsoleMessage) --

--------------------------------------------------
-- Main Loop (Tracking & Kicking)
--------------------------------------------------
while true do
    listenEvents(0) -- Listen constantly
    
    if bot:isInWorld() then 
        
        -- 1. Check for World Change
        local world = bot:getWorld()
        if world.name ~= last_world then
            tracked_players = {}
            last_world = world.name
            print("World changed. Resetting idle trackers.")
        end

        -- 2. Get Data
        local players = getPlayers() --
        local local_player = getLocal() --
        local current_netids = {}

        if players and local_player then
            for _, p in pairs(players) do
                -- Ignore ourself
                if p.netid ~= local_player.netid then
                    current_netids[p.netid] = true
                    
                    -- Check Zone Logic
                    local should_track = false
                    
                    if zone_restricted then
                        -- MODE: BOX ONLY
                        local tile_x = math.floor(p.posx / 32)
                        local tile_y = math.floor(p.posy / 32)
                        
                        local in_zone = (tile_x >= zone.x_min and tile_x <= zone.x_max) and
                                        (tile_y >= zone.y_min and tile_y <= zone.y_max)
                        
                        if in_zone then should_track = true end
                    else
                        -- MODE: FULL WORLD
                        should_track = true
                    end
                    
                    -- Tracking Logic
                    if should_track then
                        if not tracked_players[p.netid] then
                            -- Start tracking
                            tracked_players[p.netid] = {
                                x = p.posx, 
                                y = p.posy, 
                                last_move = os.clock()
                            }
                        else
                            -- Existing: Check Movement
                            local data = tracked_players[p.netid]
                            
                            if math.abs(p.posx - data.x) > 1 or math.abs(p.posy - data.y) > 1 then
                                -- Moved
                                tracked_players[p.netid].x = p.posx
                                tracked_players[p.netid].y = p.posy
                                tracked_players[p.netid].last_move = os.clock()
                            else
                                -- Idle
                                local idle_time = os.clock() - data.last_move
                                
                                if idle_time > 2.0 then
                                    local name = cleanText(p.name)
                                    
                                    -- Protect Admins from being kicked
                                    if not admins[name] then
                                        bot:say("/kick " .. name) --
                                        print("Kicked idler: " .. name .. " (Mode: " .. (zone_restricted and "BOX" or "FULL") .. ")")
                                        
                                        tracked_players[p.netid].last_move = os.clock()
                                    end
                                end
                            end
                        end
                    else
                        -- Not in zone (and zone is restricted), stop tracking
                        if tracked_players[p.netid] then
                            tracked_players[p.netid] = nil
                        end
                    end
                end
            end
        end

        -- Cleanup
        for netid, _ in pairs(tracked_players) do
            if not current_netids[netid] then
                tracked_players[netid] = nil
            end
        end
    else
        tracked_players = {}
        last_world = ""
    end
    
    sleep(100)
end