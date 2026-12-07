-- Prints the result.txt the real runner writes for a run, using the fake API.
-- The helper-script tests use it so they parse real runner output, not a hand-written copy.
--   luajit tests/make_result.lua <passing|failing> <specs...>
local ROOT = (arg and arg[0] and string.match(arg[0], "^(.*)[/\\]tests[/\\][^/\\]+$")) or "."
local fake = dofile(ROOT .. "/tests/fake_gmod.lua")
fake.lua["devtest/runner.lua"] = ROOT .. "/lua/devtest/runner.lua"
fake.lua["devtest/tests/fixture.lua"] = { source = [[
DEVTEST.Register("fx_ok", function(t) t.check("fine", true) end)
DEVTEST.Register("fx_skip", function(t) t.skip("nothing to do") end)
DEVTEST.Register("fx_bad", function(t) t.check("broken", false, "expected") end)
]] }
include("devtest/runner.lua")
DEVTEST.Install()
local specs = {}
for i = 2, #arg do specs[#specs + 1] = arg[i] end
assert(DEVTEST.Run(specs))
fake.advance(2)
io.write(fake.data["devtest/result.txt"])
