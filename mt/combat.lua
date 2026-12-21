-- Disposable Cordon campaign. No forced target, force_set_goodwill or scripted
-- damage to the player. Only the guest's outgoing test hit is synthetic.
local PHASE, READY, RECEIPT = "s3_fight", "s3_ready", "s3_return"
local passive=command_line():find("-s3_passive",1,true)~=nil

local function guest_hit(obj)
    local h = hit()
    h.draftsman = db.actor
    h.type, h.power, h.impulse = hit.fire_wound, 0.02, 1
    h.direction = vector():sub(obj:position(),db.actor:position()):normalize()
    h:bone("bip01_spine")
    obj:hit(h)
end

local function peer(t)
    local p, a = XrrPlayers(), db.actor
    t.check(XrrIsConnected(), "guest connected")
    -- GAMMA consumes hit.power and sets HP itself. Observe that exact call so
    -- a stray bullet, zone tick or respawn cannot count as this NPC's attack.
    local damage = grok_actor_damage_balancer
    local apply = assert(damage.shit_booster)
    local contacts={}
    damage.shit_booster=function(h,...)
        local who=h.draftsman and h.draftsman:id() or -1
        local before, power, kind=a.health,h.power,h.type
        local result=apply(h,...)
        if not contacts[who] and a.health<before then
            contacts[who]={before=before,after=a.health,kind=kind}
            t.log(string.format("damage id=%d type=%d power=%.4f hp=%.4f->%.4f",who,kind,power,before,a.health))
        end
        return result
    end
    t.defer(function() damage.shit_booster=apply end)
    t.wait_until(function() return p:GetPeerVar(PHASE)=="field" end,40,"field signal")
    t.main(function()
        local origin=a:position()
        local v=level.vertex_id(vector():set(origin.x+110,origin.y,origin.z+19))
        assert(v and v>=0 and v<4294967295,"missing field node")
        a:set_actor_position(level.vertex_position(v))
    end)
    t.wait(2)
    p:SetPeerVar(READY,passive and "passive" or "field")
    local previous="field"
    while true do
        local phase=p:GetPeerVar(PHASE)
        if phase=="end" then break end
        if phase~=previous and phase:match("^npc:") then
            previous=phase
            local id=tonumber(phase:sub(5))
            local obj
            t.wait_until(function()
                obj=level.object_by_id(id)
                return obj and obj:alive()
            end,15,"enemy mirror "..id)
            t.log("guest sees mirror "..obj:section().." id="..id)
            t.main(function() exec_console_cmd("screenshot enemy") end)
            if passive then
                -- Cross the enemy's field of view, without changing its AI.
                t.main(function()
                    local node=level.vertex_in_direction(obj:level_vertex_id(),obj:direction(),5)
                    local pos=level.vertex_position(node)
                    if pos:distance_to(obj:position())>2 then a:set_actor_position(pos) end
                end)
                t.log("guest entered line of sight without attacking")
            else
                t.main(function() guest_hit(obj) end)
            end
            local timeout=time_global()+25000
            while not contacts[id] and time_global()<timeout and p:GetPeerVar(PHASE)==phase do t.wait(0.05) end
            if t.check(contacts[id]~=nil,"guest lost HP to NPC "..id) then
                t.main(function() exec_console_cmd("screenshot combat") end)
                p:SetPeerVar(RECEIPT,phase)
            end
        end
        t.wait(0.05)
    end
    t.check(a:alive(),"guest alive at end")
end

local function host(t)
    local p, nick, av = XrrPlayers()
    t.wait_until(function()
        for i=1,p:GetPeerCount() do
            if not p:IsPeerHostAt(i) then
                nick=p:GetPeerNicknameAt(i)
                av=level.object_by_id(p:GetPeerLocalIdAt(i))
                if av then return true end
            end
        end
    end,30,"peer avatar")
    local current, source
    local function on_hit(npc,amount,dir,who)
        if current and npc:id()==current and who then
            t.log(string.format("host hit npc=%d shooter=%d amount=%.5f",current,who:id(),amount))
            if amount>0 and who:id()==av:id() then source=who:id() end
        end
    end
    RegisterScriptCallback("npc_on_hit_callback",on_hit)
    t.defer(function()
        UnregisterScriptCallback("npc_on_hit_callback",on_hit)
        if current and alife_object(current) then xrr_release_entity(current) end
    end)
    t.clear_hostiles(200)
    p:SetPeerVarOf(nick,PHASE,"field")
    t.wait_until(function() return p:GetPeerVarOf(nick,READY)==(passive and "passive" or "field") end,30,"guest movement")
    local distance=t.flat_distance(av:position(),db.actor:position())
    t.log(string.format("host=%d guest=%d distance=%.1fm",db.actor:id(),av:id(),distance))
    if not t.check(distance>95,"host stays away from encounter") then t.fail("guest still at base") end
    local function encounter(section,stalker)
        t.check(t.flat_distance(av:position(),db.actor:position())>95,"guest in field for "..section)
        local best, range=nil,0
        local look=av:direction()
        local facing=math.atan2(look.z,look.x)
        for i=0,7 do
            local angle=facing+i*math.pi/4
            local dir=vector():set(math.cos(angle),0,math.sin(angle))
            local v=level.vertex_in_direction(av:level_vertex_id(),dir,stalker and 6 or 4)
            local d=level.vertex_position(v):distance_to(av:position())
            if d>range then best,range=v,d end
            if range>3.5 then break end
        end
        assert(best and range>3,"could not place enemy")
        source=nil
        t.main(function()
            current=alife_create(section,level.vertex_position(best),best,av:game_vertex_id()).id
        end)
        t.wait_until(function() return level.object_by_id(current)~=nil end,20,"online "..section)
        local obj=level.object_by_id(current)
        local phase="npc:"..current
        t.log(string.format("spawn %s id=%d distance=%.1fm",section,current,range))
        local start=time_global()
        local target, seen, chosen, natural, recorded, returned, requested
        while time_global()-start<27500 and obj:alive() do
            local enemy
            if stalker then enemy=obj:best_enemy() else enemy=obj:get_enemy() end
            local next_id=enemy and enemy:id()
            if next_id~=target then
                target=next_id
                t.log(section.." target="..tostring(target).." ms="..(time_global()-start))
            end
            seen=seen or obj:see(av)
            if target==av:id() then
                chosen=true
                if not requested then natural=true end
            end
            if not requested and time_global()-start>1100 then
                requested=true
                p:SetPeerVarOf(nick,PHASE,phase)
            end
            local info=db.storage[current]
            if info and info.hitted_by==av:id() then recorded=true end
            returned=p:GetPeerVarOf(nick,RECEIPT)==phase
            if returned and chosen and (passive or not stalker or (source and recorded)) then break end
            t.wait(0.05)
        end
        t.log(section.." passive="..tostring(passive).." targeted before signal="..tostring(natural or false).." saw guest="..tostring(seen or false))
        t.check(chosen,section.." selected guest")
        if passive then
            t.check(seen and not source and not recorded,section.." saw guest without being hit by guest")
        elseif stalker then
            t.check(source==av:id(),"host received hit by guest on bandit")
            t.check(recorded,"GAMMA hitted_by records guest")
        end
        t.check(returned,section.." attack received on guest")
        t.main(function() if alife_object(current) then xrr_release_entity(current) end end)
        current=nil
        t.wait(2)
    end
    encounter("sim_default_bandit_0",true)
    if not passive then encounter("dog_weak",false) end
    p:SetPeerVarOf(nick,PHASE,"end")
    t.peers_done()
end

return {host=host,peer=peer,timeout=155,join_timeout=480}
