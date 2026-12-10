local mod = get_mod("ovenproof_scoreboard_plugin")
local scoreboard = get_mod("scoreboard")

-- ########################
-- REQUIRES
-- ########################
-- #######
-- Optimizations for globals
-- #######
local table = table
local table_array_contains = table.array_contains

local math_max = math.max

-- ########################
-- HELPER FUNCTIONS
-- ########################
-- ############
-- Replace entire value in scoreboard, but not text
-- ############
mod.replace_key_to_edit = function(self, row_name, account_id, value)
	local row = scoreboard:get_scoreboard_row(row_name)
	-- mod:info("Replace key to edit: "..row_name)
	if row then
		-- local validation = row.validation
		if tonumber(value) then
			-- mod:info(">> Value is number: "..value)
			local value = value and math_max(0, value) or 0
			-- mod:info(">> Updated value: "..tostring(value))
			row.data = row.data or {}
			row.data[account_id] = row.data[account_id] or {}			
			row.data[account_id].value = value
			row.data[account_id].score = value
			row.data[account_id].text = nil
		else
			-- mod:info(">> Value is not number: "..tostring(value))
			row.data = row.data or {}
			row.data[account_id] = row.data[account_id] or {}
			row.data[account_id].text = value
			row.data[account_id].value = 0
			row.data[account_id].score = 0
		end
	end
end

-- ############
-- Replace entire value and text in scoreboard
-- ############
mod.replace_row_text_and_value = function(self, row_name, account_id, value)
	local row = scoreboard:get_scoreboard_row(row_name)
	if row then
		-- local validation = row.validation
		local value_as_number = tonumber(value)
		if value_as_number then
			local value = value and math_max(0, value) or 0
			row.data = row.data or {}
			row.data[account_id] = row.data[account_id] or {}			
			row.data[account_id].value = value_as_number
			row.data[account_id].score = value_as_number
			row.data[account_id].text = value
		else
			row.data = row.data or {}
			row.data[account_id] = row.data[account_id] or {}
			row.data[account_id].text = value
			row.data[account_id].value = 0
			row.data[account_id].score = 0
		end
	end
end

-- ############
-- Force replacement of text value in scoreboard
-- ############
mod.replace_row_text = function(self, row_name, account_id, value)
	local row = scoreboard:get_scoreboard_row(row_name)
	if row then
		row.data = row.data or {}
		row.data[account_id] = row.data[account_id] or {}
		row.data[account_id].text = value
		--row.data[account_id].value = value
		--row.data[account_id].score = value
	end
end

-- ############
-- Get a row value from scoreboard
-- ############
mod.get_key_to_edit = function(self, row_name, account_id)
	local row = scoreboard:get_scoreboard_row(row_name)
	return row.data[account_id] and row.data[account_id].score or 0
end

-- ############
-- Updating values in the Scoreboard Rows
-- DESCRIPTION: Goes through rows registered by the scoreboard mod, then modifies a certain value
-- ############
local function replace_registered_scoreboard_value(row_name, key_to_edit, function_to_use, other_parameters)
	if not scoreboard then
		mod:error("Scoreboard missing. Attempted to change row: "..row_name)
		return
	end

	-- @backup158: ok anyone reading this is about to be horrified
	-- like why tf am i doing this O(N) when I could use a key access for constant time
	-- 	scoreboard only runs with arrays for itself and the plugins, and adds the plugins to itself
	-- 	adding a key messes up the order sorting, so my rows ended up at the bottom every time
	-- I considered making a local lookup cache, where I'd map name-index pairs
	--  Tests show that going scoreboard.registered_scoreboard_rows[3] would be nil
	-- for i = 1, #(scoreboard.registered_scoreboard_rows) do
	-- 	local row = scoreboard.registered_scoreboard_rows[i]
	-- 	if row.name == row_name then
	-- 		function_to_use(row, key_to_edit, other_parameters)
	-- 	end
	-- end

	-- Get_scoreboard_row already runs this search natively
	local row = scoreboard:get_scoreboard_row(row_name)
	function_to_use(row, key_to_edit, other_parameters)
end

local replace_row_with_value = function(row, key_to_edit, value)
	row[key_to_edit] = value
end

local replace_value_within_row_table = function(row, key_to_edit, value, replacing_value)
	for i = 1, #(row[key_to_edit]) do
		if row[key_to_edit][i] == value then 
			row[key_to_edit][i] = replacing_value or nil 
		end
	end
end

