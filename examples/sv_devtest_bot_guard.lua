-- Optional example: warn when a test leaves bots behind.
-- Copy this file into lua/autorun/server/ of your own addon. It only records; it never kicks anything.
--
-- It uses the OnBegin / OnFinish hooks. Hooks are a good place for checks that every
-- test should pass, so individual tests do not have to repeat them.
--
-- Autorun files from different addons load in no fixed order, so wait one tick
-- until the runner has created the DEVTEST table.
timer.Simple(0, function()
	if not DEVTEST then return end -- runner not installed or not started on this server

	local before

	DEVTEST.OnBegin("bot_guard", function(name)
		before = {}
		for _, ply in ipairs(player.GetBots()) do before[ply] = true end
	end)

	DEVTEST.OnFinish("bot_guard", function(name, status, seconds, log)
		local left = {}
		for _, ply in ipairs(player.GetBots()) do
			if not (before and before[ply]) then left[#left + 1] = ply:Nick() end
		end
		if #left > 0 then
			log(("  WARN %s left %d bot(s) behind: %s"):format(name, #left, table.concat(left, ", ")))
		end
		before = nil
	end)
end)
