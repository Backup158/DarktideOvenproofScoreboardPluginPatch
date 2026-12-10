local mod = get_mod("ovenproof_scoreboard_plugin")

-- ########################
-- REQUIRES
-- ########################
--local PlayerUnitStatus = mod:original_require("scripts/utilities/attack/player_unit_status")
local InteractionSettings = mod:original_require("scripts/settings/interaction/interaction_settings")
local interaction_results = InteractionSettings.results
local TextUtilities = mod:original_require("scripts/utilities/ui/text")
--local Breed = require("scripts/utilities/breed")
--local SmallClipPickup = require("scripts/settings/pickup/pickups/consumable/small_clip_pickup")
--local LargeClipPickup = require("scripts/settings/pickup/pickups/consumable/large_clip_pickup")

-- Module to change visibilities of rows in scoreboard
mod:io_dofile("ovenproof_scoreboard_plugin/scripts/mods/ovenproof_scoreboard_plugin/helper_functions/update_scoreboard_row_visibilities")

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

-- TODO what about color text?
-- local mod_localize = mod:localize() -- @Backup158: Yeah so this just crashes

-- #######
-- Mod Locals
-- #######
local debug_messages_enabled
mod.separate_companion_damage = {}
local track_blitz_damage
local track_blitz_wr
local track_blitz_cr
local explosions_affect_ranged_hitrate
local explosions_affect_melee_hitrate
local grenade_messages
local ammo_messages
local expeditions_currency_pickups
local expeditions_loot_pickups
-- Show DOT. Pasting like this since putting in a table negates the point of this performance optimization
local show_dot_row_bleeding
local show_dot_row_burning
local show_dot_row_electrocution
local show_dot_row_warpfire
local show_dot_row_toxin
local show_dot_row_holy
local show_dot_row_dot_consolidate_disabled
--[[
local categorizable_damage_types = { 
	--melee = mod:get("categorize_total_melee"), 
	--ranged = mod:get("categorize_total_ranged"), 
	--blitz = mod:get("categorize_total_blitz"), 
	--companion = mod:get("categorize_total_companion"), 
	melee = "offense_tier_1",
	ranged = "offense_tier_1",
	blitz = "offense_tier_1",
	companion = "offense_tier_1",
}
]]

local in_match = false
local is_playing_havoc = false
mod.is_playing_expeditions = false
local scoreboard
-- ammo pickup given as a percentage, such as 0.85
-- @backup158: when not global, it had issues being the correct values when changed by havoc
mod.ammunition_pickup_modifier = 1

-- ########################
-- Data
-- ########################
mod:io_dofile("ovenproof_scoreboard_plugin/scripts/mods/ovenproof_scoreboard_plugin/scoreboard_rows")
mod:io_dofile("ovenproof_scoreboard_plugin/scripts/mods/ovenproof_scoreboard_plugin/data_tables")


-- local mod_forge_material = mod.forge_material
local mod_ammunition = mod.ammunition
local mod_ammunition_percentage = mod.ammunition_percentage
local mod_expeditions_currency = mod.expeditions_currency
local mod_expeditions_loot = mod.expeditions_loot

-- Setup tables for tracking later
-- 		to count ammo wasted
local tracked_current_ammo_for_players = {}
-- 		to see who's interacting
-- local tracked_interaction_units_for_players = {}
--		to see who's disabled (and for when they get freed)

-- ########################
-- Helper Functions
-- ########################
local echo_or_info_message_based_on_debug = mod.echo_or_info_message_based_on_debug



-- ############
-- Manage Blank Rows
-- ############
mod.manage_blank_rows = function()
	if in_match then
		local row = scoreboard:get_scoreboard_row("blank_1")
		local players = Managers.player:players() or {}

		if row and players then
			if row["data"] then
				for _, player in pairs (players) do
					local account_id = player:account_id() or player:name()
					if account_id then
						row["data"][account_id] = row["data"][account_id] or {}
						if not row["data"][account_id]["text"] then
							mod:set_blank_rows(account_id)
						end
					end
				end
			end
		end
	end
end

-- ############
-- Set All Blank Rows
-- ############
mod.set_blank_rows = function (self, account_id)
	-- for i in range (1, 13), increment of 1
	for i = 1,13,1 do
		mod:replace_key_to_edit("blank_"..i, account_id, "\u{200A}")
	end
	mod:replace_key_to_edit("highest_single_hit", account_id, "\u{200A}0\u{200A}")
	mod:replace_key_to_edit("damage_done_taken_ratio", account_id, "\u{200A}0\u{200A}")
