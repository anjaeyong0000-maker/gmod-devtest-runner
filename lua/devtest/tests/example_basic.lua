-- Example tests. Delete this file (and the other example_*.lua files) once you have your own.
-- Every .lua file in lua/devtest/tests/ (from any addon) is re-read at the start of each run.

-- A plain synchronous test: it is finished when the function returns.
DEVTEST.Register("example_sanity", function(t)
	t.check("a map is loaded", game.GetMap() ~= "", game.GetMap())
	t.check("string.Explode splits on commas", #string.Explode(",", "a,b,c") == 3)
	t.log("players online:", player.GetCount())
end, { description = "Map is loaded and a GMod library function works" })

-- t.skip marks a test as skipped instead of passed.
DEVTEST.Register("example_needs_players", function(t)
	if player.GetCount() == 0 then
		t.skip("no players online")
		return
	end
	for _, ply in ipairs(player.GetAll()) do
		t.check(ply:Nick() .. " is valid", IsValid(ply))
	end
end, { description = "Skipped when nobody is online" })
