-- Fresh QA characters only. A dog wounds the weakened guest. The host uses
-- the native rescue hold. A separate staged damage event tests ZCC death.
local PHASE, STATE = "s3_rescue_phase", "s3_rescue_state"

local function doses()
    local n=0
    db.actor:iterate_inventory(function(_,item)
        local sec=item:section()
        if sec=="medkit" or sec=="medkit_army" or sec=="medkit_scientic" then
            n=n+(IsItem("multiuse",sec) and item:get_remaining_uses() or 1)
        end
    end,db.actor)
    return n
end

-- Use the same HUD pick as pressing F, following upstream rescuer_downed_mid_hold.
local function aim(t,av)
    local away=vector():sub(db.actor:position(),av:position())
    away.y=0
    if away:magnitude()<0.1 then away=vector():set(1,0,0) end
    away:normalize()
    db.actor:set_actor_position(vector():mad(av:position(),away,1.2))
    t.wait(0.7)
    for _,sign in ipairs({{-1,-1},{-1,1},{1,-1},{1,1}}) do
        for _,h in ipairs({0.3,0.15,0.5,0.05,0.7}) do
            local pos=av:position()
            local dir=vector():sub(vector():set(pos.x,pos.y+h,pos.z),device().cam_pos)
            db.actor:set_actor_direction(sign[1]*dir:getH(),sign[2]*dir:getP())
            t.wait(0.4)
            local obj=level.get_target_obj()
            if obj and obj:id()==av:id() and XrrPlayers():RescueKeyDown() then return end
        end
    end
    t.fail("could not target the downed avatar with F")
end

local function host(t)
    local p=XrrPlayers()
    local i,nick,av,dog
    t.wait_until(function()
        for k=1,p:GetPeerCount() do
            if not p:IsPeerHostAt(k) then
                i,nick=k,p:GetPeerNicknameAt(k)
                av=level.object_by_id(p:GetPeerLocalIdAt(k))
                if av and nick~="" then return true end
            end
        end
    end,30,"guest avatar")
    t.defer(function()
        p:RescueKeyUp()
        if dog and alife_object(dog) then xrr_release_entity(dog) end
    end)
    t.check(p:RescueEnabled() and p:RescueNeedsMedkit(),"native rescue with medkit enabled")
    t.clear_hostiles(200)
    t.main(function() alife_create_item("medkit",db.actor) end)
    t.wait_until(function() return db.actor:object("medkit") end,10,"medkit")
    p:SetPeerVarOf(nick,PHASE,"field")
    t.wait_until(function()
        return p:GetPeerVarOf(nick,STATE)=="ready" and t.flat_distance(av:position(),db.actor:position())>90
    end,40,"guest in field")
    local before=doses()
    t.main(function()
        local v=level.vertex_in_direction(av:level_vertex_id(),av:direction(),4)
        dog=alife_create("dog_weak",level.vertex_position(v),v,av:game_vertex_id()).id
    end)
    p:SetPeerVarOf(nick,PHASE,"dog:"..dog)
    t.wait_until(function() return p:IsPeerWoundedAt(i) end,60,"dog downs guest")
    t.check(av:alive(),"host sees guest down and alive")
    t.main(function() if alife_object(dog) then xrr_release_entity(dog) end end)
    dog=nil
    t.wait(1)
    aim(t,av)
    local start=time_global()
    t.wait_until(function() return not p:IsPeerWoundedAt(i) end,12,"completed rescue hold")
    p:RescueKeyUp()
    t.log("F held ms="..(time_global()-start).." configured="..p:GetRescueHoldMs())
    t.wait_until(function() return p:GetPeerVarOf(nick,STATE)=="revived" end,15,"guest revived")
    t.log("medkit doses="..before.." -> "..doses())
    t.check(doses()==before-1,"one medkit dose spent")
    p:SetPeerVarOf(nick,PHASE,"lethal")
    local item,bag
    t.wait_until(function()
        item,bag=p:GetPeerVarOf(nick,STATE):match("^(%d+)|(%d+)$")
        local se=item and alife_object(tonumber(item))
        return se and se.parent_id==tonumber(bag)
    end,55,"guest loot in server backpack")
    local box=level.object_by_id(tonumber(bag))
    t.check(box and box:section()=="inv_backpack" and t.flat_distance(box:position(),db.actor:position())<12,
        "backpack at second injury site")
    t.wait_until(function() return t.flat_distance(av:position(),db.actor:position())>60 end,15,"respawn away from bag")
    t.check(av:alive() and not p:IsPeerWoundedAt(i),"host sees guest alive again")
    p:SetPeerVarOf(nick,PHASE,"done")