local add_value_within_row_table = function(row, key_to_edit, value)
	local table_to_edit = row[key_to_edit]
	if not table_array_contains(table_to_edit, value) then
		table_to_edit[#table_to_edit + 1] = value
	end
end

local function change_scoreboard_row_visibility(row_name, truth)
	replace_registered_scoreboard_value(row_name, "visible", replace_row_with_value, truth)
end

local function kill_damage_change_scoreboard_row_visibility(row_name, truth)
	change_scoreboard_row_visibility(row_name, truth)
	change_scoreboard_row_visibility(row_name.."_kills", truth)
	change_scoreboard_row_visibility(row_name.."_damage", truth)
end

function mod.update_all_scoreboard_row_visibilities()
	-- ------------
	-- Blitz
	-- ------------
	kill_damage_change_scoreboard_row_visibility("total_blitz", mod:get("track_blitz_damage"))
	local blitz_wr = mod:get("track_blitz_wr")
	local blitz_cr = mod:get("track_blitz_cr")
	change_scoreboard_row_visibility("blitz_wr", blitz_wr)
	change_scoreboard_row_visibility("blitz_cr", blitz_cr)
	--[[
	change_scoreboard_row_visibility("total_weakspot_rates", not blitz_wr)
	change_scoreboard_row_visibility("total_weakspot_rates_with_blitz", blitz_wr)
	change_scoreboard_row_visibility("total_critical_rates", not blitz_cr)
	change_scoreboard_row_visibility("total_critical_rates_with_blitz", blitz_cr)
	]]
	-- @backup158: TODO figure out how to change the kerning. right now the invisible column is still accounted for in terms of spacing, so it gets off center
	--		Can't just remove and readd, since that messes up the order
	if not blitz_wr then
		replace_registered_scoreboard_value("total_weakspot_rates", "text", replace_row_with_value, "row_total_weakspot_rates")
		replace_registered_scoreboard_value("total_weakspot_rates", "summary", replace_value_within_row_table, "blitz_wr")
	else
		replace_registered_scoreboard_value("total_weakspot_rates", "text", replace_row_with_value, "row_total_weakspot_rates_with_blitz")
		replace_registered_scoreboard_value("total_weakspot_rates", "summary", add_value_within_row_table, "blitz_wr")
	end
	if not blitz_cr then
		replace_registered_scoreboard_value("total_critical_rates", "text", replace_row_with_value, "row_total_critical_rates")
		replace_registered_scoreboard_value("total_critical_rates", "summary", replace_value_within_row_table, "blitz_cr")
	else
		replace_registered_scoreboard_value("total_critical_rates", "text", replace_row_with_value, "row_total_critical_rates_with_blitz")
		replace_registered_scoreboard_value("total_critical_rates", "summary", add_value_within_row_table, "blitz_cr")
	end

	-- ------------
	-- Companion
	-- ------------
	local separate_companion_damage = mod:get("separate_companion_damage")
	if separate_companion_damage == "companion" and not mod:get("separate_companion_damage_hide_regardless") then
		change_scoreboard_row_visibility("total_companion", true)
	else
		change_scoreboard_row_visibility("total_companion", false)
	end

	-- ------------
	-- Offense Grouping
	-- @backup158: This *should* be working, but it's not
	--	from dumping the tables (which causes a deadlock since it's so chunky lol), i can see the summary values changed
	--  	however, the changes do not appear in game
	--  everything is supposed to be in group_1, so not that
	--  Trying to replace directly here without mod:get, still nope
	--  Replacing with mod:get in scoreboard_rows.lua: Nope
	--  Replacing directly in scoreboard_rows.lua: NOPE???? HOW????
	-- ------------
	--[[
	for damage_type, categorization in pairs(categorizable_damage_types) do
		local new_categorization = mod:get("categorize_total_"..damage_type)
		mod:info("for "..damage_type.." from "..categorization.." to "..new_categorization)
		if not (categorization == new_categorization) then
			local total_x = "total_"..damage_type
			local total_x_kills = total_x.."_kills"
			local total_x_damage = total_x.."_damage"
			mod:echo("changing category for "..total_x)
			-- Getting the last character of the category
			--	substring -1 to do that
			--local new_group = "group_"..string_sub(new_categorization, -1)
			
			replace_registered_scoreboard_value(total_x, "setting", replace_row_with_value, new_categorization)
			replace_registered_scoreboard_value(total_x_kills, "setting", replace_row_with_value, new_categorization)
			replace_registered_scoreboard_value(total_x_damage, "setting", replace_row_with_value, new_categorization)
			--replace_registered_scoreboard_value(total_x, "group", replace_row_with_value, new_group)
			--replace_registered_scoreboard_value(total_x_kills, "group", replace_row_with_value, new_group)
			--replace_registered_scoreboard_value(total_x_damage, "group", replace_row_with_value, new_group)
			categorizable_damage_types[damage_type] = new_categorization
		end
	end]]
	--replace_registered_scoreboard_value("total_melee", "setting", replace_row_with_value, "offense_tier_3")
	--replace_registered_scoreboard_value("total_melee_damage", "setting", replace_row_with_value, "offense_tier_3")
	--replace_registered_scoreboard_value("total_melee_kills", "setting", replace_row_with_value, "offense_tier_3")

	-- ------------
	-- Modular DOT
	-- ------------
	if mod:get("show_dot_row_bleeding") then
		change_scoreboard_row_visibility("total_bleeding", true)
		change_scoreboard_row_visibility("total_bleeding_kills", true)
		change_scoreboard_row_visibility("total_bleeding_damage", true)
	else
		change_scoreboard_row_visibility("total_bleeding", false)
		change_scoreboard_row_visibility("total_bleeding_kills", false)
		change_scoreboard_row_visibility("total_bleeding_damage", false)
	end
	if mod:get("show_dot_row_burning") then
		change_scoreboard_row_visibility("total_burning", true)
		change_scoreboard_row_visibility("total_burning_kills", true)
		change_scoreboard_row_visibility("total_burning_damage", true)
	else
		change_scoreboard_row_visibility("total_burning", false)
		change_scoreboard_row_visibility("total_burning_kills", false)
		change_scoreboard_row_visibility("total_burning_damage", false)
	end
	if mod:get("show_dot_row_electrocution") then
		change_scoreboard_row_visibility("total_electrocution", true)
		change_scoreboard_row_visibility("total_electrocution_kills", true)
		change_scoreboard_row_visibility("total_electrocution_damage", true)
	else
		change_scoreboard_row_visibility("total_electrocution", false)
		change_scoreboard_row_visibility("total_electrocution_kills", false)
		change_scoreboard_row_visibility("total_electrocution_damage", false)
	end
	if mod:get("show_dot_row_warpfire") then
		change_scoreboard_row_visibility("total_warpfire", true)
		change_scoreboard_row_visibility("total_warpfire_kills", true)
		change_scoreboard_row_visibility("total_warpfire_damage", true)
	else
		change_scoreboard_row_visibility("total_warpfire", false)
		change_scoreboard_row_visibility("total_warpfire_kills", false)
		change_scoreboard_row_visibility("total_warpfire_damage", false)
	end
	if mod:get("show_dot_row_toxin") then
		change_scoreboard_row_visibility("total_toxin", true)
		change_scoreboard_row_visibility("total_toxin_kills", true)
		change_scoreboard_row_visibility("total_toxin_damage", true)
	else
		change_scoreboard_row_visibility("total_toxin", false)
		change_scoreboard_row_visibility("total_toxin_kills", false)
		change_scoreboard_row_visibility("total_toxin_damage", false)
	end
	if mod:get("show_dot_row_holy") then
		change_scoreboard_row_visibility("total_holy", true)
		change_scoreboard_row_visibility("total_holy_kills", true)
		change_scoreboard_row_visibility("total_holy_damage", true)
	else
		change_scoreboard_row_visibility("total_holy", false)
		change_scoreboard_row_visibility("total_holy_kills", false)
		change_scoreboard_row_visibility("total_holy_damage", false)
	end
	if mod:get("show_dot_row_dot_consolidate_disabled") then
		change_scoreboard_row_visibility("total_dot_consolidated_disabled", true)
		change_scoreboard_row_visibility("total_dot_consolidated_disabled_kills", true)
		change_scoreboard_row_visibility("total_dot_consolidated_disabled_damage", true)
	else
		change_scoreboard_row_visibility("total_dot_consolidated_disabled", false)
		change_scoreboard_row_visibility("total_dot_consolidated_disabled_kills", false)
		change_scoreboard_row_visibility("total_dot_consolidated_disabled_damage", false)
	end

	-- ------------
	-- Defense
	-- ------------
	-- Hiding friendly fire damage
	if mod:get("option_hide_friendly_fire") then
		change_scoreboard_row_visibility("total_friendly", false)
		change_scoreboard_row_visibility("friendly_damage", false)
		change_scoreboard_row_visibility("friendly_shots_blocked", false)
	else
		-- this is the default, but I need this here to work without a restart/reload
		change_scoreboard_row_visibility("total_friendly", true)
		change_scoreboard_row_visibility("friendly_damage", true)
		change_scoreboard_row_visibility("friendly_shots_blocked", true)
	end

	-- ------------
	-- Fun Stuff
	-- ------------
	-- Hiding damage done/taken ratio
	if mod:get("option_hide_damage_done_taken_ratio") then
		-- this is the default, but I need this here to work without a restart/reload
		change_scoreboard_row_visibility("damage_done_taken_ratio", false)
	else
		change_scoreboard_row_visibility("damage_done_taken_ratio", true)
	end

	-- ------------
	-- Expeditions Pickup Classification
	-- ------------
    local is_playing_expeditions = mod.is_playing_expeditions
	-- @Backup158: Technically this misses the case where you track as materials, and someone picks up Salvage while not in Expeditions. Since that's impossible AFAIK, this will be good enough.
	if (not (mod:get("exploration_track_currency") == 1)) or 
		(mod:get("exploration_show_currency_only_in_expeditions") and (not is_playing_expeditions))
	then
		change_scoreboard_row_visibility("total_expeditions_currency_pickups", false)
	else
		change_scoreboard_row_visibility("total_expeditions_currency_pickups", true)
	end
	local loot_only_in_expeditions = mod:get("exploration_show_loot_only_in_expeditions")
	if (not (mod:get("exploration_track_loot") == 1)) or
		(loot_only_in_expeditions and (not is_playing_expeditions))
	then
		change_scoreboard_row_visibility("total_expeditions_loot_pickups", false)
	else
		change_scoreboard_row_visibility("total_expeditions_loot_pickups", true)
	end
end