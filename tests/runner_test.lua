-- Offline tests for gmod-devtest-runner. No game needed.
-- Run from anywhere:  luajit tests/runner_test.lua
-- Loads the real lua/ files of this repository into the fake API from tests/fake_gmod.lua.
local ROOT = (arg and arg[0] and string.match(arg[0], "^(.*)[/\\]tests[/\\][^/\\]+$")) or "."
local fake = dofile(ROOT .. "/tests/fake_gmod.lua")

local pass, fail = 0, 0
local function check(name, ok, extra)
	if ok then pass = pass + 1
	else
		fail = fail + 1
		io.write("FAIL ", name, extra ~= nil and ("  -> " .. tostring(extra)) or "", "\n")
	end
end
local function has(s, needle) return s ~= nil and string.find(s, needle, 1, true) ~= nil end
local function count(s, needle)
	local n, from = 0, 1
	while s do
		local a, b = string.find(s, needle, from, true)
		if not a then break end
		n, from = n + 1, b + 1
	end
	return n
end

-- Real files of this repository, mounted at their GMod Lua paths.
fake.lua["devtest/runner.lua"] = ROOT .. "/lua/devtest/runner.lua"
fake.lua["autorun/server/sv_devtest_runner.lua"] = ROOT .. "/lua/autorun/server/sv_devtest_runner.lua"
fake.lua["devtest/tests/example_basic.lua"] = ROOT .. "/lua/devtest/tests/example_basic.lua"
fake.lua["devtest/tests/example_async.lua"] = ROOT .. "/lua/devtest/tests/example_async.lua"
fake.lua["examples/sv_devtest_bot_guard.lua"] = ROOT .. "/examples/sv_devtest_bot_guard.lua"

local RUN, RES, BUSY, ABORT = "devtest/run.txt", "devtest/result.txt", "devtest/busy.txt", "devtest/abort.txt"

-- Waits past the grace period, clears the last result and requests a run.
local function request(text) fake.advance(3) fake.data[RES] = nil fake.data[RUN] = text end
local function result() return fake.data[RES] end

