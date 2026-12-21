-- Only loaded by the Squad3QA runner. Delay its normal new-game request
-- until the menu has rendered after a visit to Mod Configuration Menu.
if not level.present() then
    local menu, mcm = ui_main_menu.main_menu, ui_mcm.UI_MCM
    local start, update, mcm_update = menu.StartGame, menu.Update, mcm.Update
    local opened, applied, requested
    menu.StartGame = function(self)
        requested = self
    end
    mcm.Update = function(self, ...)
        mcm_update(self, ...)
        if opened and not applied and time_continual() - opened > 1000 then
            self:OnButton_Accept()
            applied = time_continual()
            printf("[render-test] applied MCM")
        end
    end
    local ready, captured
    menu.Update = function(self, ...)
        update(self, ...)
        if not requested then return end
        local now = time_continual()
        ready = ready or now
        if not opened and now - ready > 1500 then
            opened = now
            self:OnButton_mcm_clicked()
        elseif applied and not captured and now - applied > 1500 then
            exec_console_cmd("screenshot menu")
            captured = now
        elseif captured and now - captured > 1200 then
            menu.StartGame, menu.Update, mcm.Update = start, update, mcm_update
            start(requested)
        elseif now - ready > 30000 then
            printf("[render-test] menu timeout")
            exec_console_cmd("quit")
        end
    end
end

return {
    timeout = 120,
    host = function(t)
        t.wait_until(function()
            return db.actor and db.actor:alive() and level.name() ~= "fake_start"
        end, 75, "live character")
        t.log("Testing rendered world on " .. level.name())
        t.wait(7)
        t.main(function() exec_console_cmd("screenshot world") end)
        t.wait(6)
        t.main(function() exec_console_cmd("screenshot world") end)
        t.wait(2)
    end
}