end

local function peer(t)
    local p,a=XrrPlayers(),db.actor
    local id,reason,kit,attacker
    local function on_hit(h)
        if h.draftsman and h.draftsman:section()=="dog_weak" then attacker=h.draftsman:id() end
    end
    local function on_up(r,k) reason,kit=r,k end
    RegisterScriptCallback("actor_on_before_hit",on_hit)
    RegisterScriptCallback("xrr_on_actor_revived",on_up)
    t.defer(function()
        UnregisterScriptCallback("actor_on_before_hit",on_hit)
        UnregisterScriptCallback("xrr_on_actor_revived",on_up)
    end)
    t.wait_until(function() return p:GetPeerVar(PHASE)=="field" end,40,"field signal")
    local home=vector():set(a:position())
    t.main(function()
        local node=level.vertex_id(vector():set(home.x+110,home.y,home.z+19))
        assert(node and node>=0 and node<4294967295,"missing field node")
        a:set_actor_position(level.vertex_position(node))
        alife_create_item("bread",a)
    end)
    t.wait_until(function() return a:object("bread") end,10,"loose item")
    t.wait(2)
    id=a:object("bread"):id()
    a:set_health_ex(0.13)
    t.check(not p:IsLocalWounded(),"standing at 13 percent HP before combat")
    p:SetPeerVar(STATE,"ready")
    t.wait_until(function() return p:IsLocalWounded() end,65,"wounded from dog bite")
    t.log("downed HP="..a.health.." attacker="..tostring(attacker))
    t.check(attacker and p:GetPeerVar(PHASE)=="dog:"..attacker,"guest hit by spawned dog")
    t.wait_until(function() return reason~=nil end,40,"teammate rescue")
    t.log("revive reason="..reason.." medkit="..tostring(kit))
    t.check(reason==0 and kit and kit~="","native teammate rescue with medkit")
    t.wait(4)
    local item=level.object_by_id(id)
    t.check(a:alive() and not p:IsLocalWounded() and item and item:parent() and item:parent():id()==a:id(),
        "revived guest standing with loose loot")
    p:SetPeerVar(STATE,"revived")
    t.wait_until(function() return p:GetPeerVar(PHASE)=="lethal" end,15,"second round")
    -- Trigger another DOWN through GAMMA's normal hit handler. set_health_ex
    -- clamps to -0.01; after the 12% wounded multiplier a repeating wound
    -- at 10% HP costs only 1.32%, less than the active medkit can regenerate.
    local function bag()
        local obj=level.object_by_id(id)
        local owner=obj and obj:parent()
        return owner and owner:section()=="inv_backpack" and owner:id()
    end
    for n=1,2 do
        if p:IsLocalWounded() then break end
        t.main(function()
            local h=hit()
            h.draftsman=a
            h.type,h.power,h.impulse=hit.wound,2,1
            h.direction=vector():set(0,0,1)
            h:bone("bip01_spine")
            a:hit(h)
        end)
        t.wait(0.7)
        t.log("scripted hit "..n.." hp="..a.health.." down="..tostring(p:IsLocalWounded()))
    end
    if not p:IsLocalWounded() then t.fail("second DOWN did not occur") end
    -- Wait out the 2 s entry shield. Use the same staged health-delta
    -- pipeline as condition damage. This is a scripted finisher, not a
    -- claim that bleed-out or a second attack from an NPC caused death.
    t.wait(2.2)
    if not p:IsLocalWounded() then t.fail("self-recovery before lethal condition damage") end
    local deaths=0
    local function on_death() deaths=deaths+1 end
    RegisterScriptCallback("actor_on_before_death",on_death)
    t.defer(function() UnregisterScriptCallback("actor_on_before_death",on_death) end)
    t.log("staging lethal condition damage while down, HP="..a.health)
    t.main(function() a:change_health(-0.4) end)
    t.wait_until(bag,14,"loose item in death bag")
    local box=bag()
    p:SetPeerVar(STATE,id.."|"..box)
    t.wait_until(function() return p:GetPeerVar(PHASE)=="done" end,25,"host bag confirmation")
    t.check(deaths==1,"one engine pre-death callback",deaths)
    t.check(a:alive() and not p:IsLocalWounded() and t.flat_distance(a:position(),home)<60,
        "guest respawned at starting base")
end

return {host=host,peer=peer,timeout=240,join_timeout=480}