-- Extra test files used only here, written as Lua source in memory.
local events = {}
_G.__ev = function(s) events[#events + 1] = s end
local function testFile(name, source) fake.lua["devtest/tests/" .. name] = { source = source } end
testFile("zz_offline.lua", [[
DEVTEST.Register("t_a", function(t) __ev("a") t.check("one", true) end)
DEVTEST.Register("t_b", function(t) __ev("b") t.check("two", true) end)
DEVTEST.Register("t_slow", function(t)
	__ev("slow_start")
	timer.Simple(5, function() __ev("slow_done") t.check("slow", true) t.done() end)
	return DEVTEST.ASYNC
end)
DEVTEST.Register("t_hang", function(t) __ev("hang") __hangDone = t.done __hangLog = t.log return DEVTEST.ASYNC end, { timeout = 5 })
DEVTEST.Register("t_boom", function(t) error("kaboom") end)
DEVTEST.Register("t_failing", function(t) t.check("1 + 1 == 3", 1 + 1 == 3, 1 + 1) t.check("fine", true) end)
DEVTEST.Register("t_leaves_bot", function(t) player.CreateNextBot("leftover") end)
]])

---------------------------------------------------------------------------------------------
-- 1) Loader refuses a listen server unless allowed
---------------------------------------------------------------------------------------------
fake.dedicated = false
include("autorun/server/sv_devtest_runner.lua")
check("1 listen server: runner not loaded", DEVTEST == nil)
check("1 listen server: says why", has(fake.printed[#fake.printed], "not a dedicated server"))
fake.convars.devtest_allow_listen = "1"
include("autorun/server/sv_devtest_runner.lua")
check("1 listen server allowed by convar", DEVTEST ~= nil and fake.timers.devtest_poll ~= nil)
DEVTEST, fake.timers.devtest_poll, fake.commands = nil, nil, {}
fake.convars.devtest_allow_listen = "0"
fake.dedicated = true
include("autorun/server/sv_devtest_runner.lua")
local D = DEVTEST
check("1 dedicated: runner loaded", D ~= nil and D.Version == "0.1.0")
check("1 poll timer", fake.timers.devtest_poll ~= nil)
check("1 commands", fake.commands.devtest_run and fake.commands.devtest_list and fake.commands.devtest_status and fake.commands.devtest_abort)

---------------------------------------------------------------------------------------------
-- 2) Two sync tests in one run: in order, one result, summary
---------------------------------------------------------------------------------------------
request("t_a t_b")
fake.advance(2)
local r = result()
check("2 result written", r ~= nil)
check("2 header", r and string.find(string.match(r, "^[^\n]*"), " run: t_a t_b$") ~= nil, r)
check("2 order", r and string.find(r, "== t_a", 1, true) < string.find(r, "== t_b", 1, true))
check("2 PASS lines", has(r, "PASS t_a (1/1 checks ok") and has(r, "PASS t_b (1/1 checks ok"), r)
check("2 summary", has(r, "SUMMARY pass=2 fail=0 error=0 timeout=0 aborted=0 skip=0 unknown=0"), r)
check("2 run.txt consumed, not busy", fake.data[RUN] == nil and D.State.busy == nil and fake.data[BUSY] == nil)

---------------------------------------------------------------------------------------------
-- 3) A run.txt written during a run waits until the run is over
---------------------------------------------------------------------------------------------
events = {}
request("t_slow")
fake.advance(1.5)
check("3 slow started", events[1] == "slow_start" and D.State.busy ~= nil)
check("3 busy.txt names the test", has(fake.data[BUSY], "t_slow"))
fake.data[RUN] = "t_a"
fake.advance(2)
check("3 run.txt left alone while busy", fake.data[RUN] == "t_a" and #events == 1)
fake.advance(4)
check("3 slow result", has(result(), "PASS t_slow"), result())
check("3 next run waits for the grace period", fake.data[RUN] == "t_a")
fake.advance(3)
check("3 then t_a runs", events[3] == "a" and has(result(), "run: t_a"), table.concat(events, ","))

---------------------------------------------------------------------------------------------
-- 4) Async tests inside one run do not overlap
---------------------------------------------------------------------------------------------
events = {}
request("t_slow t_a")
fake.advance(2)
check("4 t_a waits for t_slow", #events == 1)
fake.advance(6)
check("4 order", table.concat(events, ",") == "slow_start,slow_done,a", table.concat(events, ","))
check("4 both in one result", has(result(), "PASS t_slow") and has(result(), "PASS t_a"))

---------------------------------------------------------------------------------------------
-- 5) Timeout, then a late done() and a late log do nothing
---------------------------------------------------------------------------------------------
events = {}
request("t_hang t_a")
fake.advance(4)
check("5 still waiting before the timeout", D.State.busy ~= nil and #events == 1)
fake.advance(4)
r = result()
check("5 TIMEOUT line", has(r, "!! ERROR TIMEOUT t_hang") and has(r, "TIMEOUT t_hang ("), r)
check("5 next test ran", events[2] == "a" and D.State.busy == nil, table.concat(events, ","))
check("5 summary counts the timeout", has(r, "pass=1") and has(r, "timeout=1"), r)
local okLate = pcall(__hangDone)
__hangLog("late line")
check("5 late done() is harmless", okLate and D.State.busy == nil and not has(result(), "late line"))

---------------------------------------------------------------------------------------------
-- 6) abort.txt only stops the named test (or any test when empty)
---------------------------------------------------------------------------------------------
request("t_hang")
fake.advance(1.5)
fake.data[ABORT] = "t_other"
fake.advance(1)
check("6 other name ignored", D.State.busy ~= nil and fake.data[ABORT] == nil and result() == nil)
fake.data[ABORT] = "t_hang"
fake.advance(1)
check("6 matching name aborts", has(result(), "!! ERROR ABORTED t_hang") and has(result(), "aborted=1") and D.State.busy == nil, result())
request("t_hang")
fake.advance(1.5)
fake.data[ABORT] = ""
fake.advance(1)
check("6 empty abort.txt stops the running test", has(result(), "ABORTED t_hang") and D.State.busy == nil)

---------------------------------------------------------------------------------------------
-- 7) Errors, failed checks and unknown names are reported; the run goes on
---------------------------------------------------------------------------------------------
events = {}
request("t_boom zzz t_failing t_a")
fake.advance(2)
r = result()
check("7 error line with message", has(r, "!! ERROR") and has(r, "kaboom") and has(r, "ERROR t_boom"), r)
check("7 unknown name", has(r, "!! unknown test zzz"))
check("7 failed check shows detail", has(r, "FAIL 1 + 1 == 3  -> 2") and has(r, "FAIL t_failing (1/2 checks ok"), r)
check("7 later test still runs", events[1] == "a")
check("7 summary", has(r, "SUMMARY pass=1 fail=1 error=1 timeout=0 aborted=0 skip=0 unknown=1"), r)

