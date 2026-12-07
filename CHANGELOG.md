# Changelog

## 0.1.0 — 2026-12-07

First public version, rewritten from the in-game test runner of a private gamemode project.

- Test registration by name (`DEVTEST.Register`), one test at a time, per-test timeouts.
- Requests through `data/devtest/run.txt` or the `devtest_run` console command; wildcards.
- `abort.txt` and `devtest_abort` to stop a running test.
- `OnBegin` / `OnFinish` hooks; example bot guard hook.
- Result file with per-test status lines and a `SUMMARY` line.
- Helper scripts for PowerShell and bash.
- Offline tests with a fake GMod API.

Not yet run on a real Garry's Mod server.