end

local setting_is_enabled_and_check_if_havoc_only = mod.setting_is_enabled_and_check_if_havoc_only

-- ############
-- Calculate Damage Done/Taken Ratio
-- ############
mod.calculate_damage_done_taken_ratio = function(self, account_id)
	local new_total_damage_done, new_total_damage_taken

	-- mod:info("Updating damage done/taken ratio")
	local taken_row = scoreboard:get_scoreboard_row("total_damage_taken")
	if taken_row and taken_row.data and taken_row.data[account_id] then
		new_total_damage_taken = taken_row.data[account_id].value
	end
	local done_row = scoreboard:get_scoreboard_row("total_damage")
	if done_row and done_row.data and done_row.data[account_id] then
		new_total_damage_done = done_row.data[account_id].value
	end

	if new_total_damage_done and new_total_damage_taken then
		-- mod:info("Confirmed: Updating damage done/taken ratio")
		new_total_damage_done = tonumber(new_total_damage_done)
		new_total_damage_taken = tonumber(new_total_damage_taken)
		if new_total_damage_taken == 0 then
			-- mod:info(">> no damage taken yet")
			-- Private Char Map: Fire icon. U+E020
			mod:replace_row_text_and_value("damage_done_taken_ratio", account_id, "")
		else
			local new_ratio = new_total_damage_done / new_total_damage_taken
			-- Convert to string, then Format string to truncate decimal points
			local new_ratio_string = string_format("%.3f", tostring(new_ratio))
			-- mod:echo(">> New ratio: "..new_ratio_string.." - "..account_id)
			mod:replace_row_text_and_value("damage_done_taken_ratio", account_id, new_ratio_string)
		end
	end

end

-- ########################
-- Executions on Game States
-- ########################

-- Manage blank rows on update
--	@Backup158: WAIT WHAT THE FUCK THIS RUNS ON EVERY SINGLE GAME TICK???
function mod.update(main_dt)
	mod:manage_blank_rows()
end

local function set_locals_for_settings()
	debug_messages_enabled = mod:get("enable_debug_messages")
	explosions_affect_ranged_hitrate = mod:get("explosions_affect_ranged_hitrate")
	explosions_affect_melee_hitrate = mod:get("explosions_affect_melee_hitrate")
	track_blitz_damage = mod:get("track_blitz_damage")
	track_blitz_wr = mod:get("track_blitz_wr")
	track_blitz_cr = mod:get("track_blitz_cr")
	mod.separate_companion_damage.base = mod:get("separate_companion_damage")
	mod.separate_companion_damage.kills = "total_"..mod.separate_companion_damage.base.."_kills"
	mod.separate_companion_damage.damage = "total_"..mod.separate_companion_damage.base.."_damage"
	grenade_messages = mod:get("grenade_messages")
	ammo_messages = mod:get("ammo_messages")

	mod.show_dot_row_bleeding = mod:get("show_dot_row_bleeding")
	mod.show_dot_row_burning = mod:get("show_dot_row_burning")
	mod.show_dot_row_electrocution = mod:get("show_dot_row_electrocution")
	mod.show_dot_row_warpfire = mod:get("show_dot_row_warpfire")
	mod.show_dot_row_toxin = mod:get("show_dot_row_toxin")
	mod.show_dot_row_holy = mod:get("show_dot_row_holy")
	mod.show_dot_row_dot_consolidate_disabled = mod:get("show_dot_row_dot_consolidate_disabled")

	-- Error check for companion damage row
	if mod:get("enable_companion_blitz_warning")
	and (mod.separate_companion_damage.base == "blitz")
	and not track_blitz_damage
	then
		mod:warning(mod:localize("warning_companion_blitz"))
	end
end

-- ############
-- Check Setting Changes
-- ############
function mod.on_setting_changed(setting_id)
	set_locals_for_settings()
	--[[
	-- Scoreboard can't be disabled mid-game
	scoreboard = get_mod("scoreboard")
	if not scoreboard then
		mod:error(mod:localize("error_scoreboard_missing"))
		return
	end
	]]
	-- @Backup158: Ugly manual check for data tables.
	if setting_id == "exploration_player_loot_value" then
		mod.expeditions_loot["loc_expeditions_pickup_loot_player_drop"]["amount"] = mod:get(setting_id)
		-- Refresh cache
		mod_expeditions_loot = mod.expeditions_loot
	end
