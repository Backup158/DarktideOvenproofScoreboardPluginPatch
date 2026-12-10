local mod = get_mod("ovenproof_scoreboard_plugin")
local scoreboard = get_mod("scoreboard")

-- #######
-- Optimizations for globals
-- #######
local pairs = pairs
--local type = type

local math_max, math_ceil, math_floor, math_round = math.max, math.ceil, math.floor, math.round

local tonumber, tostring = tonumber, tostring

local string = string
local string_len = string.len
local string_sub = string.sub
local string_format = string.format

-- ########################
-- Data
-- ########################
local mod_melee_lessers = mod.melee_lessers
local mod_ranged_lessers = mod.ranged_lessers
local mod_melee_elites = mod.melee_elites
local mod_ranged_elites = mod.ranged_elites
local mod_specials = mod.specials
local mod_disablers = mod.disablers
local mod_bosses = mod.bosses
local mod_skip = mod.skip

local mod_melee_attack_types = mod.melee_attack_types
local mod_melee_damage_profiles = mod.melee_damage_profiles
local mod_ranged_attack_types = mod.ranged_attack_types
local mod_ranged_damage_profiles = mod.ranged_damage_profiles
local mod_blitz_attack_types = mod.blitz_attack_types
local mod_blitz_damage_profiles = mod.blitz_damage_profiles
local mod_companion_attack_types = mod.companion_attack_types
local mod_companion_damage_profiles = mod.companion_damage_profiles
local mod_bleeding_damage_profiles = mod.bleeding_damage_profiles
local mod_burning_damage_profiles = mod.burning_damage_profiles
local mod_electrocution_damage_profiles = mod.electrocution_damage_profiles
local mod_warpfire_damage_profiles = mod.warpfire_damage_profiles
local mod_toxin_damage_profiles = mod.toxin_damage_profiles
local mod_holy_damage_profiles = mod.holy_damage_profiles
local mod_environmental_damage_profiles = mod.environmental_damage_profiles

local mod_states_disabled = mod.states_disabled
local mod_optional_states_disabled = mod.optional_states_disabled

--		to see who's disabled (and for when they get freed)
--      Used for assists and saves when killing the Trapper and such
local tracked_disabled_players_for_players = {}

-- ############
-- Player from Unit
-- ############
local function player_from_unit(unit)
	local players = Managers.player:players()
	for _, player in pairs(players) do
		if player.player_unit == unit then
			return player
		end
	end
	return nil
end

