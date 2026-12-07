-- gmod-devtest-runner: core
-- https://github.com/anjaeyong0000-maker/gmod-devtest-runner  (MIT License, see LICENSE)
--
-- Runs named, pre-registered tests on a Garry's Mod dedicated server, one at a time.
-- A test run is requested by writing test names into data/devtest/run.txt (or with the
-- `devtest_run` server console command). The result is written to data/devtest/result.txt.
--
-- The runner never executes code it receives from outside: run.txt only selects tests
-- that are already registered from Lua files on the server.
--
-- This file is plain Lua 5.1. It only touches these globals, so it can be loaded by
-- LuaJIT outside the game with a fake environment (see tests/fake_gmod.lua):
--   file.Exists/Read/Write/Delete/CreateDir/Find, timer.Create, SysTime, os.date,
--   include, print, concommand.Add, IsValid

DEVTEST = DEVTEST or {}
local D = DEVTEST

D.Version = "0.1.0"
D.ASYNC = "async"

-- Settings. Change them from your own server-side file after this one is loaded,
-- e.g. DEVTEST.Config.DefaultTimeout = 600
D.Config = D.Config or {}
local C = D.Config
local function default(k, v) if C[k] == nil then C[k] = v end end
default("DataDir", "devtest")        -- folder inside garrysmod/data
default("TestDir", "devtest/tests")  -- folder inside lua/ that holds test files (every addon can add files here)
default("DefaultTimeout", 300)       -- seconds a test may run before it is cut off
default("ResultGrace", 2.5)          -- seconds after a result is written before the next run.txt is picked up
default("PollInterval", 1)           -- seconds between checks of run.txt / abort.txt
default("StuckRelease", 5)           -- polls before a run with nothing in flight is released

D.Tests = D.Tests or {}              -- [name] = { fn, timeout, description, source }
D.Hooks = D.Hooks or { begin = {}, finish = {} }
D.State = D.State or {}
local S = D.State

local NAME_PATTERN = "^[%w_]+$"

local function path(name) return C.DataDir .. "/" .. name end

---------------------------------------------------------------------------------------------
-- Registration
---------------------------------------------------------------------------------------------

-- DEVTEST.Register("my_test", function(t) ... end, { timeout = 60, description = "..." })
function D.Register(name, fn, opts)
	if type(name) ~= "string" or not string.find(name, NAME_PATTERN) then
		error("devtest: test name must use only letters, digits and _ (got " .. tostring(name) .. ")", 2)
	end
	if type(fn) ~= "function" then error("devtest: test '" .. name .. "' needs a function", 2) end
	opts = opts or {}
	local info = debug and debug.getinfo and debug.getinfo(2, "S")
	D.Tests[name] = {
		fn = fn,
		timeout = tonumber(opts.timeout),
		description = opts.description,
		source = info and info.short_src or "?",
	}
end

-- Hooks run before and after every test. They are called inside pcall; an error in a hook
-- is written to the result but does not stop the test or the run.
--   DEVTEST.OnBegin("id", function(name) ... end)
--   DEVTEST.OnFinish("id", function(name, status, seconds, log) ... end)
-- Pass nil as the function to remove a hook.
function D.OnBegin(id, fn) D.Hooks.begin[id] = fn end
function D.OnFinish(id, fn) D.Hooks.finish[id] = fn end

