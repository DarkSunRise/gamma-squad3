-- Disposable Cordon character only. Exercise the same save callback as the menu.
local function blocked(t)
    local flags = {ret=false}
    t.main(function() SendScriptCallback("on_before_save_input",flags,2,"save") end)
    return flags.ret
end
return {
    timeout=110,
    host=function(t)
        t.wait_until(function() return db.actor and db.actor:alive() and level.name()=="l01_escape" end,60,"Cordon")
        t.wait(7)
        local origin=vector():set(db.actor:position())
        t.check(not blocked(t),"manual save allowed at spawn base")
        t.main(function()
            local p=vector():set(origin.x+115,origin.y,origin.z+48)
            local id=level.vertex_id(p)
            assert(id and id>=0 and id<4294967295, "invalid field vertex")
            local dest=level.vertex_position(id)
            assert(dest:distance_to_sqr(p)<225, "no nearby AI node")
            db.actor:set_actor_position(dest)
        end)
        t.wait(3)
        t.log("metres from spawn: "..tostring(t.flat_distance(origin,db.actor:position())))
        t.check(t.flat_distance(origin,db.actor:position())>100,"moved outside village")
        t.check(blocked(t),"manual save rejected in field")
        t.wait(3)
        t.main(function() exec_console_cmd("screenshot field") end)
        t.wait(2)
        t.main(function() db.actor:set_actor_position(origin) end)
        t.wait(2)
        t.check(not blocked(t),"manual save allowed on return")
    end
}
