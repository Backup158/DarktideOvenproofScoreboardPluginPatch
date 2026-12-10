local mod = get_mod("ovenproof_scoreboard_plugin")

-- ############
-- Echo or Info Message Based on Debug
-- if debug mode is active, display on screen so user can easily report
-- ############
function mod.echo_or_info_message_based_on_debug(message)
	if mod:get("enable_debug_messages") then
		mod:echo(message.."\n"..mod:localize("warning_chat_debug_messages"))
	else
		mod:info(message)
	end
end

-- ############
-- Check Setting and If It's Only for Havoc
--	The idea is I have a setting to toggle x, with a suboptions to only check x if playing Havoc
--	This chain of checks will tell if that condition is met
--	Do not track this: return False at check 1
--	Track this
--		and don't care if havoc: return True at check 2.2
--		and cares if havoc
--			not currently playing havoc: return False at check 2.2.2
--			is playing havoc: return True at check 2.2.2
-- ############
function mod.setting_is_enabled_and_check_if_havoc_only(main_setting, is_playing_havoc)
	local only_in_havoc = mod:get(main_setting.."_only_in_havoc")
	return mod:get(main_setting) and ((not only_in_havoc) or (only_in_havoc and is_playing_havoc))
end