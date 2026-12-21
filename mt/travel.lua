-- Two new characters in isolated QA profiles. Exercise the engine's group
-- ChangeLevel path, not map exits, travel fees or a terminal save/load.
local route = {"l01_escape", "l02_garbage", "l01_escape"}
local stops = {"gar_smart_terrain_6_3", "esc_smart_terrain_2_12"}
local READY, ACK = "s3_travel_ready", "s3_travel_ack"

-- Each level creates a new Lua VM. Like upstream peer_transition_latch,
-- read the process log, never a save key that could survive another launch.
local function previous(t)
    flush()
    t.wait(1)
    local path = getFS():update_path("$logs$", "xray_" .. (os.getenv("USERNAME") or user_name()) .. ".log")
    local file = io.open(path, "r")
    if not file then t.fail("cannot read QA log") end
    local stage, cash, bread = 1
    for line in file:lines() do
        local n, m, b = line:match("%[xrr_test%]%[%w+%] S3_TRAVEL depart=(%d+) money=(%d+) bread=(%d+)")
        if n then
            if tonumber(n) ~= stage then file:close() t.fail("unexpected departure sequence") end
            stage, cash, bread = stage + 1, tonumber(m), tonumber(b)
        end
    end
    file:close()
    return stage, cash, bread
end

local function loaves()
    local n = 0
    db.actor:iterate_inventory(function(_, item)
        if item:section() == "bread" then n = n + 1 end
    end, db.actor)
    return n
end

local function verify(t, host)
    local stage, cash, bread = previous(t)
    local here = level.name()
    if here ~= route[stage] then t.fail("stage "..stage.." on "..tostring(here)) end
    t.wait(3)
    if not db.actor:alive() then t.fail("dead actor on "..here) end
    if stage == 1 then
        cash, bread = db.actor:money() + (host and 137 or 263), loaves() + 1
        t.main(function()
            db.actor:give_money(host and 137 or 263)
            alife_create_item("bread", db.actor)
        end)
        t.wait_until(function() return loaves() == bread end, 15, "extra bread in inventory")
    end
    t.wait(1)
    local actual, count = db.actor:money(), loaves()
    t.log(string.format("stage=%d level=%s money=%d/%d bread=%d/%d",stage,here,actual,cash,count,bread))
    -- In standalone tests failures are VM-local. Never change level on failure.
    if actual ~= cash or count ~= bread then t.fail("progress mismatch on "..here) end
    t.check(true, "live on "..here.." with expected money and bread")
    if stage < #route then
        t.log(string.format("S3_TRAVEL depart=%d money=%d bread=%d",stage,cash,bread))
        flush()
    end
    return stage
end

local function host(t)
    local players = XrrPlayers()
    local stage = verify(t, true)
    local nick, avatar
    t.wait_until(function()
        for i = 1, players:GetPeerCount() do
            if not players:IsPeerHostAt(i) then
                nick = players:GetPeerNicknameAt(i)
                avatar = level.object_by_id(players:GetPeerLocalIdAt(i))
                if nick ~= "" and avatar and avatar:alive()
                    and t.flat_distance(avatar:position(),db.actor:position()) < 60
                    and players:GetPeerVarOf(nick, READY) == tostring(stage) then return true end
            end
        end
    end, 140, "live guest nearby on "..level.name())
    t.check(true, "guest arrived on "..level.name().." within 60 m")
    players:SetPeerVarOf(nick, ACK, tostring(stage))
    if stage == #route then
        t.log("ROUNDTRIP OK")
        return
    end
    t.wait(3)
    local smart = SIMBOARD.smarts_by_names[stops[stage]]
    local se = smart and alife_object(smart.id)
    if not se then t.fail("no smart terrain "..stops[stage]) end
    t.log("ChangeLevel to "..route[stage+1].." via "..stops[stage])
    ChangeLevel(se.position, se.m_level_vertex_id, se.m_game_vertex_id, vector():set(0,0,0))
    t.wait(120)
    t.fail("level change never started")
end

local function peer(t)
    local players = XrrPlayers()
    local stage = verify(t, false)
    if not XrrIsConnected() then t.fail("guest disconnected") end
    players:SetPeerVar(READY, tostring(stage))
    t.wait_until(function() return players:GetPeerVar(ACK) == tostring(stage) end, 100, "host arrival acknowledgement")
    if stage == #route then
        t.log("ROUNDTRIP OK")
        t.wait(2)
        return
    end
    t.wait(120)
    t.fail("guest did not travel with host")
end

return {host=host, peer=peer, timeout=360, join_timeout=480, reloads=true}
