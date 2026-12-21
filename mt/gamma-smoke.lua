-- Used in the disposable campaign only. Exercise the real technician confirmation
-- with a clean weapon and a damaged internal part, without opening a trader.
local function check_tech(t)
    t.check(ui_mcm.get("yasc/enableCampfireSaving")==false,"no extra campfire rule")
    t.check(ui_mcm.get("body_health_system/NEW_LIMB_PENALTIES_FEATURE") and
        ui_mcm.get("body_health_system/arm_penalty_minimum_hp")==3 and
        ui_mcm.get("body_health_system/leg_limping_damage_minimum_hp")==-1,"lighter limb penalties")
    t.check(dialog_blackmarket.dialogs_table["mar_base_owl_stalker_trader"]=="blackmarket_nato_1","Black Market loaded")
    t.check(arti_jamming and item_parts and ui_inventory, "GAMMA parts and inventory loaded")
    t.main(function()
        local gun = db.actor:object("wpn_pm")
        if not gun then alife_create_item("wpn_pm",db.actor) end
    end)
    t.wait_until(function() return db.actor:object("wpn_pm") end,10,"PM in inventory")
    t.main(function()
        local gun = db.actor:object("wpn_pm")
        gun:set_condition(0.99999)
        local parts = item_parts.get_parts_con(gun,nil,true)
        local key
        for sec,v in pairs(parts or {}) do
            if IsItem("part",sec) and type(v)=="number" then key=sec break end
        end
        t.check(key~=nil,"PM has internal parts")
        if not key then return end
        parts[key] = 45
        item_parts.set_parts_con(gun:id(),parts)
        local noop = function() end
        local ui={upgr={id=gun:id()}, Print=noop, On_Item_Update=noop, npc_up_repair={Enable=noop}}
        local price=inventory_upgrades_mp.how_much_repair(gun:section(),0.45)
        db.actor:give_money(price+100)
        local cash=db.actor:money()
        ui_inventory.UIInventory.RMode_RepairYes(ui)
        local after=item_parts.get_parts_con(gun,nil,true)
        t.log("PM part="..key.." before=45 after="..tostring(after[key]).." paid="..(cash-db.actor:money()).." quote="..price)
        t.check(price>0 and cash-db.actor:money()==price,"quoted repair cost charged")
        t.check(after[key]==100,"internal part repaired")
        ui_inventory.UIInventory.RMode_RepairYes(ui)
        t.check(cash-db.actor:money()==price,"no double billing")
    end)
end

-- Used by xrRazom's in-game runner, with the fresh-character menu entry
-- supplied by mt/new-character.lua. This test never loads a campaign.
local function check_player(t)
    t.wait(3)
    t.check(db.actor and db.actor:alive(), "live actor")
    t.check(level.name() and level.name() ~= "fake_start", "playable level", level.name())
    local g,e = game_difficulties.get_game_factor,game_difficulties.get_eco_factor
    t.log(string.format("level=%s weight=%s repair=%s wear=%s rewards=%s sleep=%s thirst=%s",
        level.name(),tostring(g("weight")),tostring(e("repair")),tostring(e("weapon_degradation")),
        tostring(e("rewards")),tostring(g("sleep")),tostring(g("thirst"))))
    t.check(g("weight") >= 50, "carry weight")
    t.check(e("repair") <= 0.651 and e("weapon_degradation") <= 0.651, "reduced upkeep")
    t.check(math.abs(e("rewards")-1.1)<0.001, "GAMMA Scavenger rewards")
    t.check(not g("thirst") and not g("sleep"), "survival timers off")
    check_tech(t)
    local m=alife_storage_manager.get_state()
    SendScriptCallback("save_state",m)
    t.check(m.zcc and m.zcc.entry and m.zcc.entry.level == level.name(), "plugin saved level entry")
    if not command_line():find("-zcc_bags",1,true) then return end
    -- Trigger the same pre-death callback as the binder, without defeating a
    -- teammate or testing an actual wound. Verify ownership in the running world.
    t.main(function() alife_create_item("bread",db.actor) end)
    t.wait_until(function() return db.actor:object("bread") ~= nil end,8,"test item")
    local id = db.actor:object("bread"):id()
    t.log("test item id="..id)
    t.wait(1)
    local flags={ret_value=true}
    t.main(function() SendScriptCallback("actor_on_before_death",AC_ID,flags) end)
    t.check(not flags.ret_value, "death intercepted")
    local function container()
        local item=level.object_by_id(id)
        local box=item and item:parent()
        return box and box:section()=="inv_backpack" and box:id()
    end
    t.wait_until(container,13,"item moved into a backpack")
    local bag = container()
    t.log("confirmed item="..id.." bag="..bag)
    local p=XrrPlayers()
    if XrrIsConnected() then
        local mark=id.."|"..bag
        p:SetPeerVar("zcc_probe",mark)
        t.wait_until(function() return p:GetPeerVar("zcc_ack")==mark end,35,"host ownership check")
    else
        local seen={[bag]=true}
        local names={}
        for i=1,p:GetPeerCount() do names[i]=p:GetPeerNicknameAt(i) end
        local expected=tonumber(command_line():match("%-xrr_peers%s+(%d+)")) or 0
        t.check(#names==expected,"all players together")
        for _,nick in ipairs(names) do
            local mark,who,where
            t.wait_until(function()
                mark=p:GetPeerVarOf(nick,"zcc_probe")
                who,where=mark:match("^(%d+)|(%d+)$")
                local se=who and alife_object(tonumber(who))
                return se and se.parent_id==tonumber(where)
            end,15,"server-side inventory of "..nick)
            t.check(not seen[tonumber(where)],"unique bag for "..nick)
            seen[tonumber(where)]=true
            t.log("host verified "..nick.." item="..who.." bag="..where)
            p:SetPeerVarOf(nick,"zcc_ack",mark)
        end
    end
    t.wait(3)
    t.check(db.actor:alive(), "alive after respawn")
    if XrrIsHosted() then
        local flags={ret=false}
        t.main(function() SendScriptCallback("on_before_save_input",flags,2,"save") end)
        t.check(not flags.ret, "host can save at respawn base")
    end
end
return {
    timeout=140, join_timeout=480,
    host=function(t)
        t.check(XrrNet():IsListening(),"LAN session listening")
        check_player(t)
        t.log("connected peers: "..XrrPlayers():GetPeerCount())
        t.wait(3)
    end,
    peer=function(t)
        t.check(XrrIsConnected(),"joined host")
        check_player(t)
    end
}
