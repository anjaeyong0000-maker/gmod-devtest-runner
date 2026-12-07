-- gmod-devtest-runner: loader (server only)
-- Development servers only. Do not ship this addon to a public server.
--
-- By default it only starts on a dedicated server. To also allow a listen server
-- (hosting from the game client), start it with +devtest_allow_listen 1.
local allowListen = CreateConVar("devtest_allow_listen", "0", FCVAR_ARCHIVE,
	"Allow gmod-devtest-runner on a listen server (default: dedicated servers only)")

if not game.IsDedicated() and not allowListen:GetBool() then
	print("[devtest] not started: this is not a dedicated server (set devtest_allow_listen 1 to override)")
	return
end

include("devtest/runner.lua")
DEVTEST.Install()
print(("[devtest] gmod-devtest-runner %s ready. Write test names to data/%s/run.txt or use devtest_run <names>"):format(
	DEVTEST.Version, DEVTEST.Config.DataDir))
