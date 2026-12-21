    -- A cold restart loads only the named QA save. Other runs start fresh.
    if SAVE then
        assert(SAVE=="s3_cold","unexpected QA save")
        out("Loading QA save "..SAVE)
        exec_console_cmd("start server("..SAVE.."/single/alife/load) client(localhost)")
        return
    end
    local config = axr_main.config
    local function put(k,v) config:w_value("character_creation","new_game_"..k,v) end
    put("difficulty",2)
    put("economy",2)
    put("economy_treasure",2)
    put("character_name","SquadTest")
    put("faction","stalker")
    put("loadout","wpn_pm,medkit,bandage,bread,bolt,wpn_knife")
    put("money",1000)
    local location = "rookie_village"
    put("map",location)
    config:save()
    out("Starting fresh game at "..tostring(location))
    ui_main_menu.main_menu.StartGame({})
