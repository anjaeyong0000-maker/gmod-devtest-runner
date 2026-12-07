-- A small fake of the Garry's Mod server API, just enough to load the runner and the
-- example tests with plain LuaJIT. It is not a general GMod emulator.
--
-- Time only moves when the test calls fake.advance(seconds).
local fake = {}

fake.now = 1000.0
fake.data = {}      -- DATA files: [path] = content
fake.lua = {}       -- LUA files:  [virtual path] = real path on disk, or { source = "..." }
fake.printed = {}
fake.commands = {}
fake.timers, fake.simple = {}, {}
fake.convars = {}
fake.dedicated = true
fake.map = "gm_construct"
fake.maxPlayers = 8
fake.players = {}

function SysTime() return fake.now end

local realPrint = print
fake.echo = os.getenv("DEVTEST_ECHO") == "1"
function print(...)
	local parts = {}
	for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
	fake.printed[#fake.printed + 1] = table.concat(parts, "\t")
	if fake.echo then realPrint(...) end
end

file = {
	CreateDir = function() end,
	Exists = function(p, where) return fake.data[p] ~= nil end,
	Read = function(p, where) return fake.data[p] end,
	Write = function(p, s) fake.data[p] = s end,
	Delete = function(p) fake.data[p] = nil end,
	Find = function(pattern, where)
		assert(where == "LUA", "fake file.Find only knows the LUA path")
		local dir, mask = string.match(pattern, "^(.*)/([^/]*)$")
		local lpat = "^" .. string.gsub(string.gsub(mask, "%.", "%%."), "%*", ".*") .. "$"
		local out = {}
		for p in pairs(fake.lua) do
			local d, f = string.match(p, "^(.*)/([^/]*)$")
			if d == dir and string.find(f, lpat) then out[#out + 1] = f end
		end
		table.sort(out)
		return out, {}
	end,
}

function include(p)
	local src = fake.lua[p]
	if not src then error("include: no such Lua file " .. p, 2) end
	local chunk, err
	if type(src) == "table" then chunk, err = loadstring(src.source, "@" .. p)
	else chunk, err = loadfile(src) end
	if not chunk then error(err, 2) end
	return chunk()
end

timer = {
	Create = function(name, delay, reps, fn) fake.timers[name] = { delay = delay, fn = fn, due = fake.now + delay } end,
	Remove = function(name) fake.timers[name] = nil end,
	Simple = function(delay, fn) fake.simple[#fake.simple + 1] = { due = fake.now + delay, fn = fn } end,
}

function fake.advance(sec)
	local steps = math.floor(sec / 0.25 + 0.5)
	for _ = 1, steps do
		fake.now = fake.now + 0.25
		local due = {}
		for i = #fake.simple, 1, -1 do
			if fake.simple[i].due <= fake.now then due[#due + 1] = table.remove(fake.simple, i) end
		end
		table.sort(due, function(a, b) return a.due < b.due end)
		for _, t in ipairs(due) do t.fn() end
		for _, t in pairs(fake.timers) do
			if t.due <= fake.now then t.due = fake.now + t.delay t.fn() end
		end
	end
end

concommand = { Add = function(name, fn) fake.commands[name] = fn end }

-- A fake player standing in for a person at the console: IsValid(ply) is true.
fake.someone = { valid = true }
function IsValid(x)
	if x == nil then return false end
	if type(x) == "table" and x.valid ~= nil then return x.valid end
	return true
end
function fake.console(cmd, args, ply) return fake.commands[cmd](ply, cmd, args or {}) end

FCVAR_ARCHIVE = 128
function CreateConVar(name, default)
	if fake.convars[name] == nil then fake.convars[name] = default end
	return { GetBool = function() return tonumber(fake.convars[name]) == 1 end }
end

game = {
	IsDedicated = function() return fake.dedicated end,
	GetMap = function() return fake.map end,
	MaxPlayers = function() return fake.maxPlayers end,
}

local function newPlayer(nick, isBot)
	local ply = { valid = true, nick = nick, bot = isBot }
	function ply:Nick() return self.nick end
	function ply:IsBot() return self.bot end
	function ply:Kick()
		self.valid = false
		for i, p in ipairs(fake.players) do if p == self then table.remove(fake.players, i) break end end
	end
	fake.players[#fake.players + 1] = ply
	return ply
end
fake.newPlayer = newPlayer

player = {
	GetCount = function() return #fake.players end,
	GetAll = function() local o = {} for i, p in ipairs(fake.players) do o[i] = p end return o end,
	GetBots = function()
		local o = {}
		for _, p in ipairs(fake.players) do if p.bot then o[#o + 1] = p end end
		return o
	end,
	CreateNextBot = function(nick) return newPlayer(nick, true) end,
}

-- GMod adds string.Explode; this is enough for the examples.
function string.Explode(sep, s)
	local out, from = {}, 1
	while true do
		local a, b = string.find(s, sep, from, true)
		if not a then out[#out + 1] = string.sub(s, from) break end
		out[#out + 1] = string.sub(s, from, a - 1)
		from = b + 1
	end
	return out
end

return fake
