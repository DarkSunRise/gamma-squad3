-- Run save, let both processes quit, then run resume. The oracle is outside
-- the game save and xrRazom sidecar, in each disposable role's own log folder.
local resume=command_line():find("-xrr_save s3_cold",1,true)~=nil
local key="s3_cold_status"
local function probe(t,guest)
    local a=db.actor
    t.wait(4)
    local path=getFS():update_path("$logs$","s3_cold.txt")
    local wanted={}
    if resume then
        local f=assert(io.open(path,"r"))
        for line in f:lines() do
            local name,val=line:match("^([%w_]+)=(.+)$")
            wanted[name]=val
        end
        f:close()
        assert(wanted.cash and wanted.part,"missing reference snapshot")
    else
        t.main(function()
            a:give_money(guest and 1379 or 2543)
            a:change_character_rank(guest and 102 or 213)
            a:change_character_reputation(guest and 29 or 41)
            if not a:object("wpn_pm") then alife_create_item("wpn_pm",a) end
        end)
        t.wait_until(function() return a:object("wpn_pm") end,12,"PM issued")
        t.main(function()
            local g=a:object("wpn_pm")
            g:set_condition(guest and 0.73 or 0.85)
            local parts=item_parts.get_parts_con(g,nil,true)
            for name,value in pairs(parts or {}) do
                if IsItem("part",name) and type(value)=="number" then
                    parts[name]=guest and 47 or 64
                    wanted.part=name
                    item_parts.set_parts_con(g:id(),parts)
                    break
                end
            end
            assert(wanted.part,"no PM part")
        end)
        t.wait(4)
    end
    local g=a:object("wpn_pm")
    local parts=g and item_parts.get_parts_con(g,nil,false)
    local count=0
    a:iterate_inventory(function(_,item) if item:section()=="wpn_pm" then count=count+1 end end,a)
    local state={cash=a:money(),rank=a:character_rank(),rep=a:character_reputation(),
        level=level.name(),part=wanted.part,wear=parts and parts[wanted.part] or -1,
        condition=g and math.floor(g:condition()*100+0.5) or -1,pistols=count}
    local f
    if not resume then f=assert(io.open(path,"w")) end
    for _,k in ipairs({"cash","rank","rep","level","pistols","condition","part","wear"}) do
        local value=tostring(state[k])
        t.log(k.."="..value)
        if resume then
            t.check(value==wanted[k],"restored "..k,"expected "..tostring(wanted[k])..", got "..value)
        else
            f:write(k.."="..value.."\n")
        end
    end
    if f then f:close() end
    t.check(count>0 and state.wear>0,"PM and internal part present")
    if not resume then
        t.check(state.wear==(guest and 47 or 64),"distinct part wear set")
    end
end
return {
    timeout=110,join_timeout=420,
    host=function(t)
        local p=XrrPlayers()
        local nick=p:GetPeerNicknameAt(1)
        probe(t,false)
        t.wait_until(function() return p:GetPeerVarOf(nick,key)==(resume and "loaded" or "ready") end,45,"guest snapshot")
        if not resume then
            local flags={ret=false}
            t.main(function() SendScriptCallback("on_before_save_input",flags,2,"save") end)
            if flags.ret then t.fail("save blocked at starting base") end
            t.wait(3)
            t.cmd("save s3_cold")
            t.wait(5)
        end
        p:SetPeerVarOf(nick,key,resume and "finish" or "saved")
        t.peers_done()
    end,
    peer=function(t)
        t.check(XrrIsConnected(),"guest connected")
        local p=XrrPlayers()
        if resume then t.check(p:GetPeerVar(key)=="ready","peer sidecar marker") end
        probe(t,true)
        p:SetPeerVar(key,resume and "loaded" or "ready")
        t.wait_until(function() return p:GetPeerVar(key)==(resume and "finish" or "saved") end,60,"host confirmation")
    end
}
