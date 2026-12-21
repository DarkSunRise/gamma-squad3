-- Two fresh clients on the same PC. First let the guest take a ground item
-- and give it back. Then request the same new item on both clients at once.
-- Do not count a trial as contested unless both clients actually saw it free.
local PHASE, RESPONSE = "s3_take_phase", "s3_take_response"
local ITEM, TRIALS = "bandit_patch", 3

local function count()
    local n=0
    db.actor:iterate_inventory(function(_,item)
        if item:section()==ITEM then n=n+1 end
    end)
    return n
end

local function parent(id)
    local se=alife_object(id)
    if se then return se.parent_id end
end

local function free(id)
    local obj=level.object_by_id(id)
    return obj and obj:section()==ITEM and not obj:parent() and parent(id)==65535
end

local function held(id)
    local obj=level.object_by_id(id)
    return obj and obj:section()==ITEM and obj:parent()
        and obj:parent():id()==db.actor:id() and parent(id)==db.actor:id()
end

local function take(t,id,at)
    t.wait_until(function() return os.time()>=at end,5,"pickup clock")
    return t.main(function()
        if not free(id) then return 0 end
        t.log("pickup request id="..id.." tick="..os.time())
        db.actor:take_item(level.object_by_id(id))
        return 1
    end)
end

local function host(t)
    local players=XrrPlayers()
    local nick,avatar
    t.wait_until(function()
        for i=1,players:GetPeerCount() do
            if not players:IsPeerHostAt(i) then
                nick,avatar=players:GetPeerNicknameAt(i),players:GetPeerLocalIdAt(i)
                local av=level.object_by_id(avatar)
                return av and nick~="" and av:position():distance_to(db.actor:position())<4
            end
        end
    end,30,"nearby guest")
    local function say(msg) players:SetPeerVarOf(nick,PHASE,msg) end
    local function hear(mark)
        local result
        t.wait_until(function()
            result=players:GetPeerVarOf(nick,RESPONSE):match("^"..mark..":(.*)$")
            return result
        end,30,mark)
        return result
    end
    hear("start")
    local base=count()
    local remote_base=XrrAlife():PartyItemCount(ITEM)
    local contested=0
    for k=0,TRIALS do
        local before=count()
        local id=t.main(function()
            local av=assert(level.object_by_id(avatar))
            local pos=av:position()
            local here=db.actor:position()
            local mid=vector():set((pos.x+here.x)/2,pos.y+0.25,(pos.z+here.z)/2)
            return alife_create(ITEM,mid,av:level_vertex_id(),av:game_vertex_id()).id
        end)
        t.wait_until(function() return free(id) end,15,"ground item on host")
        say("item"..k..":"..id)
        hear("ready"..k)
        local at=os.time()+2
        say("go"..k..":"..at)
        local sent=k>0 and take(t,id,at) or 0
        local receipt=hear("result"..k)
        local attempt,owns,change=receipt:match("^(%d+),(%d+),(%-?%d+)$")
        attempt,owns,change=tonumber(attempt),tonumber(owns),tonumber(change)
        local mine=held(id) and 1 or 0
        local delta=count()-before
        t.log(string.format("trial=%d id=%d requests=%d/%d ownership=%d/%d inventory=%d/%d",
            k,id,sent,attempt,mine,owns,delta,change))
        t.check(mine+owns==1 and delta==mine and change==owns,"one inventory copy in trial "..k)
        t.check(parent(id)==(mine==1 and db.actor:id() or avatar),"host agrees on owner in trial "..k)
        t.check(XrrAlife():PartyItemCount(ITEM)==remote_base+owns,"remote inventory count in trial "..k)
        if k==0 then
            t.check(attempt==1 and owns==1,"guest-only control pickup")
        elseif sent==1 and attempt==1 then
            contested=contested+1
        end
        say("return"..k..":1")
        hear("settled"..k)
        t.wait_until(function() return held(id) end,12,"item back with host by original ID")
        t.check(count()==base+k+1,"host gained one copy after round trip "..k)
    end
    t.log("contested trials="..contested.."/"..TRIALS)
    t.check(contested>0,"both players requested at least one free item")
    say("end:1")
    t.peers_done()
end

local function peer(t)
    local players=XrrPlayers()
    local hostid
    t.wait_until(function()
        for i=1,players:GetPeerCount() do
            if players:IsPeerHostAt(i) then
                hostid=players:GetPeerNetidAt(i)
                local av=level.object_by_id(players:GetPeerLocalIdAt(i))
                if av and hostid and hostid~="0" and hostid~="" then
                    local pos=av:position()
                    db.actor:set_actor_position(vector():set(pos.x+1,pos.y,pos.z))
                    return true
                end
            end
        end
    end,20,"host avatar")
    local function say(msg) players:SetPeerVar(RESPONSE,msg) end
    local function hear(mark)
        local result
        t.wait_until(function()
            result=tonumber(players:GetPeerVar(PHASE):match("^"..mark..":(%d+)$"))
            return result
        end,30,mark)
        return result
    end
    t.wait(2)
    local base=count()
    say("start:1")
    for k=0,TRIALS do
        local id=hear("item"..k)
        t.wait_until(function() return free(id) end,15,"ground item on guest")
        say("ready"..k..":1")
        local attempt=take(t,id,hear("go"..k))
        t.wait(3)
        local mine=held(id) and 1 or 0
        say("result"..k..":"..attempt..","..mine..","..(count()-base))
        hear("return"..k)
        if mine==1 then
            t.main(function() players:SendGiveItem(hostid,id) end)
        end
        t.wait(2)
        t.check(count()==base and not held(id) and not free(id),"no guest or ground copy after return "..k)
        say("settled"..k..":1")
    end
    hear("end")
end

return {host=host,peer=peer,timeout=155,join_timeout=480}
