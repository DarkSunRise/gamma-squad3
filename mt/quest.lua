-- Two fresh Cordon characters. Fix the offer to one of Sidorovich's valid
-- jobs, then let the live task manager, party inventory and payment code run.
-- No dialogue clicks or simulated remote packets. Run in disposable QA only.
local TID="esc_m_trader_task_3"
local FETCH=TID.."_fetch"
local ITEM, NEED="bandit_patch",6
local PHASE, ACK="s3_fetch_phase","s3_fetch_ack"

local function count()
    local n=0
    db.actor:iterate_inventory(function(_,item)
        if item:section()==ITEM then n=n+1 end
    end)
    return n
end

local function active(stage)
    local job=task_manager.get_task_manager().task_info[TID]
    return job and job.stage==stage and db.actor:get_task(TID,true)~=nil
end

local function check_offer(t)
    t.wait_until(function() return active(0) end,25,"active fetch order")
    local item=load_var(db.actor,FETCH)
    local need=load_var(db.actor,FETCH.."_count")
    t.log(string.format("offer %s %s x%s",TID,tostring(item),tostring(need)))
    t.check(item==ITEM and tonumber(need)==NEED,"order contents match")
end

-- GAMMA gives each player a separate roll. Compare each wallet with its own
-- real payment, not with the other player's roll. Restore the hook on abort.
local function observe(t)
    local base=db.actor:money()
    local pay=xr_effects.reward_random_money
    local calls,total=0,0
    xr_effects.reward_random_money=function(...)
        local before=db.actor:money()
        local result=pay(...)
        local delta=db.actor:money()-before
        calls,total=calls+1,total+delta
        t.log("reward_random_money delta="..delta)
        return result
    end
    t.defer(function() xr_effects.reward_random_money=pay end)
    return function()
        t.wait_until(function() return db.actor:get_task(TID,true)==nil end,25,"order closed")
        t.wait(6) -- GAMMA's delayed fetch payment and any duplicate deliveries
        local delta=db.actor:money()-base
        t.log(string.format("closed calls=%d paid=%d wallet_delta=%d remaining=%d",calls,total,delta,count()))
        t.check(calls==1 and total>0 and delta==total,"one positive fetch payment")
        t.check(count()==0,"no patches left in personal inventory")
        t.check(db.actor:get_task(TID,true)==nil,"order stays closed")
    end
end

local function fresh(t)
    t.wait(2)
    if level.name()~="l01_escape" or count()~=0 or task_manager.get_task_manager().task_info[TID] then
        t.fail("expected fresh Cordon player without bandit patches or existing order")
    end
end

local function host(t)
    fresh(t)
    local players=XrrPlayers()
    local nick,netid,avatar
    t.wait_until(function()
        for i=1,players:GetPeerCount() do
            if not players:IsPeerHostAt(i) then
                nick,netid,avatar=players:GetPeerNicknameAt(i),players:GetPeerNetidAt(i),players:GetPeerLocalIdAt(i)
                return nick and nick~="" and avatar and avatar~=0
            end
        end
    end,30,"peer avatar")
    local function ack(mark)
        t.wait_until(function() return players:GetPeerVarOf(nick,ACK)==mark end,40,"peer "..mark)
    end
    local function send(mark) players:SetPeerVarOf(nick,PHASE,mark) end
    ack("ready")
    local tm=task_manager.get_task_manager()
    local giver=get_story_object_id("esc_m_trader")
    if not giver or not alife_object(giver) then t.fail("Sidorovich missing") end
    t.main(function()
        save_var(db.actor,FETCH,ITEM)
        save_var(db.actor,FETCH.."_count",NEED)
        tm:give_task(TID,giver)
    end)
    check_offer(t)
    ack("order")

    -- Five patches are not enough, even after moving one to the guest.
    local gift
    t.main(function()
        for _=1,NEED-1 do gift=alife_create_item(ITEM,db.actor).id end
    end)
    t.wait_until(function() return count()==NEED-1 end,15,"host items")
    t.main(function() players:SendGiveItem(netid,gift) end)
    send("gift:"..gift)
    ack("received")
    local function owned()
        local obj=alife_object(gift)
        return obj and obj.parent_id==avatar and XrrAlife():PartyItemCount(ITEM)==1
    end
    t.wait_until(owned,15,"guest ownership on host")
    t.check(count()==NEED-2 and active(0),"one gift removed and five total still incomplete")
    t.main(function() alife_create_item(ITEM,db.actor) end)
    t.wait_until(function() return active(1) end,30,"team fetch stage 1")
    ack("handin")
    t.check(count()==NEED-1 and owned(),"five local plus one remote ready for turn-in")
    local verify=observe(t)
    t.main(function() tm:set_task_completed(TID) end)
    verify()
    t.check(XrrAlife():PartyItemCount(ITEM)==0,"host sees no unconsumed remote patches")
    ack("done")
    send("end")
    t.peers_done()
end

local function peer(t)
    fresh(t)
    local players=XrrPlayers()
    local function ack(mark) players:SetPeerVar(ACK,mark) end
    ack("ready")
    check_offer(t)
    ack("order")
    local gift
    t.wait_until(function()
        gift=tonumber(players:GetPeerVar(PHASE):match("^gift:(%d+)$"))
        if not gift then return false end
        local obj,se=level.object_by_id(gift),alife_object(gift)
        return obj and obj:section()==ITEM and obj:parent() and obj:parent():id()==db.actor:id()
            and se and se.parent_id==db.actor:id()
    end,30,"gift in guest inventory by exact ID")
    t.check(count()==1 and active(0),"guest received one patch while order pending")
    ack("received")
    t.wait_until(function() return active(1) end,35,"guest sees stage 1")
    t.check(count()==1,"guest retained exactly one patch before turn-in")
    local verify=observe(t)
    ack("handin")
    verify()
    ack("done")
    t.wait_until(function() return players:GetPeerVar(PHASE)=="end" end,25,"host verification")
end

return {host=host,peer=peer,timeout=185,join_timeout=480}