end

-- ############
-- ** Mod Startup **
-- ############
function mod.on_all_mods_loaded()
	scoreboard = get_mod("scoreboard")
	if not scoreboard then
		mod:error(mod:localize("error_scoreboard_missing"))
		return
	end

	set_locals_for_settings()

	-- ################################################
	-- HOOKS
	-- ################################################
	--[[
	-- ############
	-- Calculate Ratio
	--	Needs to be done:
	--		mid game when opening tactical overlay
	--		at least once before the post match view
	-- ############
	-- ######
	-- When opening tactical overlay
	-- 	Runs on opening and every tick while it's open
	-- ######
	mod:hook(CLASS.HudElementTacticalOverlay, "_draw_widgets", function(func, self, dt, t, input_service, ui_renderer, render_settings, ...)
		mod:add_damage_done_taken_ratio()
		--mod:echo("IF YOU SEE THIS YELL AT ME: tactical overlay widgets")
		func(self, dt, t, input_service, ui_renderer, render_settings, ...)
		-- base mod hooks onto this first, but executes after the original function
	end)
	-- ######
	-- Before game end
	-- ######
	mod:hook(CLASS.EndView, "on_enter", function(func, self)
		mod:add_damage_done_taken_ratio()
		--mod:echo("IF YOU SEE THIS YELL AT ME: entering end view")
		func(self)
		-- base mod hooks onto this first, but executes after the original function
	end)
	]]

	-- ############
	-- Interactions Started?
	-- ############
	mod:hook(CLASS.InteracteeExtension, "started", function(func, self, interactor_unit, ...)
		-- @Backup158: Wait I never see this get used?
		-- tracked_interaction_units_for_players[self._unit] = interactor_unit

		-- Ammunition
		local unit_data_extension = ScriptUnit.extension(interactor_unit, "unit_data_system")
		local wieldable_component = unit_data_extension:read_component("slot_secondary")
		tracked_current_ammo_for_players[interactor_unit] = wieldable_component.current_ammunition_reserve

		return func(self, interactor_unit, ...)
	end)

	-- ############
	-- Exploration: Equipment Use and Pickups
	--	Track materials picked up, health stations used, and ammo picked up
	--	Interactions stopped
	-- ############
	mod:hook(CLASS.InteracteeExtension, "stopped", function(func, self, result, ...)
		if result == interaction_results.success then
			local interaction_type = self:interaction_type() or ""
			local unit = self._interactor_unit
			if unit then
				local player = Managers.player:player_by_unit(unit)
				local profile = player:profile()
				if player then
					local account_id = player:account_id() or player:name()
					local color = Color.citadel_casandora_yellow(255, true)
					if interaction_type == "forge_material" then
						scoreboard:update_stat("total_material_pickups", account_id, 1)
					elseif interaction_type == "health_station" then
						scoreboard:update_stat("total_health_stations", account_id, 1)
					elseif interaction_type == "grenade" then
						scoreboard:update_stat("ammo_grenades", account_id, 1)
						if grenade_messages then
							local text = TextUtilities.apply_color_to_text(mod:localize("message_grenades_text"), color)
							local message = mod:localize("message_grenades_body", text)
							Managers.event:trigger("event_combat_feed_kill", unit, message)
						end
					elseif interaction_type == "ammunition" then
						local ammo = mod_ammunition[self._override_contexts.ammunition.description]

						-- Expedition purchasables
						--	rockets and stuff that we buy with Salvage
						--  These get specifically counted as "ammunition" interactions instead of crate pickups I guess
						--  So this check is to avoid unnecessarily calculating current ammo amounts
						if ammo == "expedition_pocketable" then
							-- nyaaa
						else
							-- Get components
							local unit_data_extension = ScriptUnit.extension(unit, "unit_data_system")
							local wieldable_component = unit_data_extension:read_component("slot_secondary")
							-- Get ammo numbers
							local current_ammo_clip = wieldable_component.current_ammunition_clip[1]
							local max_ammo_clip = wieldable_component.max_ammunition_clip[1]
							--[[
							if type(current_ammo_clip) == "table" then
								mod:echo("uwu current_ammo_clip is a table")
								table.dump(current_ammo_clip, "uwu current_ammo_clip", 20)
							else
								mod:echo("uwu current_ammo_clip: "..tostring(current_ammo_clip))
							end
							if type(max_ammo_clip) == "table" then
								mod:echo("uwu max ammo clip is a table")
								table.dump(max_ammo_clip, "uwu MAX AMMO CLIP", 20)
							else
								mod:echo("uwu max ammo clip: "..tostring(max_ammo_clip))
							end
							]]
							local current_ammo_reserve = tracked_current_ammo_for_players[unit]
							local max_ammo_reserve = wieldable_component.max_ammunition_reserve
							-- Calculate relevant ammo values relative to the "combined" ammo reserve, i.e. base reserve + clip
							local current_ammo_combined = current_ammo_clip + current_ammo_reserve
							local max_ammo_combined = max_ammo_clip + max_ammo_reserve
							local ammo_missing = max_ammo_combined - current_ammo_combined
							
							-- Base pickup rate (decimal). Defaults to crate as a failsafe
							local base_pickup_from_source = mod.ammunition_percentage[ammo] or 1
							-- Calculating amount picked up
							--		Ammo pickups are rounded up by the game
							-- 		mod.mmunition_pickup_modifier to account for Havoc modifiers. set by state change check
							local pickup = math_ceil(base_pickup_from_source * mod.ammunition_pickup_modifier * max_ammo_reserve)

							local wasted = math_max(pickup - ammo_missing, 0)
							local pickup_pct = 100 * (pickup / max_ammo_combined)
							local wasted_pct = 100 * (wasted / max_ammo_reserve)
							
							-- Small boxes and Big bags
							if ammo == "small_clip" or ammo == "large_clip" then
								scoreboard:update_stat("ammo_percent", account_id, pickup_pct)
								scoreboard:update_stat("ammo_wasted_percent", account_id, wasted_pct)
								if ammo_messages then
									local pickup_text = TextUtilities.apply_color_to_text(mod:localize("message_"..ammo), color)
									local displayed_waste = math_max(1, math_round(wasted_pct))
									local wasted_text = TextUtilities.apply_color_to_text(tostring(displayed_waste).."%", color)
									local message = ""
									if wasted == 0 then
										message = mod:localize("message_ammo_no_waste", pickup_text)
									else
										message = mod:localize("message_ammo_waste", pickup_text, wasted_text)
									end
									Managers.event:trigger("event_combat_feed_kill", unit, message)
								end
							-- Deployabla Ammo Crates
							elseif ammo == "crate" then
								-- Amount of Ammo Crate uses
								scoreboard:update_stat("ammo_crates", account_id, 1)
								-- Adding to total percentage of ammo
								local count_crates_to_total_ammo = setting_is_enabled_and_check_if_havoc_only("track_ammo_crate_in_percentage", is_playing_havoc)
								if count_crates_to_total_ammo then
									scoreboard:update_stat("ammo_percent", account_id, pickup_pct)
								end
								if ammo_messages then
									-- Text formatting
									-- 		Formatting for percentage of ammo picked up
									local text_ammo_taken = TextUtilities.apply_color_to_text(tostring(math_round(pickup_pct)).."%", color)
									-- 		Formatting for Ammo Crate name
									local text_crate = TextUtilities.apply_color_to_text(mod:localize("message_ammo_crate_text"), color)
									local message = ""
									-- Only prints waste message if that's enabled, and if there was actually waste found
									local count_waste_for_crates = setting_is_enabled_and_check_if_havoc_only("track_ammo_crate_waste", is_playing_havoc)
									if count_waste_for_crates and (not (wasted == 0)) then
										local displayed_waste = math_max(1, math_round(wasted_pct))
										local wasted_text = TextUtilities.apply_color_to_text(tostring(displayed_waste).."%", color)
										message = mod:localize("message_ammo_crate_waste", text_ammo_taken, text_crate, wasted_text)
									else
										message = mod:localize("message_ammo_crate", text_ammo_taken, text_crate)
									end
									-- Puts message into combat feed
									Managers.event:trigger("event_combat_feed_kill", unit, message)
								end
							else
								local uncategorized_ammo_pickup_message = "Uncategorized ammo pickup! It is: "..tostring(ammo.."\nName: "..tostring(self._override_contexts.ammunition.description))
								echo_or_info_message_based_on_debug(uncategorized_ammo_pickup_message)
							end -- Close If chain: ammo identification
						end -- Close If: ammo is expedition pocketable
					-- Expeditions Salvage
					elseif interaction_type == "expeditions_currency" then
						-- @Backup158: Hey, it's the magic numbers I've been taught to not use!
						-- This was a lazy way to allow a dropdown without checking string values, or creating tables all willy nilly
						if mod:get("exploration_track_currency") > 0 then
							local currency_description = self._override_contexts.expeditions_currency.description
							local currency_table = mod_expeditions_currency[currency_description]
							local currency_amount = 0
							if currency_table then 
								currency_amount = currency_table.amount or 0
							end

							scoreboard:update_stat("total_expeditions_currency_pickups", account_id, currency_amount)
							if mod:get("exploration_track_currency") == 2 then
								-- This will be inaccurate if you toggle it midgame, but if you do that then uh... go fuck yourself
								scoreboard:update_stat("total_material_pickups", account_id, 1)
							end
						end
					-- Expeditions Tech-Remnants
					elseif interaction_type == "expeditions_loot" then
						if mod:get("exploration_track_loot") > 0 then
							local loot_description = self._override_contexts.expeditions_loot.description
							-- if loot_description == "loc_expeditions_pickup_loot_player_drop" then mod:echo("meow. player drop pickup! :3c") end
							local loot_table = mod_expeditions_loot[loot_description]
							local loot_amount = 0
							if loot_table then
								loot_amount = loot_table.amount or 0
							else
								echo_or_info_message_based_on_debug("Picked up: "..loot_description)
							end

							scoreboard:update_stat("total_expeditions_loot_pickups", account_id, loot_amount)
							if mod:get("exploration_track_loot") == 2 then
								scoreboard:update_stat("total_material_pickups", account_id, 1)
							end
						end
					else
						-- mod:echo("InteracteeExtension stopped: "..interaction_type)
					end
				end
			end
		end
		return func(self, result, ...)
	end)

	mod:io_dofile("ovenproof_scoreboard_plugin/scripts/mods/ovenproof_scoreboard_plugin/hooks/defense")

	mod:io_dofile("ovenproof_scoreboard_plugin/scripts/mods/ovenproof_scoreboard_plugin/hooks/offense_and_damage")
