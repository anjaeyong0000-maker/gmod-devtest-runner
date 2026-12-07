-- Asynchronous examples: return DEVTEST.ASYNC and call t.done() when finished.
-- If t.done() is never called, the runner cuts the test off after its timeout.

DEVTEST.Register("example_timer", function(t)
	local started = SysTime()
	timer.Simple(1, function()
		local waited = SysTime() - started
		t.check("timer fired after about 1 second", waited >= 0.9 and waited < 5, waited)
		t.done()
	end)
	return DEVTEST.ASYNC
end, { timeout = 10, description = "Waits for a 1 second timer" })

-- Spawns a bot, checks it, and removes it again. Bots are a cheap way to test
-- code that needs a player without asking a person to join.
DEVTEST.Register("example_bot", function(t)
	if player.GetCount() >= game.MaxPlayers() then
		t.skip("server is full, no slot for a bot")
		return
	end
	local bot = player.CreateNextBot("devtest_bot")
	t.check("bot was created", IsValid(bot))
	if not IsValid(bot) then return end
	t.check("bot reports itself as a bot", bot:IsBot())
	timer.Simple(1, function()
		t.check("bot is still valid after 1 second", IsValid(bot))
		if IsValid(bot) then bot:Kick("devtest finished") end
		t.done()
	end)
	return DEVTEST.ASYNC
end, { timeout = 15, description = "Creates a bot, checks it and kicks it" })