---------------------------------------------------------------------------------------------
-- 8) Wildcards
---------------------------------------------------------------------------------------------
request("example_*")
fake.advance(4)
r = result()
check("8 runs all four examples", count(r, "\n== example_") == 4, r)
check("8 sorted by name", r and string.find(r, "== example_bot", 1, true) < string.find(r, "== example_timer", 1, true))
check("8 examples pass or skip", has(r, "PASS example_sanity") and has(r, "PASS example_timer") and has(r, "PASS example_bot")
	and has(r, "SKIP example_needs_players (no players online)"), r)
check("8 example bot was kicked", #player.GetBots() == 0)
request("nomatch_*")
fake.advance(2)
check("8 wildcard without matches is reported", has(result(), "!! unknown test nomatch_*"), result())
request("t_a t_a t_a*")
fake.advance(2)
check("8 duplicates removed", count(result(), "== t_a\n") == 1, result())
fake.data[RES] = nil

---------------------------------------------------------------------------------------------
-- 8b) Many synchronous tests in one run do not grow the stack
---------------------------------------------------------------------------------------------
local many = {}
for i = 1, 2000 do many[#many + 1] = ("DEVTEST.Register('t_many_%04d', function(t) t.check('x', true) end)"):format(i) end
testFile("zz_many.lua", table.concat(many, "\n"))
request("t_many_*")
fake.advance(2)
check("8b 2000 sync tests in one run", has(result(), "SUMMARY pass=2000 fail=0 error=0"), result() and string.sub(result(), -300))
fake.lua["devtest/tests/zz_many.lua"] = nil
for i = 1, 2000 do D.Tests[("t_many_%04d"):format(i)] = nil end

---------------------------------------------------------------------------------------------
-- 8c) Error output keeps the test's own frames only
---------------------------------------------------------------------------------------------
request("t_boom")
fake.advance(2)
check("8c traceback trimmed", has(result(), "kaboom") and not has(result(), "runner.lua"), result())

---------------------------------------------------------------------------------------------
-- 9) Examples with a player online
---------------------------------------------------------------------------------------------
local person = fake.newPlayer("Person", false)
request("example_needs_players")
fake.advance(2)
check("9 needs_players passes with someone online", has(result(), "PASS example_needs_players (1/1"), result())
fake.maxPlayers = 1
request("example_bot")
fake.advance(2)
check("9 bot test skips on a full server", has(result(), "SKIP example_bot (server is full"), result())
fake.maxPlayers = 8
person:Kick()

---------------------------------------------------------------------------------------------
-- 10) A broken test file is reported; other tests still run
---------------------------------------------------------------------------------------------
testFile("zz_broken.lua", "DEVTEST.Register(\"t_broken\", function(t) end\n this is not lua")
request("t_a")
fake.advance(2)
check("10 load error reported", has(result(), "!! ERROR could not load zz_broken.lua"), result())
check("10 other test passed", has(result(), "PASS t_a"))
fake.lua["devtest/tests/zz_broken.lua"] = nil

---------------------------------------------------------------------------------------------
-- 11) Test files are re-read on every run
---------------------------------------------------------------------------------------------
testFile("zz_reload.lua", "DEVTEST.Register('t_reload', function(t) t.log('version one') end)")
request("t_reload")
fake.advance(2)
check("11 first version", has(result(), "version one"))
testFile("zz_reload.lua", "DEVTEST.Register('t_reload', function(t) t.log('version two') end)")
request("t_reload")
fake.advance(2)
check("11 edited version used without restart", has(result(), "version two") and not has(result(), "version one"))

