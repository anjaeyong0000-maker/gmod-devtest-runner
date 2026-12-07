# gmod-devtest-runner

[한국어](README.ko.md)

A small test runner for Garry's Mod **development** servers. You register tests in Lua,
and the server runs them **one at a time**, with timeouts, and writes a plain-text result
file. You can start a run from the server console, or from outside the game by writing
test names into a file. That second way lets a script, a CI job or an AI coding agent run
in-game checks and read the results without anyone typing into the console.

> **Status: 0.1.0, early.** The logic is covered by offline tests (see
> [What has been verified](#what-has-been-verified)), but this public version has **not yet
> been run on a real Garry's Mod server**. Please report what you find.

## Why

Some bugs only show up inside the real engine: entities, bots, timers, networking, the
database. Unit tests outside the game cannot see them, and typing commands into the
console by hand does not repeat well. This runner sits in between. Tests are ordinary Lua
functions that run inside the server, and a run can be requested and read like any other
file.

## Features

- Tests are registered by name from Lua files. A run request only **selects** tests by
  name; the runner never executes code it receives from outside.
- One test at a time, also for asynchronous tests that wait on timers or bots.
- A timeout for each test (default 300 s) and an abort file for stuck tests.
- Test files are re-read at the start of every run, so edits apply without a restart.
- Wildcards: `net_*` runs every test whose name starts with `net_`, `*` runs all.
- `OnBegin` / `OnFinish` hooks for checks every test should pass (for example "no bots left behind").
- A result file with one status line per test and a `SUMMARY` line that scripts can parse.
- Helper scripts for PowerShell and bash that request a run, wait, print the result and
  return an exit code (0 passed, 1 failed, 2 no result).
- No dependencies. Plain Lua 5.1, works with any gamemode.

## Requirements

- A Garry's Mod **dedicated** server (srcds). Listen servers are refused unless you set
  `devtest_allow_listen 1`.
- For the offline tests of this project: [LuaJIT](https://luajit.org/) 2.1, bash, and
  PowerShell 5.1 or 7.

## Install

Put this repository in your server's `garrysmod/addons/` folder. Keep the folder name lowercase.

```sh
cd garrysmod/addons
git clone https://github.com/anjaeyong0000-maker/gmod-devtest-runner.git
```

Or download the ZIP and extract it to `garrysmod/addons/gmod-devtest-runner/`.
Restart the server. The console should show:

```
[devtest] gmod-devtest-runner 0.1.0 ready. Write test names to data/devtest/run.txt or use devtest_run <names>
```

**Only install it on development servers.** It adds console commands and spawns bots in its
examples. It is not meant for servers that players join.

## Quick start

The addon ships with four example tests in `lua/devtest/tests/`. In the server console:

```
devtest_run example_*
```

Then open `garrysmod/data/devtest/result.txt`. A run of three names, one of which does not
exist, looks like this:

```
2026-12-07 16:01:41 run: fx_ok fx_bad nope
== fx_ok
  ok   fine
PASS fx_ok (1/1 checks ok, 0.0s)
== fx_bad
  FAIL broken  -> expected
FAIL fx_bad (0/1 checks ok, 0.0s)
!! unknown test nope
SUMMARY pass=1 fail=1 error=0 timeout=0 aborted=0 skip=0 unknown=1
```

(This output was produced by the real runner under the offline test environment.)

## Writing tests

Create a file in `lua/devtest/tests/` of **any** addon. GMod merges the `lua/` folders of
all addons, so your gamemode or addon can keep its own tests next to its code, and the
runner will find them.

```lua
-- garrysmod/addons/my_addon/lua/devtest/tests/shop.lua
DEVTEST.Register("shop_price_table", function(t)
	t.check("every item has a price", MyShop.Items.pistol.price > 0, MyShop.Items.pistol.price)
	t.check("prices are whole numbers", MyShop.Items.pistol.price % 1 == 0)
end, { description = "Shop price table is sane" })

-- Asynchronous: return DEVTEST.ASYNC and call t.done() when finished.
DEVTEST.Register("shop_buy_with_bot", function(t)
	local bot = player.CreateNextBot("shop_test")
	MyShop.GiveMoney(bot, 100)
	MyShop.Buy(bot, "pistol")
	timer.Simple(0.5, function()
		t.check("bot got the pistol", bot:HasWeapon("weapon_pistol"))
		t.check("money was taken", MyShop.GetMoney(bot) == 100 - MyShop.Items.pistol.price, MyShop.GetMoney(bot))
		bot:Kick("test done")
		t.done()
	end)
	return DEVTEST.ASYNC
end, { timeout = 20 })
```

(`MyShop` stands for your own code.)

### API

| Call | What it does |
|---|---|
| `DEVTEST.Register(name, fn, opts)` | Registers a test. `name` uses letters, digits and `_`. `opts.timeout` (seconds) and `opts.description` are optional. Registering the same name again replaces the test. |
| `t.check(label, ok, detail)` | Records a check. A failed check makes the test `FAIL`; `detail` is printed next to it. Returns `ok`. |
| `t.log(...)` | Writes a line to the result. |
| `t.fail(message)` | A failed check without a condition. |
| `t.skip(reason)` | Marks the test `SKIP` (unless a check failed). |
| `t.done()` | Ends an asynchronous test. Calls after the test has ended are ignored. |
| `DEVTEST.ASYNC` | Return this from a test that finishes later. |
| `DEVTEST.OnBegin(id, fn(name))` | Runs before every test. `fn = nil` removes it. |
| `DEVTEST.OnFinish(id, fn(name, status, seconds, log))` | Runs after every test. `log` writes to the result. |
| `DEVTEST.Run({names})`, `DEVTEST.Abort(name)` | Start or stop from Lua. |

A test ends with one of these statuses: `PASS`, `FAIL` (a check failed), `SKIP`, `ERROR`
(a Lua error; the message and the test's own stack frames are written), `TIMEOUT`,
`ABORTED`. Names that match no test are listed as `!! unknown test`.

`examples/sv_devtest_bot_guard.lua` shows a hook that warns when a test leaves bots behind.
Copy it into your own `lua/autorun/server/` if you want it.

## Running tests

| From | How |
|---|---|
| Server console | `devtest_run name1 name2`, `devtest_run net_*`, `devtest_list`, `devtest_status`, `devtest_abort [name]` (console only; players cannot use them) |
| A file | Write names separated by spaces to `garrysmod/data/devtest/run.txt`. The server picks it up within a second and deletes it. |
| PowerShell | `./tools/Invoke-Devtest.ps1 -DataDir C:\srcds\garrysmod\data -Tests 'example_*'` |
| bash | `tools/devtest.sh /srv/srcds/garrysmod/data 'example_*'` (`DEVTEST_TIMEOUT=120` changes the wait) |

Files in `garrysmod/data/devtest/`:

| File | Who writes it | Meaning |
|---|---|---|
| `run.txt` | you | Test names to run. Written during a run, it waits until the run is over. |
| `result.txt` | runner | Result of the last run. Overwritten by each run. |
| `busy.txt` | runner | Exists while a test is running and names it. |
| `abort.txt` | you | Stops the running test. Empty stops whatever runs; a name stops only that test. |

After writing a result the runner waits 2.5 s before it picks up the next `run.txt`, so
whoever asked for the last run can read the result before it is overwritten. The helper
scripts only accept a result whose first line names their own request.

## Configuration

Set these from your own server-side Lua after the runner has loaded (for example in
`timer.Simple(0, ...)` in an autorun file):

| Setting | Default | Meaning |
|---|---|---|
| `DEVTEST.Config.DefaultTimeout` | `300` | Seconds a test may run without its own `timeout` |
| `DEVTEST.Config.DataDir` | `"devtest"` | Folder in `garrysmod/data/` |
| `DEVTEST.Config.TestDir` | `"devtest/tests"` | Folder in `lua/` that is searched for test files |
| `DEVTEST.Config.ResultGrace` | `2.5` | Seconds between writing a result and picking up the next request |
| `DEVTEST.Config.PollInterval` | `1` | Seconds between checks of `run.txt` and `abort.txt` (read when the runner starts) |
| ConVar `devtest_allow_listen` | `0` | `1` lets the runner start on a listen server |

## Limits and things to know

- A timeout or abort only stops the **runner** from waiting. Timers or hooks the test
  started keep running; clean up in the test itself or in an `OnFinish` hook.
- Tests run inside your live development server and can change its state (money, database
  rows, entities). Write them so they clean up, or use a separate test server.
- Tests removed from a file stay registered until the server restarts.
- One result file is shared. If several tools request runs at the same time, the runs are
  queued, but only the most recent result is kept on disk.

## Testing this project

```sh
luajit tests/runner_test.lua     # runner logic against a fake GMod API (67 checks)
bash tests/tools_test.sh         # tools/devtest.sh (10 checks)
pwsh tests/tools_test.ps1        # tools/Invoke-Devtest.ps1 (10 checks; also works in Windows PowerShell 5.1)
```

`tests/fake_gmod.lua` is a small fake of the parts of the GMod API the runner uses, with a
clock that only moves when the test says so. The runner and the example tests are loaded
from their real files. The helper-script tests play the server's part and answer with a
result produced by the real runner (`tests/make_result.lua`).

## What has been verified

Verified on 2026-12-07 on Windows 10 with LuaJIT 2.1 (git bash, PowerShell 7 and Windows
PowerShell 5.1). The same three test suites also pass in GitHub Actions (Ubuntu, LuaJIT from
apt, bash, PowerShell 7):

- Runner logic against the fake API, 67 checks: order of tests and runs, requests that
  arrive during a run, timeouts, abort by name, Lua errors, failed checks, skips, unknown
  names, wildcards, duplicates, 2000 tests in one run, broken test files, reloading of
  edited files, hooks and broken hooks, console commands refused to players, the
  dedicated/listen server guard, and the four example tests.
- Both helper scripts, 10 checks each: exit codes for pass, fail, unknown test and no
  answer; ignoring a result that belongs to another request; refusing names with other
  characters.

Not verified yet:

- **A run on a real Garry's Mod server.** The fake API may differ from the real one, for
  example in how `file.Find` lists `lua/` files across addons, or how bots behave.
- Linux servers, and `tools/devtest.sh` on macOS.

## How this was made

This runner comes from the in-game test runner of a private Garry's Mod gamemode project.
In that project the author decided what to build, the code was written with AI coding
assistants, and each game system got automatic tests run through this runner on a
development server. The author ran the server, checked the results and recorded them.
The design details of the runner (one test at a time, cutting off tests that hang,
tracking bots, recording side effects instead of undoing them) came out of that work
with the assistants.

This public version was rewritten and generalized by Claude (Anthropic's AI model, in
Claude Code) at the author's request: the gamemode-specific parts were removed, and the
registration API, wildcards, hooks, helper scripts, offline tests and this README were
written. The author set the requirements for the public version (no gamemode
dependencies, tests and examples included, an honest list of what is and is not verified)
and decides what is published. The verification listed above was run by Claude; no person has run this
version on a real server yet.

## License

[MIT](LICENSE)