end

-- ############
-- Check Game State Changes
-- 	Entering a match
-- ############
function mod.on_game_state_changed(status, state_name)
	-- @Backup158: think this means "entering gameplay" from "hub"
	if state_name == "GameplayStateRun" and status == "enter" and Managers.state.mission:mission().name ~= "hub_ship" then
		in_match = true

		-- Check if match is Havoc
		-- Needed to set the ammunition pickup modifier
		-- 1. In a normal match, it is 1
		-- 2. In a Havoc match...
		--		When there's an actual modifier, it's an actual value [0.85, 0.4]
		-- 		At lower ranks, the modifier is 1 but it's not actually written as the modifier value
		local havoc_extension = Managers.state.game_mode:game_mode():extension("havoc")
		-- is_playing_havoc = Managers.state.difficulty:get_parsed_havoc_data() -- No longer works
		if havoc_extension then
			is_playing_havoc = true
			-- Fallback for low ranks
			mod.ammunition_pickup_modifier = havoc_extension:get_modifier_value("ammo_pickup_modifier") or 1
			mod:info("Havoc ammo modifier: "..tostring(mod.ammunition_pickup_modifier))
		else
			mod.ammunition_pickup_modifier = 1 
		end
		
		-- local expeditions_extension = Managers.state.game_mode:game_mode():extension("expedition") -- does not work
		-- local Expedition = class("Expedition") -- happens every time
		-- @Backup158: It seems this game mode check doesn't work for Havoc, since the game code still uses the old way (shown above)
		local game_mode_name = Managers.state.game_mode:game_mode_name()
		if game_mode_name == "expedition" then
			-- mod:echo("playing EXPEDITIONS!")
			mod.is_playing_expeditions = true
		else
			mod.is_playing_expeditions = false
		end
	else
		in_match = false
		is_playing_havoc = false
		mod.is_playing_expeditions = false
	end

	mod.update_all_scoreboard_row_visibilities()
end