---------------------------------------------------------------------------------------------
-- 12) Hooks, including the bot guard example; a broken hook does not stop the run
---------------------------------------------------------------------------------------------
include("examples/sv_devtest_bot_guard.lua")
fake.advance(0.25) -- the example waits one tick
local seen = {}
D.OnBegin("spy", function(name) seen[#seen + 1] = "begin " .. name end)
D.OnFinish("spy", function(name, status) seen[#seen + 1] = "finish " .. name .. " " .. status end)
D.OnFinish("broken", function() error("hook broke") end)
request("t_leaves_bot t_a")
fake.advance(2)
r = result()
check("12 hooks called in order", table.concat(seen, ",") == "begin t_leaves_bot,finish t_leaves_bot PASS,begin t_a,finish t_a PASS", table.concat(seen, ","))
check("12 bot guard warns", has(r, "WARN t_leaves_bot left 1 bot(s) behind: leftover"), r)
check("12 bot guard quiet for clean test", count(r, "WARN") == 1)
check("12 hook error reported", has(r, "!! HOOK ERROR finish broken") and has(r, "hook broke"), r)
check("12 run completed", has(r, "SUMMARY pass=2"), r)
D.OnBegin("spy", nil) D.OnFinish("spy", nil) D.OnFinish("broken", nil) D.OnBegin("bot_guard", nil) D.OnFinish("bot_guard", nil)
for _, b in ipairs(player.GetBots()) do b:Kick() end

---------------------------------------------------------------------------------------------
-- 13) Console commands
---------------------------------------------------------------------------------------------
fake.advance(3)
fake.data[RES] = nil
fake.console("devtest_run", { "t_a" }, fake.someone)
check("13 players cannot start runs", result() == nil and D.State.busy == nil)
fake.console("devtest_run", { "t_slow" })
check("13 console can start a run", D.State.busy ~= nil)
fake.console("devtest_run", { "t_a" })
check("13 second run refused while busy", has(fake.printed[#fake.printed], "not started: busy"), fake.printed[#fake.printed])
fake.console("devtest_status")
check("13 status", has(fake.printed[#fake.printed], "running t_slow"), fake.printed[#fake.printed])
fake.console("devtest_abort", {}, fake.someone)
check("13 players cannot abort", D.State.busy ~= nil)
fake.console("devtest_abort", { "t_slow" })
check("13 console abort", D.State.busy == nil and has(result(), "ABORTED t_slow"))
fake.advance(6) -- the aborted test's timer still fires; it must not write anything
check("13 timer of aborted test is harmless", not has(result(), "PASS t_slow"))
local before = #fake.printed
fake.console("devtest_list")
local listed = table.concat(fake.printed, "\n", before + 1)
check("13 list shows tests with descriptions", has(listed, "example_timer") and has(listed, "Waits for a 1 second timer") and has(listed, "t_a"), listed)

---------------------------------------------------------------------------------------------
-- 14) Registration rules and API return values
---------------------------------------------------------------------------------------------
check("14 bad name rejected", not pcall(D.Register, "bad name", function() end))
check("14 missing function rejected", not pcall(D.Register, "no_fn"))
check("14 Run with no names", select(2, D.Run({})) == "no test names")
check("14 Abort when idle", D.Abort() == false)
local specs = D.ParseSpecs("a  b\r\nc_*;rm -rf /")
check("14 run.txt parsing keeps names only", table.concat(specs, ",") == "a,b,c_*,rm,rf", table.concat(specs, ","))

---------------------------------------------------------------------------------------------
-- 15) A run with nothing in flight is released
---------------------------------------------------------------------------------------------
D.State.busy = { out = { "x" }, names = {}, idx = 0, log = function() end }
fake.advance(D.Config.StuckRelease + 2)
check("15 stuck run released", D.State.busy == nil)

io.write(("%d passed, %d failed\n"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