function D.Names()
	local out = {}
	for name in pairs(D.Tests) do out[#out + 1] = name end
	table.sort(out)
	return out
end

-- Re-reads every lua/<TestDir>/*.lua file so edits are picked up without a restart.
-- Returns a list of { file, err } for files that failed to load.
function D.LoadTestFiles()
	local errors = {}
	local found = file.Find(C.TestDir .. "/*.lua", "LUA") or {}
	table.sort(found)
	for _, f in ipairs(found) do
		local ok, err = pcall(include, C.TestDir .. "/" .. f)
		if not ok then errors[#errors + 1] = { file = f, err = tostring(err) } end
	end
	return errors
end

-- Turns run specs into test names. "a b" runs a then b, "net_*" runs every test whose
-- name starts with net_, "*" runs all. Unknown names are kept so they show up in the result.
function D.Resolve(specs)
	local names, seen = {}, {}
	local all = D.Names()
	local function add(n) if not seen[n] then seen[n] = true names[#names + 1] = n end end
	for _, spec in ipairs(specs) do
		if string.find(spec, "*", 1, true) then
			local pat = "^" .. string.gsub(string.gsub(spec, "[%%%.%-%+%?%[%]%^%$%(%)]", "%%%0"), "%*", ".*") .. "$"
			local any = false
			for _, n in ipairs(all) do
				if string.find(n, pat) then add(n) any = true end
			end
			if not any then add(spec) end
		else
			add(spec)
		end
	end
	return names
end

function D.ParseSpecs(text)
	local specs = {}
	for w in string.gmatch(text or "", "[%w_%*]+") do specs[#specs + 1] = w end
	return specs
end

---------------------------------------------------------------------------------------------
-- Running
---------------------------------------------------------------------------------------------

-- Error message plus the stack frames that belong to the test, without the runner's own frames.
local function traceback(err)
	local tb = debug.traceback(tostring(err), 2)
	local keep = {}
	for line in string.gmatch(tb, "[^\n]+") do
		if string.find(line, "in function 'xpcall'", 1, true) then break end
		keep[#keep + 1] = line
	end
	return table.concat(keep, "\n")
end

local function release()
	S.busy = nil
	file.Delete(path("busy.txt"))
end

local function callHooks(kind, run, ...)
	for id, fn in pairs(D.Hooks[kind]) do
		local ok, err = pcall(fn, ...)
		if not ok then run.log("!! HOOK ERROR " .. kind .. " " .. tostring(id) .. ": " .. tostring(err)) end
	end
end

local function summaryLine(c)
	return ("SUMMARY pass=%d fail=%d error=%d timeout=%d aborted=%d skip=%d unknown=%d"):format(
		c.PASS, c.FAIL, c.ERROR, c.TIMEOUT, c.ABORTED, c.SKIP, c.UNKNOWN)
end

local function startRun(specs)
	local run = {
		specs = specs, idx = 0,
		counts = { PASS = 0, FAIL = 0, ERROR = 0, TIMEOUT = 0, ABORTED = 0, SKIP = 0, UNKNOWN = 0 },
		out = { os.date("%Y-%m-%d %H:%M:%S") .. " run: " .. table.concat(specs, " ") },
	}
	function run.log(...)
		local parts = {}
		for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
		run.out[#run.out + 1] = table.concat(parts, " ")
	end
	local function writeResult()
		run.out[#run.out + 1] = summaryLine(run.counts)
		file.Write(path("result.txt"), table.concat(run.out, "\n") .. "\n")
		S.resultAt = SysTime()
		print("[devtest] " .. summaryLine(run.counts))
	end

	file.CreateDir(C.DataDir) -- DataDir may have been changed after Install()
	local okLoad, loadErrors = pcall(D.LoadTestFiles)
	if not okLoad then
		run.log("!! ERROR could not load test files: " .. tostring(loadErrors))
		run.counts.ERROR = run.counts.ERROR + 1
		writeResult()
		return
	end
	for _, e in ipairs(loadErrors) do
		run.log("!! ERROR could not load " .. e.file .. ": " .. e.err)
		run.counts.ERROR = run.counts.ERROR + 1
	end
	run.names = D.Resolve(specs)
	S.busy = run

	local step
	local function nextStep()
		local ok, err = pcall(step)
		if not ok then
			run.log("!! ERROR runner internal error: " .. tostring(err))
			run.counts.ERROR = run.counts.ERROR + 1
			pcall(writeResult)
			release()
		end
	end

	step = function()
		while true do
			run.idx = run.idx + 1
			local name = run.names[run.idx]
			if not name then
				writeResult()
				release()
				return
			end
			local test = D.Tests[name]
			if not test then
				run.log("!! unknown test " .. name)
				run.counts.UNKNOWN = run.counts.UNKNOWN + 1
			else
				run.log("== " .. name)
				local cur = { name = name, startedAt = SysTime(), finished = false, checks = 0, failed = 0,
					timeout = test.timeout or C.DefaultTimeout }
				run.cur = cur
				file.Write(path("busy.txt"), ("%s | started %s | run: %s\n"):format(name, os.date("%H:%M:%S"), table.concat(specs, " ")))

				local t = { name = name }
				function t.log(...)
					if cur.finished then print("[devtest] (late log from " .. name .. ") " .. table.concat({ ... }, " ")) return end
					run.log("  " .. table.concat((function(...)
						local p = {}
						for i = 1, select("#", ...) do p[#p + 1] = tostring((select(i, ...))) end
						return p
					end)(...), " "))
				end
				function t.check(label, ok, detail)
					if cur.finished then return ok end
					cur.checks = cur.checks + 1
					if ok then
						run.log("  ok   " .. tostring(label))
					else
						cur.failed = cur.failed + 1
						run.log("  FAIL " .. tostring(label) .. (detail ~= nil and ("  -> " .. tostring(detail)) or ""))
					end
					return ok
				end
				function t.fail(msg) t.check(msg or "failed", false) end
				function t.skip(reason) if not cur.finished then cur.skipped = reason or "skipped" end end
				function t.done() cur.finish("done") end

				cur.finish = function(how)
					if cur.finished then return end
					cur.finished = true
					run.cur = nil
					local secs = SysTime() - cur.startedAt
					local status
					if how == "error" then status = "ERROR"
					elseif how == "timeout" then status = "TIMEOUT"
					elseif how == "abort" then status = "ABORTED"
					elseif cur.failed > 0 then status = "FAIL"
					elseif cur.skipped then status = "SKIP"
					else status = "PASS" end
					run.counts[status] = run.counts[status] + 1
					local extra = status == "SKIP" and (" (" .. tostring(cur.skipped) .. ")")
						or (" (%d/%d checks ok, %.1fs)"):format(cur.checks - cur.failed, cur.checks, secs)
					run.log(status .. " " .. name .. extra)
					callHooks("finish", run, name, status, secs, run.log)
					-- Finished while the test function was still on the stack: the loop below goes on.
					-- Finished later (from a timer, timeout or abort): continue the run from here.
					if not cur.inCall then nextStep() end
				end

				cur.inCall = true
				callHooks("begin", run, name)
				local ok, res = xpcall(function() return test.fn(t) end, traceback)
				if not ok then
					run.log("!! ERROR " .. tostring(res))
					cur.finish("error")
				elseif res ~= D.ASYNC then
					cur.finish("return")
				end
				cur.inCall = false
				if not cur.finished then return end -- async: wait for t.done(), timeout or abort
			end
		end
	end
	nextStep()
end

-- Starts a run now. Returns false and a reason if another run is in progress.
function D.Run(specs)
	if S.busy then return false, "busy: " .. tostring(S.busy.cur and S.busy.cur.name) end
	if #specs == 0 then return false, "no test names" end
	startRun(specs)
	return true
end

-- Stops the running test (only if `name` is nil or matches it). Timers the test started keep running.
function D.Abort(name)
	local run = S.busy
	local cur = run and run.cur
	if not cur or (name and name ~= cur.name) then return false end
	run.log(("!! ERROR ABORTED %s after %ds. Timers started by the test may still run."):format(cur.name, math.floor(SysTime() - cur.startedAt)))
	cur.finish("abort")
	return true
end

function D.Poll()
	local run = S.busy
	local abortFile = path("abort.txt")
	if file.Exists(abortFile, "DATA") then
		local want = string.match(file.Read(abortFile, "DATA") or "", "[%w_]+")
		file.Delete(abortFile)
		if D.Abort(want) then return end
		print("[devtest] abort.txt ignored: wanted " .. tostring(want) .. ", running " .. tostring(run and run.cur and run.cur.name))
	end
	if run then
		local cur = run.cur
		if cur then
			if SysTime() - cur.startedAt > cur.timeout then
				run.log(("!! ERROR TIMEOUT %s did not finish within %ds. Timers started by the test may still run."):format(cur.name, cur.timeout))
				cur.finish("timeout")
			end
		else
			-- Nothing in flight but still marked busy: an internal error stopped the run.
			run.stuck = (run.stuck or 0) + 1
			if run.stuck > C.StuckRelease then
				run.log("!! ERROR runner was stuck and has been released")
				pcall(file.Write, path("result.txt"), table.concat(run.out, "\n") .. "\n")
				release()
			end
		end
		return -- leave run.txt in place while a run is going; it is picked up afterwards
	end
	if S.resultAt and SysTime() - S.resultAt < C.ResultGrace then return end
	local f = path("run.txt")
	if not file.Exists(f, "DATA") then return end
	local txt = file.Read(f, "DATA") or ""
	file.Delete(f)
	local specs = D.ParseSpecs(txt)
	if #specs > 0 then startRun(specs) end
end

---------------------------------------------------------------------------------------------
-- Server wiring
---------------------------------------------------------------------------------------------

function D.Install()
	file.CreateDir(C.DataDir)
	timer.Create("devtest_poll", C.PollInterval, 0, function()
		local ok, err = pcall(D.Poll)
		if not ok then print("[devtest] runner error: " .. tostring(err)) end
	end)

	-- Console commands are accepted from the server console only, never from players.
	concommand.Add("devtest_run", function(ply, _, args)
		if IsValid(ply) then return end
		local ok, why = D.Run(D.ParseSpecs(table.concat(args, " ")))
		if not ok then print("[devtest] not started: " .. why) end
	end)
	concommand.Add("devtest_list", function(ply)
		if IsValid(ply) then return end
		local errors = D.LoadTestFiles()
		for _, e in ipairs(errors) do print("[devtest] could not load " .. e.file .. ": " .. e.err) end
		for _, n in ipairs(D.Names()) do
			local t = D.Tests[n]
			print(("  %-32s %s"):format(n, t.description or ""))
		end
	end)
	concommand.Add("devtest_status", function(ply)
		if IsValid(ply) then return end
		local run = S.busy
		if not run then print("[devtest] idle") return end
		print(("[devtest] running %s (%d of %d)"):format(tostring(run.cur and run.cur.name), run.idx, #run.names))
	end)
	concommand.Add("devtest_abort", function(ply, _, args)
		if IsValid(ply) then return end
		if not D.Abort(args[1]) then print("[devtest] nothing to abort") end
	end)
end