-- ############
-- Need to Revert Explosion Hitrate?
-- DESCRIPTION: Checks if user does not want explosions to affect hitrate, and if the given damage type is an explosion
-- PARAMETERS:
--	is_damage_type_affecting_hitrate; boolean; if user wants explosions to affect hitrate
--	damage_name; string; name of the damage type, such as "bolter_m2_stop_explosion"
-- RETURN: true if both conditions in description are true
-- ############
local function need_to_revert_explosion_hitrate(is_damage_type_affecting_hitrate, damage_name)
	return not is_damage_type_affecting_hitrate 
			and string_len(damage_name) > 8 -- make sure name is long enough to get a substring without crashing
			and string_sub(damage_name, -9) == "explosion" -- if it ends in "explosion" such as "bolter_m2_stop_explosion" (there's 2 each)
end

-- 
local echo_or_info_message_based_on_debug = mod.echo_or_info_message_based_on_debug


-- ########################
-- Hooks
-- ########################
-- ############
-- Defense
--	Track damage taken and times disabled/downed/killed
--	Player State
-- ############
mod:hook(CLASS.PlayerHuskHealthExtension, "fixed_update", function(func, self, unit, dt, t, ...)
    -- local Breed = scoreboard:original_require("scripts/utilities/breed")
    if unit then
        local player = Managers.player:player_by_unit(unit)
        if player then		
            local account_id = player:account_id() or player:name()			
            local player_state = self._character_state_read_component.state_name
            if self._damage and self._damage > 0 then
                scoreboard:update_stat("total_damage_taken", account_id, self._damage)
                mod:calculate_damage_done_taken_ratio(account_id)
            end
            
            local unit_data_extension = ScriptUnit.extension(unit, "unit_data_system")
            local disabled_character_state_component = unit_data_extension:read_component("disabled_character_state")
            if disabled_character_state_component then
                local is_disabled = disabled_character_state_component.is_disabled
                -- local is_pounced = is_disabled and disabled_character_state_component.disabling_type == "pounced"
                local disabling_unit = disabled_character_state_component.disabling_unit
                
                if is_disabled and disabling_unit then
                    tracked_disabled_players_for_players[account_id] = disabling_unit
                end
            end

            self._player_state_tracker = self._player_state_tracker or {}
            self._player_state_tracker[account_id] = self._player_state_tracker[account_id] or {}
            self._player_state_tracker[account_id].state = self._player_state_tracker[account_id].state or {}
            
            if self._player_state_tracker[account_id].state ~= player_state then
                if 	(	not mod_states_disabled[self._player_state_tracker[account_id].state] 
                        and not mod_states_disabled[player_state] 
                    ) and
                    (	not mod_optional_states_disabled[self._player_state_tracker[account_id].state]
                        and not mod_optional_states_disabled[player_state] 
                    )
                then
                    tracked_disabled_players_for_players[account_id] = nil
                end
                self._player_state_tracker[account_id].state = player_state
                if mod_states_disabled[player_state] then
                    -- mod:echo("uwu Typical disabled state: "..player_state.." caught account: "..account_id.." ("..tostring(player:name())..")")
                    scoreboard:update_stat("total_times_disabled", account_id, 1)
                -- optionally tracks these disabled states, if enabled
                elseif mod_optional_states_disabled[player_state] then
                    -- mod:echo("uwu Optional state: "..player_state.." caught account: "..account_id.." ("..tostring(player:name())..")")
                    if mod:get("track_"..player_state) then
                        -- mod:echo(">> Tracking that optional state: "..player_state)
                        scoreboard:update_stat("total_times_disabled", account_id, 1)
                    end
                elseif player_state == "knocked_down" then
                    scoreboard:update_stat("total_times_downed", account_id, 1)
                elseif player_state == "dead" then
                    scoreboard:update_stat("total_times_killed", account_id, 1)
                end
            end
        end
    end
    return func(self, unit, dt, t, ...)
end)

-- ############
-- Offense
--	Damage, kills, and crit/weakspot rate
--	Attack reports
-- ############
mod:hook(CLASS.AttackReportManager, "add_attack_result", function(func, self, damage_profile, attacked_unit, attacking_unit, attack_direction, hit_world_position, hit_weakspot, damage, attack_result, attack_type, damage_efficiency, is_critical_strike, ...)
    local player = attacking_unit and player_from_unit(attacking_unit)
    -- Only check damage if done by a player. @Backup158: Could there be a check for companion that can be associated with the player?
    if player then
        local target_is_player = attacked_unit and player_from_unit(attacked_unit)
        
        if damage > 0 then			
            local Breed = scoreboard:original_require("scripts/utilities/breed")
            local actual_damage
            local account_id = player:account_id() or player:name()

            local unit_data_extension = ScriptUnit.has_extension(attacked_unit, "unit_data_system")
            local breed_or_nil = unit_data_extension and unit_data_extension:breed()
            local target_is_minion = breed_or_nil and Breed.is_minion(breed_or_nil)

            -- Updates stats depending on what the target type
            -- 	Minion is effectively enemies, since friendly minions can't get damaged by you
            --  Player is player
            if target_is_minion then
                local unit_health_extension = ScriptUnit.has_extension(attacked_unit, "health_system")
                local damage_taken = unit_health_extension and unit_health_extension:damage_taken()
                local max_health = unit_health_extension and unit_health_extension:max_health()

                if attack_result == "died" then
                    if Managers.state.mission:mission().name == "tg_shooting_range" then
                        actual_damage = max_health - damage_taken + damage
                    else
                        actual_damage = max_health - damage_taken
                    end
                    scoreboard:update_stat("total_kills", account_id, 1)

                    -- killed a disabler while an ally was disabled
                    if mod_disablers[breed_or_nil.name] then
                        for k,v in pairs(tracked_disabled_players_for_players) do
                            if v == attacked_unit then
                                scoreboard:update_stat("total_operatives_helped", account_id, 1)
                                tracked_disabled_players_for_players[k] = nil
                            end
                        end
                    end

                else
                    actual_damage = damage
                end
                
                scoreboard:update_stat("total_damage", account_id, actual_damage)
                mod:calculate_damage_done_taken_ratio(account_id)
                
                -- ------------------------
                -- Updating Fun Stuff
                -- ------------------------
                self._attack_report_tracker = self._attack_report_tracker or {}
                self._attack_report_tracker[account_id] = self._attack_report_tracker[account_id] or {}
                self._attack_report_tracker[account_id].highest_single_hit = self._attack_report_tracker[account_id].highest_single_hit or 0
                self._attack_report_tracker[account_id].one_shots = self._attack_report_tracker[account_id].one_shots or 0

                if actual_damage > self._attack_report_tracker[account_id].highest_single_hit then
                    self._attack_report_tracker[account_id].highest_single_hit = actual_damage
                    -- @Backup158: actual_damage is the same as damage
                    mod:replace_row_text_and_value("highest_single_hit", account_id, math_floor(damage))
                end
                
                if actual_damage == max_health then
                    scoreboard:update_stat("one_shots", account_id, 1)
                end	

                -- ------------------------
                -- Splitting damage into subtypes (melee, ranged, etc.)
                -- ------------------------
                -- @Backup158: There is so much copy pasted code here lmao. But I think just leaving it as-is is better for performance and clarity, so refactoring would be a bit of waste of time.
                -- ------------
                --	Melee
                -- ------------
                -- manual exception for companion, due to shared damage profile
                if mod_melee_attack_types[attack_type] or (mod_melee_damage_profiles[damage_profile.name] and not mod_companion_attack_types[attack_type]) then
                    self._melee_rate = (self._melee_rate or {})
                    self._melee_rate[account_id] = self._melee_rate[account_id] or {}
                    self._melee_rate[account_id].hits = self._melee_rate[account_id].hits or 0
                    self._melee_rate[account_id].hits = self._melee_rate[account_id].hits +1
                    -- Reverting the hit added if it's an explosion and we set that to not happen
                    --	I'm pretty sure explosions don't crit so this should be fine
                    if need_to_revert_explosion_hitrate(explosions_affect_melee_hitrate, damage_profile.name) then
                        self._melee_rate[account_id].hits = self._melee_rate[account_id].hits - 1
                    end
                    self._melee_rate[account_id].weakspots = self._melee_rate[account_id].weakspots or 0
                    self._melee_rate[account_id].crits = self._melee_rate[account_id].crits or 0
                                        
                    scoreboard:update_stat("total_melee_damage", account_id, actual_damage)
                    if hit_weakspot then
                        self._melee_rate[account_id].weakspots = self._melee_rate[account_id].weakspots + 1
                    end
                    if is_critical_strike then
                        self._melee_rate[account_id].crits = self._melee_rate[account_id].crits + 1
                    end
                    if attack_result == "died" then
                        scoreboard:update_stat("total_melee_kills", account_id, 1)
                    end
                    
                    self._melee_rate[account_id].cr = self._melee_rate[account_id].crits / self._melee_rate[account_id].hits * 100
                    self._melee_rate[account_id].wr = self._melee_rate[account_id].weakspots / self._melee_rate[account_id].hits * 100
                    
                    mod:replace_key_to_edit("melee_cr", account_id, self._melee_rate[account_id].cr)
                    mod:replace_key_to_edit("melee_wr", account_id, self._melee_rate[account_id].wr)
                -- ------------
                --	Blitz
                -- 	Blitzes overlap with ranged damage, so this check must be done first
                --  Tracks Crit and Weakspot because of Assail and such
                -- ------------
                elseif track_blitz_damage 
                and (mod_blitz_attack_types[attack_type] 
                    or mod_blitz_damage_profiles[damage_profile.name]
                    ) 
                then
                    self._blitz_rate = self._blitz_rate or {}
                    self._blitz_rate[account_id] = self._blitz_rate[account_id] or {}
                    self._blitz_rate[account_id].hits = self._blitz_rate[account_id].hits or 0
                    self._blitz_rate[account_id].hits = self._blitz_rate[account_id].hits +1
                    
                    scoreboard:update_stat("total_blitz_damage", account_id, actual_damage)
                    if attack_result == "died" then
                        scoreboard:update_stat("total_blitz_kills", account_id, 1)
                    end

                    if track_blitz_wr then
                        self._blitz_rate[account_id].weakspots = self._blitz_rate[account_id].weakspots or 0
                        if hit_weakspot then
                            self._blitz_rate[account_id].weakspots = self._blitz_rate[account_id].weakspots + 1
                        end
                        self._blitz_rate[account_id].wr = self._blitz_rate[account_id].weakspots / self._blitz_rate[account_id].hits * 100
                        mod:replace_key_to_edit("blitz_wr", account_id, self._blitz_rate[account_id].wr)
                    end
                    
                    if track_blitz_cr then
                        self._blitz_rate[account_id].crits = self._blitz_rate[account_id].crits or 0
                        if is_critical_strike then
                            self._blitz_rate[account_id].crits = self._blitz_rate[account_id].crits + 1
                        end
                        self._blitz_rate[account_id].cr = self._blitz_rate[account_id].crits / self._blitz_rate[account_id].hits * 100
                        mod:replace_key_to_edit("blitz_cr", account_id, self._blitz_rate[account_id].cr)
                    end
                -- ------------
                --	Companion
                --  After Skitarii released, companion overlaps with ranged too
                -- ------------
                elseif mod_companion_attack_types[attack_type] or mod_companion_damage_profiles[damage_profile.name] then
                    -- Crit and Weakspot rates don't matter
    
                    -- By default, uses its own companion row, which reads: total_companion_damage and total_companion_kills
                    scoreboard:update_stat(mod.separate_companion_damage.damage, account_id, actual_damage)

                    if attack_result == "died" then
                        scoreboard:update_stat(mod.separate_companion_damage.kills, account_id, 1)
                    end
                -- ------------
                --	Ranged
                -- ------------
                elseif mod_ranged_attack_types[attack_type] or mod_ranged_damage_profiles[damage_profile.name] then
                    self._ranged_rate = self._ranged_rate or {}
                    self._ranged_rate[account_id] = self._ranged_rate[account_id] or {}
                    self._ranged_rate[account_id].hits = self._ranged_rate[account_id].hits or 0
                    self._ranged_rate[account_id].hits = self._ranged_rate[account_id].hits +1
                    -- Reverting the hit added if it's an explosion and we set that to not happen
                    --	I'm pretty sure explosions don't crit so this should be fine
                    if need_to_revert_explosion_hitrate(mod.explosions_affect_ranged_hitrate, damage_profile.name) then
                        self._ranged_rate[account_id].hits = self._ranged_rate[account_id].hits - 1
                        --mod:echo(damage_profile.name.." is an explosion and hitrate was reverted")
                        --mod:echo("weakspot: "..tostring(hit_weakspot))
                        --mod:echo("crit: "..tostring(is_critical_strike))
                    end
                    self._ranged_rate[account_id].weakspots = self._ranged_rate[account_id].weakspots or 0
                    self._ranged_rate[account_id].crits = self._ranged_rate[account_id].crits or 0
                    
                    scoreboard:update_stat("total_ranged_damage", account_id, actual_damage)
                    if hit_weakspot then
                        self._ranged_rate[account_id].weakspots = self._ranged_rate[account_id].weakspots + 1
                    end
                    if is_critical_strike then
                        self._ranged_rate[account_id].crits = self._ranged_rate[account_id].crits + 1
                    end
                    if attack_result == "died" then
                        scoreboard:update_stat("total_ranged_kills", account_id, 1)
                    end
                    
                    self._ranged_rate[account_id].cr = self._ranged_rate[account_id].crits / self._ranged_rate[account_id].hits * 100
                    self._ranged_rate[account_id].wr = self._ranged_rate[account_id].weakspots / self._ranged_rate[account_id].hits * 100
                    
                    mod:replace_key_to_edit("ranged_cr", account_id, self._ranged_rate[account_id].cr)
                    mod:replace_key_to_edit("ranged_wr", account_id, self._ranged_rate[account_id].wr)
                -- ------------
                -- Damage Over Time
                -- ------------
                -- @Backup158: Given how many the game is dumping onto us, I've made it more modular. Each DOT can be added to its own row, or counted as a single Total DOT row.
                -- Users select which ones they want through the mod options
                -- The idea is, if they want to see this row, track it in its specific row.
                -- 		If not but they want generic, put it there. This also doesn't track rates
                -- 		If they have neither selected, no need to do work
                -- ------
                --	Bleed
                -- ------
                elseif mod_bleeding_damage_profiles[damage_profile.name] then
                    -- self._bleeding_rate = self._bleeding_rate or {}
                    -- self._bleeding_rate[account_id] = self._bleeding_rate[account_id] or {}
                    -- self._bleeding_rate[account_id].hits = self._bleeding_rate[account_id].hits or 0
                    -- self._bleeding_rate[account_id].hits = self._bleeding_rate[account_id].hits + 1
                    -- self._bleeding_rate[account_id].crits = self._bleeding_rate[account_id].crits or 0
                    
                    --if is_critical_strike then
                    --	self._bleeding_rate[account_id].crits = self._bleeding_rate[account_id].crits + 1
                    --end
                    
                    --self._bleeding_rate[account_id].cr = self._bleeding_rate[account_id].crits / self._bleeding_rate[account_id].hits * 100
                    --mod:replace_key_to_edit("bleeding_cr", account_id, self._bleeding_rate[account_id].cr)

                    if mod:get("show_dot_row_bleeding") then
                        scoreboard:update_stat("total_bleeding_damage", account_id, actual_damage)
                        if attack_result == "died" then
                            scoreboard:update_stat("total_bleeding_kills", account_id, 1)
                        end
                    elseif mod:get("show_dot_row_dot_consolidate_disabled") then
                        scoreboard:update_stat("total_dot_consolidated_disabled_damage", account_id, actual_damage)
                        if attack_result == "died" then
                            scoreboard:update_stat("total_dot_consolidated_disabled_kills", account_id, 1)
                        end
                    end
                -- ------
                --	Burning
                -- ------
                elseif mod_burning_damage_profiles[damage_profile.name] then
                    -- self._burning_rate = (self._burning_rate or {})
                    -- self._burning_rate[account_id] = (self._burning_rate[account_id] or {})
                    -- self._burning_rate[account_id].hits = (self._burning_rate[account_id].hits or 0) + 1
                    -- self._burning_rate[account_id].crits = (self._burning_rate[account_id].crits or 0)
                    
                    --if is_critical_strike then
                    --	self._burning_rate[account_id].crits = self._burning_rate[account_id].crits + 1
                    --end
                    
                    --self._burning_rate[account_id].cr = self._burning_rate[account_id].crits / self._burning_rate[account_id].hits * 100
                    
                    --mod:replace_key_to_edit("burning_cr", account_id, self._burning_rate[account_id].cr)
                    
                    if mod:get("show_dot_row_burning") then
                        scoreboard:update_stat("total_burning_damage", account_id, actual_damage)
                        if attack_result == "died" then
                            scoreboard:update_stat("total_burning_kills", account_id, 1)
                        end
                    elseif mod:get("show_dot_row_dot_consolidate_disabled") then
                        scoreboard:update_stat("total_dot_consolidated_disabled_damage", account_id, actual_damage)
                        if attack_result == "died" then
                            scoreboard:update_stat("total_dot_consolidated_disabled_kills", account_id, 1)
                        end
                    end
                -- ------
                --	Electrocution
                -- ------
                elseif mod_electrocution_damage_profiles[damage_profile.name] then
                    -- self._electrocution_rate = (self._electrocution_rate or {})
                    -- self._electrocution_rate[account_id] = (self._electrocution_rate[account_id] or {})
                    -- self._electrocution_rate[account_id].hits = (self._electrocution_rate[account_id].hits or 0) + 1
                    -- self._electrocution_rate[account_id].crits = (self._electrocution_rate[account_id].crits or 0)
                    
                    --if is_critical_strike then
                    --	self._electrocution_rate[account_id].crits = self._electrocution_rate[account_id].crits + 1
                    --end
                    
                    --self._electrocution_rate[account_id].cr = self._electrocution_rate[account_id].crits / self._electrocution_rate[account_id].hits * 100
                    
                    --mod:replace_key_to_edit("electrocution_cr", account_id, self._electrocution_rate[account_id].cr)

                    if mod:get("show_dot_row_electrocution") then
                        scoreboard:update_stat("total_electrocution_damage", account_id, actual_damage)
                        if attack_result == "died" then
                            scoreboard:update_stat("total_electrocution_kills", account_id, 1)
                        end
                    elseif mod:get("show_dot_row_dot_consolidate_disabled") then
                        scoreboard:update_stat("total_dot_consolidated_disabled_damage", account_id, actual_damage)
                        if attack_result == "died" then
                            scoreboard:update_stat("total_dot_consolidated_disabled_kills", account_id, 1)
                        end
                    end
                -- ------
                --	Warp
                -- ------
                elseif mod_warpfire_damage_profiles[damage_profile.name] then
                    -- self._warpfire_rate = (self._warpfire_rate or {})
                    -- self._warpfire_rate[account_id] = (self._warpfire_rate[account_id] or {})
                    -- self._warpfire_rate[account_id].hits = (self._warpfire_rate[account_id].hits or 0) + 1
                    -- self._warpfire_rate[account_id].crits = (self._warpfire_rate[account_id].crits or 0)
                    
                    --if is_critical_strike then
                    --	self._warpfire_rate[account_id].crits = self._warpfire_rate[account_id].crits + 1
                    --end
                    
                    --self._warpfire_rate[account_id].cr = self._warpfire_rate[account_id].crits / self._warpfire_rate[account_id].hits * 100
                    
                    --mod:replace_key_to_edit("warpfire_cr", account_id, self._warpfire_rate[account_id].cr)
                    
                    if mod:get("show_dot_row_warpfire") then
                        scoreboard:update_stat("total_warpfire_damage", account_id, actual_damage)
                        if attack_result == "died" then
                            scoreboard:update_stat("total_warpfire_kills", account_id, 1)
                        end
                    elseif mod:get("show_dot_row_dot_consolidate_disabled") then
                        scoreboard:update_stat("total_dot_consolidated_disabled_damage", account_id, actual_damage)
                        if attack_result == "died" then
                            scoreboard:update_stat("total_dot_consolidated_disabled_kills", account_id, 1)
                        end
                    end
                -- ------
                --	Toxin
                -- ------
                elseif mod_toxin_damage_profiles[damage_profile.name] then
                    -- self._toxin_rate = self._toxin_rate or {}
                    -- self._toxin_rate[account_id] = self._toxin_rate[account_id] or {}
                    -- self._toxin_rate[account_id].hits = self._toxin_rate[account_id].hits or 0
                    -- self._toxin_rate[account_id].hits = self._toxin_rate[account_id].hits + 1
                    -- self._toxin_rate[account_id].crits = self._toxin_rate[account_id].crits or 0
                    
                    --if is_critical_strike then
                    --	self._toxin_rate[account_id].crits = self._toxin_rate[account_id].crits + 1
                    --end
                    
                    --self._toxin_rate[account_id].cr = self._toxin_rate[account_id].crits / self._toxin_rate[account_id].hits * 100
                    
                    --mod:replace_key_to_edit("toxin_cr", account_id, self._toxin_rate[account_id].cr)
                    
                    if mod:get("show_dot_row_toxin") then
                        scoreboard:update_stat("total_toxin_damage", account_id, actual_damage)
                        if attack_result == "died" then
                            scoreboard:update_stat("total_toxin_kills", account_id, 1)
                        end
                    elseif mod:get("show_dot_row_dot_consolidate_disabled") then
                        scoreboard:update_stat("total_dot_consolidated_disabled_damage", account_id, actual_damage)
                        if attack_result == "died" then
                            scoreboard:update_stat("total_dot_consolidated_disabled_kills", account_id, 1)
                        end
                    end
                -- ------
                --	Holy/Sanctification
                -- ------
                elseif mod_holy_damage_profiles[damage_profile.name] then
                    --self._holy_rate = self._holy_rate or {}
                    --self._holy_rate[account_id] = self._holy_rate[account_id] or {}
                    --self._holy_rate[account_id].hits = self._holy_rate[account_id].hits or 0
                    --self._holy_rate[account_id].hits = self._holy_rate[account_id].hits + 1
                    --self._holy_rate[account_id].crits = self._holy_rate[account_id].crits or 0
                    
                    --if is_critical_strike then
                    --	self._holy_rate[account_id].crits = self._holy_rate[account_id].crits + 1
                    --end
                    
                    --self._holy_rate[account_id].cr = self._holy_rate[account_id].crits / self._holy_rate[account_id].hits * 100
                    
                    --mod:replace_key_to_edit("holy_cr", account_id, self._holy_rate[account_id].cr)
                    
                    if mod:get("show_dot_row_holy") then
                        scoreboard:update_stat("total_holy_damage", account_id, actual_damage)
                        if attack_result == "died" then
                            scoreboard:update_stat("total_holy_kills", account_id, 1)
                        end
                    elseif mod:get("show_dot_row_dot_consolidate_disabled") then
                        scoreboard:update_stat("total_dot_consolidated_disabled_damage", account_id, actual_damage)
                        if attack_result == "died" then
                            scoreboard:update_stat("total_dot_consolidated_disabled_kills", account_id, 1)
                        end
                    end
                -- ------------
                -- 	Environmental
                -- ------------
                elseif mod_environmental_damage_profiles[damage_profile.name] then
                    self._environmental_rate = (self._environmental_rate or {})
                    self._environmental_rate[account_id] = (self._environmental_rate[account_id] or {})
                    self._environmental_rate[account_id].hits = (self._environmental_rate[account_id].hits or 0) + 1
                    self._environmental_rate[account_id].crits = (self._environmental_rate[account_id].crits or 0)
                    
                    scoreboard:update_stat("total_environmental_damage", account_id, actual_damage)
                    --if is_critical_strike then
                    --	self._environmental_rate[account_id].crits = self._environmental_rate[account_id].crits + 1
                    --end
                    if attack_result == "died" then
                        scoreboard:update_stat("total_environmental_kills", account_id, 1)
                    end
                    
                    --self._environmental_rate[account_id].cr = self._environmental_rate[account_id].crits / self._environmental_rate[account_id].hits * 100
                    
                    --mod:replace_key_to_edit("environmental_cr", account_id, self._environmental_rate[account_id].cr)
                -- ------------
                -- 	Error Catching
                -- ------------
                else
                    --Print damage profile and attack type of out of scope attacks
                    echo_or_info_message_based_on_debug("Player: "..player:name()..", Damage profile: " .. damage_profile.name .. ", attack type: " .. tostring(attack_type)..", damage: "..actual_damage)
                end	

                -- ------------------------
                -- Categorizing which enemy was damaged
                -- ------------------------
                if mod_melee_lessers[breed_or_nil.name] then
                    scoreboard:update_stat("total_lesser_damage", account_id, actual_damage)
                    scoreboard:update_stat("melee_lesser_damage", account_id, actual_damage)
                    if attack_result == "died" then
                        scoreboard:update_stat("total_lesser_kills", account_id, 1)
                        scoreboard:update_stat("melee_lesser_kills", account_id, 1)
                    end
                elseif mod_ranged_lessers[breed_or_nil.name] then
                    scoreboard:update_stat("total_lesser_damage", account_id, actual_damage)
                    scoreboard:update_stat("ranged_lesser_damage", account_id, actual_damage)
                    if attack_result == "died" then
                        scoreboard:update_stat("total_lesser_kills", account_id, 1)
                        scoreboard:update_stat("ranged_lesser_kills", account_id, 1)
                    end
                elseif mod_melee_elites[breed_or_nil.name] then
                    scoreboard:update_stat("total_elite_damage", account_id, actual_damage)
                    scoreboard:update_stat("melee_elite_damage", account_id, actual_damage)
                    if attack_result == "died" then
                        scoreboard:update_stat("total_elite_kills", account_id, 1)
                        scoreboard:update_stat("melee_elite_kills", account_id, 1)
                    end
                elseif mod_ranged_elites[breed_or_nil.name] then
                    scoreboard:update_stat("total_elite_damage", account_id, actual_damage)
                    scoreboard:update_stat("ranged_elite_damage", account_id, actual_damage)
                    if attack_result == "died" then
                        scoreboard:update_stat("total_elite_kills", account_id, 1)
                        scoreboard:update_stat("ranged_elite_kills", account_id, 1)
                    end
                elseif mod_specials[breed_or_nil.name] then
                    scoreboard:update_stat("total_special_damage", account_id, actual_damage)
                    scoreboard:update_stat("damage_special_damage", account_id, actual_damage)
                    if attack_result == "died" then
                        scoreboard:update_stat("total_special_kills", account_id, 1)
                        scoreboard:update_stat("damage_special_kills", account_id, 1)
                    end
                elseif mod_disablers[breed_or_nil.name] then
                    scoreboard:update_stat("total_special_damage", account_id, actual_damage)
                    scoreboard:update_stat("disabler_special_damage", account_id, actual_damage)
                    if attack_result == "died" then
                        scoreboard:update_stat("total_special_kills", account_id, 1)
                        scoreboard:update_stat("disabler_special_kills", account_id, 1)
                    end
                elseif mod_bosses[breed_or_nil.name] then
                    scoreboard:update_stat("total_boss_damage", account_id, actual_damage)
                    scoreboard:update_stat("boss_damage", account_id, actual_damage)
                    if attack_result == "died" then
                        scoreboard:update_stat("total_boss_kills", account_id, 1)
                        scoreboard:update_stat("boss_kills", account_id, 1)
                    end
                -- ------------
                -- 	Error Catching
                -- ------------
                elseif mod_skip[breed_or_nil.name] then
                    -- do nothing
                    -- this is so ugly but idc :D
                else
                    -- Prints name of out of scope enemies
                    echo_or_info_message_based_on_debug("Breed: "..tostring(breed_or_nil.name))
                end
            elseif target_is_player then
                scoreboard:update_stat("friendly_damage", account_id, damage)
            end
        end
        
        -- Friendly fire typically has 0 damage done
        if attack_result == "friendly_fire" then
            -- Note: I had one singular instance where I crashed from trying to index target_is_player when it was nil,
            -- so I added a check for that, even though it only happened once. Better safe than sorry, eh? -Vatinas
            local target_account_id = target_is_player and (target_is_player:account_id() or target_is_player:name())
            if target_account_id then
                scoreboard:update_stat("friendly_shots_blocked", target_account_id, 1)
            end
        end
    --[[
    else
        if damage > 0 then
            local unit_data_extension = ScriptUnit.has_extension(attacked_unit, "unit_data_system")
            local breed_or_nil = unit_data_extension and unit_data_extension:breed()
            local target_is_minion = breed_or_nil and Breed.is_minion(breed_or_nil)

            -- Updates stats depending on what the target type
            -- 	Minion is effectively enemies, since friendly minions can't get damaged by you
            --  Player is player
            if target_is_minion then
                mod:echo("Attack is not from player. Damage_profile: "..tostring(damage_profile))
                if type(damage_profile) == "table" then table.dump(damage_profile, ">>>> damge_profile", 5) end
                if type(attacking_unit) == "table" then
                    table.dump(attacking_unit, ">>>> Attacking unit: ", 5)
                else 
                    mod:echo("Attacking Unit type: "..type(attacking_unit).."; Value: "..tostring(attacking_unit))
                end
                if type(attack_type) == "table" then
                    table.dump(attack_type, ">>>> attack_type: ", 5)
                else 
                    mod:echo("attack_type type: "..type(attack_type).."; Value: "..tostring(attack_type))
                end
                if type(attack_type) == "table" then
                    table.dump(attack_type, ">>>> attack_type: ", 5)
                else 
                    mod:echo("attack_type type: "..type(attack_type).."; Value: "..tostring(attack_type))
                end
            end
        end
    ]]
    end
    return func(self, damage_profile, attacked_unit, attacking_unit, attack_direction, hit_world_position, hit_weakspot, damage, attack_result, attack_type, damage_efficiency, is_critical_strike, ...)
end)