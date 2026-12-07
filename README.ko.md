# gmod-devtest-runner

[English](README.md)

Garry's Mod **개발 서버**에서 쓰는 작은 시험 실행기입니다. Lua로 시험을 등록해 두면, 서버가
시험을 **한 번에 하나씩** 돌리고 결과를 글 파일로 남깁니다. 시간 초과도 걸려 있습니다. 실행은
서버 콘솔에서 할 수도 있고, 게임 밖에서 파일에 시험 이름을 적어서 할 수도 있습니다. 파일로
하면 스크립트, CI, AI 코딩 에이전트가 콘솔을 직접 치지 않고도 게임 안 검사를 돌리고 결과를
읽을 수 있습니다.

> **상태: 0.1.0, 초기 버전.** 동작은 오프라인 시험으로 확인했지만([검증한 범위](#검증한-범위)),
> 공개용으로 다시 만든 이 버전은 **아직 실제 Garry's Mod 서버에서 돌려 보지 않았습니다.**
> 써 보고 문제가 있으면 알려 주세요.

## 왜 만들었나

어떤 버그는 실제 엔진 안에서만 보입니다. 엔티티, 봇, 타이머, 네트워크, DB 같은 것들입니다.
게임 밖 단위 시험으로는 못 잡고, 콘솔에 손으로 명령을 치는 건 매번 똑같이 반복하기 어렵습니다.
이 실행기는 그 중간에 있습니다. 시험은 서버 안에서 도는 평범한 Lua 함수이고, 실행 요청과
결과는 보통 파일처럼 쓰고 읽으면 됩니다.

## 기능

- 시험은 Lua 파일에서 이름으로 등록합니다. 실행 요청은 이름으로 시험을 **고르기만** 하고,
  밖에서 받은 코드를 실행하지 않습니다.
- 한 번에 하나만 돌립니다. 타이머나 봇을 기다리는 비동기 시험도 겹치지 않습니다.
- 시험마다 시간 초과(기본 300초)가 있고, 멈춘 시험은 abort 파일로 끊을 수 있습니다.
- 실행할 때마다 시험 파일을 다시 읽어서, 고친 내용이 서버 재시작 없이 바로 반영됩니다.
- 와일드카드: `net_*`는 `net_`로 시작하는 시험 전부, `*`는 전체를 돌립니다.
- `OnBegin` / `OnFinish` 훅으로 모든 시험에 공통으로 걸 검사를 넣을 수 있습니다(예: "봇을 남기지 않았나").
- 결과 파일에는 시험마다 상태 한 줄과, 스크립트가 읽기 쉬운 `SUMMARY` 줄이 들어갑니다.
- PowerShell과 bash용 도우미 스크립트가 있습니다. 실행을 요청하고, 기다렸다가 결과를 출력하고,
  종료 코드(0 통과, 1 실패, 2 결과 없음)를 돌려줍니다.
- 의존성이 없습니다. 일반 Lua 5.1이라 어떤 게임모드에서도 씁니다.

## 필요한 것

- Garry's Mod **전용 서버**(srcds). 리슨 서버(게임 클라이언트로 연 서버)에서는 `devtest_allow_listen 1`을
  켜지 않으면 시작하지 않습니다.
- 이 프로젝트의 오프라인 시험을 돌리려면 [LuaJIT](https://luajit.org/) 2.1, bash, PowerShell 5.1 또는 7.

## 설치

이 저장소를 서버의 `garrysmod/addons/` 폴더에 넣습니다. 폴더 이름은 소문자로 둡니다.

```sh
cd garrysmod/addons
git clone https://github.com/anjaeyong0000-maker/gmod-devtest-runner.git
```

ZIP으로 받았다면 `garrysmod/addons/gmod-devtest-runner/`에 풀면 됩니다. 서버를 다시 켜면 콘솔에
이렇게 나옵니다.

```
[devtest] gmod-devtest-runner 0.1.0 ready. Write test names to data/devtest/run.txt or use devtest_run <names>
```

**개발 서버에만 설치하세요.** 콘솔 명령을 추가하고, 예제 시험은 봇을 만듭니다. 플레이어가 들어오는
서버용이 아닙니다.

## 빠르게 써 보기

`lua/devtest/tests/`에 예제 시험 4개가 들어 있습니다. 서버 콘솔에서:

```
devtest_run example_*
```

그다음 `garrysmod/data/devtest/result.txt`를 열어 봅니다. 이름 셋을 돌렸고 그중 하나가 없는
이름일 때 결과는 이렇습니다.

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

(이 출력은 오프라인 시험 환경에서 실제 실행기가 만든 것입니다.)

## 시험 쓰기

**아무 애드온**의 `lua/devtest/tests/` 폴더에 파일을 만듭니다. GMod는 모든 애드온의 `lua/` 폴더를
하나로 합쳐서 보기 때문에, 게임모드나 애드온이 자기 코드 옆에 시험을 두면 실행기가 찾아냅니다.

```lua
-- garrysmod/addons/my_addon/lua/devtest/tests/shop.lua
DEVTEST.Register("shop_price_table", function(t)
	t.check("every item has a price", MyShop.Items.pistol.price > 0, MyShop.Items.pistol.price)
	t.check("prices are whole numbers", MyShop.Items.pistol.price % 1 == 0)
end, { description = "Shop price table is sane" })

-- 비동기: DEVTEST.ASYNC를 돌려주고, 끝나면 t.done()을 부릅니다.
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

(`MyShop`은 여러분 코드를 가리키는 자리입니다.)

### API

| 호출 | 하는 일 |
|---|---|
| `DEVTEST.Register(name, fn, opts)` | 시험을 등록합니다. 이름은 영문자, 숫자, `_`만 씁니다. `opts.timeout`(초)과 `opts.description`은 선택입니다. 같은 이름으로 다시 등록하면 바뀝니다. |
| `t.check(label, ok, detail)` | 검사 하나를 기록합니다. 하나라도 틀리면 시험은 `FAIL`이고, `detail`이 옆에 찍힙니다. `ok`를 그대로 돌려줍니다. |
| `t.log(...)` | 결과에 한 줄 씁니다. |
| `t.fail(message)` | 조건 없이 실패 하나를 기록합니다. |
| `t.skip(reason)` | 시험을 `SKIP`으로 표시합니다(틀린 검사가 없을 때). |
| `t.done()` | 비동기 시험을 끝냅니다. 시험이 이미 끝난 뒤의 호출은 무시합니다. |
| `DEVTEST.ASYNC` | 나중에 끝나는 시험이 돌려주는 값입니다. |
| `DEVTEST.OnBegin(id, fn(name))` | 시험마다 시작 전에 돕니다. `fn`에 nil을 주면 지웁니다. |
| `DEVTEST.OnFinish(id, fn(name, status, seconds, log))` | 시험마다 끝난 뒤 돕니다. `log`로 결과에 쓸 수 있습니다. |
| `DEVTEST.Run({names})`, `DEVTEST.Abort(name)` | Lua에서 실행하거나 멈춥니다. |

시험은 이 상태 중 하나로 끝납니다: `PASS`, `FAIL`(틀린 검사가 있음), `SKIP`, `ERROR`(Lua 오류.
오류 내용과 시험 쪽 호출 위치를 적습니다), `TIMEOUT`, `ABORTED`. 맞는 시험이 없는 이름은
`!! unknown test`로 적힙니다.

`examples/sv_devtest_bot_guard.lua`는 시험이 봇을 남기고 끝나면 경고하는 훅 예제입니다. 쓰려면 자기
애드온의 `lua/autorun/server/`에 복사하세요.

## 실행하는 방법

| 어디서 | 어떻게 |
|---|---|
| 서버 콘솔 | `devtest_run 이름1 이름2`, `devtest_run net_*`, `devtest_list`, `devtest_status`, `devtest_abort [이름]` (서버 콘솔 전용. 플레이어는 못 씁니다) |
| 파일 | `garrysmod/data/devtest/run.txt`에 이름을 띄어 써서 저장합니다. 서버가 1초 안에 읽고 지웁니다. |
| PowerShell | `./tools/Invoke-Devtest.ps1 -DataDir C:\srcds\garrysmod\data -Tests 'example_*'` |
| bash | `tools/devtest.sh /srv/srcds/garrysmod/data 'example_*'` (`DEVTEST_TIMEOUT=120`으로 기다리는 시간을 바꿉니다) |

`garrysmod/data/devtest/`의 파일:

| 파일 | 누가 쓰나 | 뜻 |
|---|---|---|
| `run.txt` | 사용자 | 돌릴 시험 이름. 실행 중에 쓰면 지금 실행이 끝날 때까지 기다립니다. |
| `result.txt` | 실행기 | 마지막 실행 결과. 실행할 때마다 덮어씁니다. |
| `busy.txt` | 실행기 | 시험이 도는 동안에만 있고, 도는 시험 이름이 적혀 있습니다. |
| `abort.txt` | 사용자 | 도는 시험을 멈춥니다. 비어 있으면 지금 도는 시험을, 이름이 있으면 그 시험만 멈춥니다. |

실행기는 결과를 쓰고 나서 2.5초 동안 다음 `run.txt`를 집지 않습니다. 앞 실행을 요청한 쪽이 결과를
덮어쓰이기 전에 읽을 수 있게 하려는 것입니다. 도우미 스크립트는 첫 줄에 자기 요청이 적힌 결과만
받아들입니다.

## 설정

실행기가 읽힌 뒤에 서버 쪽 Lua에서 바꿉니다(예: autorun 파일 안의 `timer.Simple(0, ...)`).

| 설정 | 기본값 | 뜻 |
|---|---|---|
| `DEVTEST.Config.DefaultTimeout` | `300` | `timeout`을 따로 주지 않은 시험의 제한 시간(초) |
| `DEVTEST.Config.DataDir` | `"devtest"` | `garrysmod/data/` 안의 폴더 |
| `DEVTEST.Config.TestDir` | `"devtest/tests"` | 시험 파일을 찾는 `lua/` 안의 폴더 |
| `DEVTEST.Config.ResultGrace` | `2.5` | 결과를 쓴 뒤 다음 요청을 집기까지 기다리는 시간(초) |
| `DEVTEST.Config.PollInterval` | `1` | `run.txt`와 `abort.txt`를 확인하는 간격(초). 실행기가 시작할 때 읽습니다 |
| ConVar `devtest_allow_listen` | `0` | `1`이면 리슨 서버에서도 시작합니다 |

## 한계와 알아 둘 것

- 시간 초과나 abort는 **실행기**가 기다리기를 그만두는 것뿐입니다. 시험이 걸어 둔 타이머나 훅은
  계속 돕니다. 시험 안이나 `OnFinish` 훅에서 정리하세요.
- 시험은 지금 켜져 있는 개발 서버 안에서 돌기 때문에 서버 상태(돈, DB 줄, 엔티티)를 바꿀 수 있습니다.
  시험이 스스로 정리하게 쓰거나, 시험용 서버를 따로 두세요.
- 파일에서 지운 시험은 서버를 다시 켤 때까지 등록된 채로 남습니다.
- 결과 파일은 하나입니다. 여러 도구가 동시에 요청하면 실행은 차례로 되지만, 디스크에는 마지막
  결과만 남습니다.

## 이 프로젝트 시험 돌리기

```sh
luajit tests/runner_test.lua     # 가짜 GMod API로 실행기 동작 확인 (검사 67개)
bash tests/tools_test.sh         # tools/devtest.sh (검사 10개)
pwsh tests/tools_test.ps1        # tools/Invoke-Devtest.ps1 (검사 10개, Windows PowerShell 5.1에서도 돕니다)
```

`tests/fake_gmod.lua`는 실행기가 쓰는 GMod API 일부를 흉내 낸 작은 가짜 환경입니다. 시계는 시험이
움직일 때만 갑니다. 실행기와 예제 시험은 실제 파일을 그대로 읽습니다. 도우미 스크립트 시험은 서버
역할을 대신하고, 실제 실행기가 만든 결과(`tests/make_result.lua`)로 답합니다.

## 검증한 범위

2026-12-07, Windows 10, LuaJIT 2.1(git bash, PowerShell 7, Windows PowerShell 5.1)에서 확인했습니다. 같은 시험 세 묶음이 GitHub Actions(Ubuntu,
apt로 설치한 LuaJIT, bash, PowerShell 7)에서도 통과합니다.

- 가짜 API 위에서 실행기 동작 67개: 시험·실행 순서, 실행 중에 들어온 요청, 시간 초과, 이름으로
  멈추기, Lua 오류, 틀린 검사, 건너뛰기, 없는 이름, 와일드카드, 중복, 한 번에 시험 2000개, 깨진 시험
  파일, 고친 파일 다시 읽기, 훅과 오류 나는 훅, 플레이어의 콘솔 명령 거부, 전용/리슨 서버 구분,
  예제 시험 4개.
- 도우미 스크립트 두 개, 각각 10개: 통과·실패·없는 시험·응답 없음의 종료 코드, 다른 요청의 결과를
  무시하는지, 다른 문자가 섞인 이름을 거부하는지.

아직 확인하지 않은 것:

- **실제 Garry's Mod 서버에서 돌려 보기.** 가짜 API는 진짜와 다를 수 있습니다. 예를 들어 여러
  애드온에 걸친 `lua/` 파일을 `file.Find`가 어떻게 보여 주는지, 봇이 어떻게 움직이는지.
- 리눅스 서버, macOS에서의 `tools/devtest.sh`.

## 어떻게 만들었나

이 실행기는 비공개 Garry's Mod 게임모드 프로젝트에서 쓰던 게임 안 시험 실행기에서 나왔습니다.
그 프로젝트에서 무엇을 만들지는 작성자가 정했고, 코드는 AI 코딩 도구로 썼습니다. 게임 시스템마다
자동 시험을 두고 개발 서버에서 이 실행기로 돌렸습니다. 서버를 켜고 결과를 확인해 기록한 것은
작성자입니다. 실행기의 세부 설계(시험은 하나씩, 멈춘 시험 끊기, 봇 추적, 부작용은 되돌리지 않고
기록만)는 그 작업을 AI 도구와 함께 하면서 나왔습니다.

이 공개 버전은 작성자의 요청으로 Claude(Anthropic의 AI 모델, Claude Code)가 다시 짜고 범용으로
바꿨습니다. 게임모드에 묶인 부분을 빼고, 등록 API, 와일드카드, 훅, 도우미 스크립트, 오프라인 시험,
이 README를 새로 썼습니다. 공개 버전의 요구 사항(게임모드 의존성 없음, 시험과 예제 포함, 확인한
것과 안 한 것을 솔직하게 적기)은 작성자가 정했고, 무엇을 공개할지도 작성자가 결정합니다. 위
검증은 Claude가 돌렸고, 아직 사람이 이 버전을 실제 서버에서 돌려 본 적은 없습니다.

## 라이선스

[MIT](LICENSE)
