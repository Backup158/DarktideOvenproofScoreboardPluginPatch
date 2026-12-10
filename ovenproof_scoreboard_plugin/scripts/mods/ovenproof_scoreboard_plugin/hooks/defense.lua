local mod = get_mod("ovenproof_scoreboard_plugin")
local scoreboard = get_mod("scoreboard")

-- ########################
-- REQUIRES
-- ########################
local InteractionSettings = mod:original_require("scripts/settings/interaction/interaction_settings")
local interaction_results = InteractionSettings.results

-- ############
-- Defense: Helping Allies
-- 	Tracks allies undisabled/revived/rescued
--	Player Interactions
-- ############
mod:hook(CLASS.PlayerInteracteeExtension, "stopped", function(func, self, result, ...)
    local type = self:interaction_type() or ""
    if result == interaction_results.success then
        local unit = self._interactor_unit
        if unit then
            local player = Managers.player:player_by_unit(unit)
            if player then
                local account_id = player:account_id() or player:name()
                if type == "pull_up" or type == "remove_net" then
                    scoreboard:update_stat("total_operatives_helped", account_id, 1)
                elseif type == "revive" then
                    -- mod:echo(">> reviver's account_id (from interaction): "..tostring(account_id))
                    scoreboard:update_stat("total_operatives_revived", account_id, 1)
                elseif type == "rescue" then
                    scoreboard:update_stat("total_operatives_rescued", account_id, 1)
                end
            end
        end
    end
    return func(self, result, ...)
end)