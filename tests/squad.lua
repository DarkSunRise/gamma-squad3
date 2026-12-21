-- Run from the workspace with LuaJIT. Use the actual 1.5 Lua dispatchers,
-- substituting a queue for the network and small stand-ins for engine objects.
local function noop() end
local function no() return false end
local function yes() return true end
local function value(x) return function() return x end end
local function vector()
    return {
        set = function(self, x, y, z)
            if type(x) == "table" then x,y,z = x.x,x.y,x.z end
            self.x,self.y,self.z = x,y,z
            return self
        end,
        distance_to_sqr = function(a,b) return (a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2 end
    }
end
local now, host, serial = 100, nil, 1000
local requests, replies, avatars, boxes = {}, {}, {}, {}
local function machine(n)
    local peer, nick = n > 0, tostring(n)
    local objects, cb, moves = {}, {}, {}
    local factors={weight=30,thirst=true,sleep=true,repair=1,weapon_degradation=1,rewards=1,hit_power=1.5}
    local function get(k) return factors[k] end
    local function set(k,v) assert(not peer,"peer modified difficulty"); factors[k]=v end
    local pos = vector():set(1,2,3)
    local actor = {
        id=value(0), position=value(pos), alive=yes, is_talking=no,
        level_vertex_id=value(5), game_vertex_id=value(6), character_name=value(nick),
        is_on_belt=no, set_health_ex=noop, set_actor_position=noop,
        transfer_item=function(self,item,box)
            moves[#moves+1] = {item=item:id(),box=box:id()}
        end
    }
    if peer then avatars[nick] = actor end
    local function item(id, section)
        objects[id] = {id=value(id),section=value(section),parent=value(actor)}
    end
    item(10,"loot")
    item(11,"quest")
    item(12,"gear")
    item(13,"ammo")
    actor.iterate_ruck=function(self,fn)
        for id=10,13 do fn(self,objects[id]) end
    end
    local players = {
        PeerAvatarId=function(_,id) return avatars[id] and tonumber(id)+50 or -1 end,
        PeerNickByNetid=function(_,id) return id end,
        SendScriptEvent=function(_,target,name,args)
            assert(not peer)
            replies[target] = {name,args,"host"}
            return true
        end
    }
    local world = {SendUseIntent=function(_,verb,id,state,args)
        assert(peer)
        requests[nick] = {verb,id,state,args,nick}
    end}
    local env = setmetatable({
        db={actor=actor}, AC_ID=0, XrrNet=noop, XrrIsClient=value(peer), XrrIsHosted=value(not peer),
        game_difficulties={get_game_factor=get,set_game_factor=set,get_eco_factor=get,set_eco_factor=set},
        XrrPlayers=value(players), XrrWorld=value(world), time_global=function() return now end,
        RegisterScriptCallback=function(k,f) cb[k]=f end,
        printf=noop, printe=error, vector=vector, strformat=string.format, game={translate_string=function(k) return k end},
        hide_hud_all=noop, show_indicators=noop, exec_console_cmd=noop,
        game_statistics={increment_statistic=noop}, actor_menu={set_msg=noop},
        xr_conditions={surge_started=no}, alife_storage_manager={get_state=value({})},
        utils_data={collect_section=value({})}, ini_file=noop, arszi_psy={set_psy_health=noop},
        ini_sys={r_bool_ex=function(_,sec) return sec=="quest" end},
        IsAmmo=function(i) return i:section()=="ammo" end,
        item_backpack={is_in_slot=function(i) return i:section()=="gear" end,is_ammo_for_wpn=yes},
        alife_create=function(section,p,lvid,gvid)
            assert(not peer and lvid==5 and gvid==6)
            serial=serial+1
            boxes[serial]={id=value(serial),section=value(section),position=value(p),is_inv_box_empty=no}
            objects[serial]=boxes[serial]
            return {id=serial}
        end,
        alife_object=function(id) if boxes[id] then return {section_name=value("inv_backpack")} end end,
        level={name=value("cordon"),enable_input=noop,show_weapon=noop,add_pp_effector=noop,
            map_add_object_spot_ser=noop,object_by_id=function(id)
                if id>=51 and id<=54 and not peer then return avatars[tostring(id-50)] end
                return objects[id]
            end}
    }, {__index=_G})
    env._G=env
    for _,k in ipairs({"xrr_use_intent","xrr_script_event","xrr_peer_mdata"}) do
        local m=setmetatable({}, {__index=env})
        setfenv(assert(loadfile(assert(arg[1], "pass path to xrRazom gamedata").."/scripts/"..k..".script")),m)()
        env[k]=m
    end
    setfenv(assert(loadfile("coop/gamedata/scripts/zcc_casual_coop.script")),env)()
    env.on_game_start()
    local _,filter=env.xrr_peer_mdata_manifest()
    assert(#filter.zcc==1 and filter.zcc[1]=="entry")
    cb.actor_on_first_update()
    if not peer then
        assert(factors.weight==50 and factors.repair==0.65 and factors.weapon_degradation==0.65)
        assert(factors.rewards==1 and factors.hit_power==1.5 and not factors.thirst and not factors.sleep)
    end
    local function die()
        local f={ret_value=true}
        cb.actor_on_before_death(0,f)
        assert(f.ret_value==false)
    end
    return {env=env,cb=cb,die=die,moves=moves,objects=objects}
end

assert(loadfile("coop/gamedata/scripts/zcc_casual_coop.script"))
host=machine(0)
local peers={}
for i=1,4 do peers[i]=machine(i); peers[i].die() end
host.die()
host.cb.actor_on_update()
assert(#host.moves==1 and host.moves[1].box==1001)
for i=1,4 do
    local request=requests[tostring(i)]
    host.env.OnWorldUseIntent(unpack(request))
    host.env.OnWorldUseIntent(unpack(request))
end
assert(serial==1005, "duplicate bag request")
host.objects[1002]=nil
host.cb.actor_on_update()
assert(not replies["1"],"sent reply before host could accept a transfer")
host.objects[1002]=boxes[1002]
host.cb.actor_on_update()
assert(replies["1"],"did not release a ready bag")
for i=4,1,-1 do
    local p=peers[i]
    for id,box in pairs(boxes) do if id~=1001+i then p.objects[id]=box end end
    local response=replies[tostring(i)]
    p.env.OnScriptEvent(response[1],"99|1001","host")
    p.env.OnScriptEvent(response[1],"100|1001","4")
    p.cb.actor_on_update()
    assert(#p.moves==0, "accepted unrelated bag")
    if i~=4 then p.env.OnScriptEvent(unpack(response)) end
    p.cb.actor_on_update()
    assert(#p.moves==0, "bag still offline")
    p.objects[1001+i]=boxes[1001+i]
    p.cb.actor_on_update()
    if i==4 then
        assert(#p.moves==0)
    else
        assert(#p.moves==1 and p.moves[1].item==10 and p.moves[1].box==1001+i)
    end
end
now=10200
peers[4].cb.actor_on_update()
peers[4].env.OnScriptEvent(unpack(replies["4"]))
peers[4].cb.actor_on_update()
assert(#peers[4].moves==0,"late reply moved loot")
local flags={ret=false}
host.cb.on_before_save_input(flags)
assert(flags.ret,"mid-transfer save accepted")
local data={}
host.cb.save_state(data)
assert(data.zcc.bags[1005] and data.zcc.entry.level=="cordon")
local env=host.env
env.game_difficulties.set_game_factor("weight",35)
host.cb.load_state(data)
host.cb.actor_on_first_update()
assert(env.game_difficulties.get_game_factor("weight")==35,"manual preference overwritten")
flags.ret=false
host.cb.on_before_save_input(flags)
assert(flags.ret,"field save accepted")
local base={m_game_vertex_id=6,m_level_vertex_id=5,props={base=1,stalker=1}}
env.SIMBOARD={smarts_by_names={village=base}}
env.game_graph=value({vertex=value({level_id=value(1)})})
env.get_actor_true_community=value("stalker")
env.game_relations={is_factions_enemies=function(_,f) return f=="bandit" end}
env.level.vertex_position=value(vector():set(61,2,3))
host.cb.actor_on_first_update()
for typ=1,3 do
    for _,x in ipairs({1,0}) do
        env.db.actor:position().x=x
        flags.ret=false
        host.cb.on_before_save_input(flags,typ)
        assert(flags.ret==(x==0),"wrong save rule at "..(61-x).." m")
    end
end
env.db.actor:position().x=1
base.props={base=1,bandit=1}
host.cb.actor_on_first_update()
flags.ret=false
host.cb.on_before_save_input(flags,2)
assert(flags.ret,"enemy base save accepted")
env.game_difficulties.set_eco_factor("rewards",1.5)
host.cb.load_state({})
host.cb.actor_on_first_update()
assert(env.game_difficulties.get_eco_factor("rewards")==1.5,"easier economy overridden")
print("PASS: host + four peers, overlapping deaths, delayed bags, inventory exclusions, base-only saves, unchanged rewards and user overrides")
