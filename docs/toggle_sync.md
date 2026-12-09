# 토글 동기화기 (toggle_sync)

## 1. 하는 일

- 입력: `clk_src`, `rst_src_n`, `pulse_src`(src 도메인) / `clk_dst`, `rst_dst_n`(dst 도메인)
- 출력: `pulse_dst`(clk_dst에 동기된 펄스)
- 리셋: 두 도메인 모두 리셋 동기화기(`reset_sync`)를 거친 비동기 리셋, active low. 인가는 바로, 해제는 clk 에지에 맞춰 한다.
  - `rst_src_n = 0`: `tog_src = 0`
  - `rst_dst_n = 0`: sync_2ff 내부 FF = 0, `tog_dly = 0` → `tog_sync = 0` → `pulse_dst = 0`
- 전제: `pulse_src`는 clk_src 1클럭만 1이어야 한다. 1개를 보내는데 `pulse_src`가 1인 동안 clk_src 상승 에지가 2번 지나가면 2번으로 인식되어 토글이 두 번 이루어진다. 그 사이 clk_dst 상승 에지가 없으면 2FF는 토글 전과 같은 값을 캡처해서 인식되지 않는다.

### 동작
- `tog_src`(FF, clk_src): 리셋이 아닐 때 clk_src 상승 에지에서 `pulse_src = 1`이면 토글
- `tog_sync`: `tog_src`를 sync_2ff로 clk_dst 도메인에 넘긴 값
- `tog_dly`(FF, clk_dst): 리셋이 아닐 때 clk_dst 상승 에지마다 `tog_sync`를 받음
- `pulse_dst`(조합): `tog_dly ^ tog_sync`

`pulse_src`가 clk_src 에지에 잡히면 `tog_src`가 토글하고, 이 토글이 2FF를 거쳐 `tog_sync`도 토글한다. `tog_dly`는 아직 이전 값이라 둘이 달라져 `pulse_dst = 1`이 된다. 다음 clk_dst 에지에 `tog_dly`가 `tog_sync` 값을 받고, 새 토글이 없으면 둘이 같아져 `pulse_dst = 0`이 된다. 그래서 `pulse_dst`는 clk_dst 1클럭 폭이다.

### 한계
- 2FF가 clk_dst 에지에서 잡기 전에 src 펄스가 두 번 들어오면 `tog_src`가 두 번 토글해 원래 값으로 돌아온다.
- 토글이 clk_dst 에지마다 연속으로 잡히면 `tog_sync`는 계속 토글하고 `tog_dly`는 한 에지 늦게 따라 토글한다. 그래서 `pulse_dst`가 펄스로 나뉘지 않고 여러 클럭 동안 1을 유지한다. 펄스로 받으려면 입력 펄스 사이에 간격을 둔다.
  - 간격은 2·Tdst + setup + hold보다 길어야 한다. 첫 토글이 가장 늦게 잡히는 경우(k번째 에지의 setup에 도착해 이전 값으로 안정되고 k+1번째 에지에 잡힘)까지 setup + Tdst + hold, 두 번째 토글이 k+2번째 에지에 잡히지 않으려면 그 에지의 hold 이후에 와야 해서 Tdst가 더 필요하다.
- dst에서 src로 돌아가는 신호가 없어서 전달 완료는 모르고 전달만 한다. 수신 확인이 필요하면 핸드셰이크가 있어야 한다.
- `rst_dst_n`만 리셋하면 가짜 펄스가 생기므로, `tog_src`까지 0으로 만들도록 두 리셋을 동시에 건다.
- 칩에서는 리셋 스큐가 생길 수 있다. 리셋이 일찍 도착한 FF는 0이 되고 늦게 도착한 FF는 1을 유지하면, 늦은 쪽이 0이 될 때까지 XOR로 `pulse_dst`에 잠깐 글리치가 생긴다.

## 2. 구조를 고른 이유

- src의 1클럭 펄스를 sync_2ff로 바로 넘기면, 펄스가 clk_src에 동기라 두 클럭의 주기 비율에 따라 clk_dst 상승 에지에 캡처되지 않을 수 있다.
- 토글을 쓰면 펄스가 내려가도 `tog_src`가 레벨로 남아 있어 clk_dst에서 한 번은 캡처할 수 있다.
- 메타스터빌리티로 놓친 경우도 다르다. 펄스를 바로 넘기면 다음 에지에 펄스가 그대로 있지 않지만, 토글은 `tog_src`가 토글한 상태로 남아 있어 다음 에지에서 토글된 값을 보고 펄스가 1번 왔다는 것을 알 수 있다.
- 대신 dst가 캡처하기 전에 펄스가 여러 번 오면 그 횟수만큼 토글한다. 2번이면 원래 값으로 돌아와 아무것도 전달되지 않고, 3번이면 1번 토글한 것과 같아 1개로 인식된다.
- 2FF에 최소 한 번 잡히려면 펄스 폭(토글이면 토글 사이 간격)이 clk_dst 기준 setup + Tdst + hold보다 길어야 한다(Tdst: clk_dst 주기). 0번째든 1번째든 한 상승 에지의 setup 전에 도착해 hold까지 유지되어야 하기 때문이다. 1절 한계의 2·Tdst + setup + hold는 `pulse_dst`가 합쳐지지 않게 하는 조건이다.

## 3. 타이밍

`tog_src`는 `pulse_src`가 처음 만나는 clk_src 상승 에지 직후 토글한다(리셋 뒤 0에서 시작하면 1).

### 예측표

| 받는 쪽 에지 | tog_src | sync_2ff 내부 ff1 | tog_sync | tog_dly | pulse_dst |
|---|---|---|---|---|---|
| D1 | 0 | 0 | 0 | 0 | 0 |
| D2 | 1 | 1 | 0 | 0 | 0 |
| D3 | 1 | 1 | 1 | 0 | 1 |
| D4 | 1 | 1 | 1 | 1 | 0 |
| D5 | 1 | 1 | 1 | 1 | 0 |

- `tog_src` 토글 뒤 1번째 clk_dst 에지 직후 `ff1`, 2번째 에지 직후 `tog_sync`가 새 값이 된다. 2번째 에지에서 `tog_sync`가 토글한 경우에만 `tog_dly`와 달라져 `pulse_dst = 1`, 3번째 에지 직후 `tog_dly`가 따라와 `pulse_dst = 0`이다.
- `ff1`이 메타스터빌리티로 이전 값으로 안정되면 바뀐 값은 다음 clk_dst 상승 에지에 잡혀서 위 순서가 모두 1에지씩 늦어진다.

### 리셋 해제
reset_sync는 해제 뒤 1번째 에지 직후 reset_sync 내부 `ff1`이 1을 받고, 2번째 에지 직후 reset_sync 내부 `ff2`(출력 `rst_*_n_sync`)가 1이 된다. (4·5절의 `ff1`은 sync_2ff 내부 `ff1`이다.) 이 신호가 2번째 에지 직후 출발하므로 다음 상승 에지에서 해제가 보이고, 3번째 상승 에지부터 입력을 받는다.

## 4. TB

- `check_pulse(exp)`: 기대 `pulse_dst`와 실제 값을 비교한다. 다르면 `err`를 올리고 에러를 출력한다.
- `check_cnt(exp_sent, exp_recv)`: 기대 `sent`·`recv`를 실제 값과 비교해, 보낸 수와 받은 수가 맞는지 확인한다.
- `sent`: clk_src 상승 에지에서 `pulse_src = 1`이면 +1 / `recv`: clk_dst 상승 에지에서 `pulse_dst = 1`이면 +1
- 시나리오: 리셋, 0→1 전달, 1→0 전달, 펄스 여러 번, `pulse_src` 2번 연속(간격 위반), 전송 중 리셋, dst만 리셋
- 내부 신호는 따로 비교하지 않는다. 내부 신호가 틀리면 출력에 나타나므로 입출력 포트로만 확인한다.

### TB 확인 목록

| 무엇 | 조건 | 기대 결과 |
|---|---|---|
| 리셋 | `rst_src_n = 0`, `rst_dst_n = 0` | 비동기 인가 즉시 `rst_src_n_sync`, `rst_dst_n_sync`, `tog_src`, `ff1`, `tog_sync`, `tog_dly`, `pulse_dst` = 0 |
| 리셋 동기 해제 | 두 리셋 0→1 후 대기 | 각 도메인 2번째 클럭 에지에 `rst_*_n_sync = 1` (3번째 에지부터 입력 샘플링 가능) |
| 0→1 전달 | 양쪽 리셋 해제 완료 후 `tog_src = 0`에서 `pulse_src` 1클럭 | `tog_src = 1`. 변화 후 1번째 clk_dst 에지에 `ff1 = 1`, 2번째에 `tog_sync = 1`, `pulse_dst = 1`, 3번째에 `tog_dly = 1`, `pulse_dst = 0` |
| 1→0 전달 | `tog_src = 1`에서 `pulse_src` 1클럭 | 위와 같은 에지 순서로 0이 전달되고 `pulse_dst`는 clk_dst 1클럭 동안 1 |
| 여러 번 전송 | 간격 조건을 지킨 `pulse_src` N개 | 받은 `pulse_dst` 수 = N |
| 간격 위반 | `pulse_src`를 clk_src 2클럭 동안 1로 유지(245, 255ns 두 번 토글, 그 사이 clk_dst 에지 없음) | `ff1`, `tog_sync` 변화 없음, `pulse_dst = 0`. 두 이벤트 모두 유실 |
| 전송 중 양쪽 리셋 | `ff1 != tog_sync`일 때 두 리셋 모두 0 | 즉시 모든 값 0, 리셋 해제 후 4번째 clk_dst 에지(동기 해제 2에지 + sync 2에지) 이후에도 `pulse_dst` 없음 |
| dst만 리셋 | `tog_src = 1` 상태에서 `rst_dst_n`만 0 후 해제 | 새 `pulse_src` 없이 해제 후 4번째 clk_dst 에지(`rst_dst_n_sync = 1` 후 2번째 에지)에 `pulse_dst = 1` (가짜 펄스) |

확인 못 하는 것:
- 메타스터빌리티로 인한 1에지 추가 지연과 MTBF. 메타스터빌리티는 시뮬레이션으로 만들 수 없다.
- 비동기 리셋 해제의 recovery/removal. 합성한 뒤 STA 리포트로 확인한다.

### TB 시나리오

- clk_src posedge: 5, 15, 25, … ns / clk_dst posedge: 12.5, 37.5, 62.5, … ns
- TB는 `pulse_dst`와 보낸 수·받은 수(`sent`, `recv`)만 비교. 내부 신호(`rst_*_n_sync`, `tog_src`, `ff1`, `tog_sync`, `tog_dly`) 값은 파형으로 확인.
- 확인 시각은 파형을 보는 시각이고, TB의 `check_pulse`는 그중 일부 시각에서만 비교한다.

| 단계 | 입력 변경 시각 | 입력 변경 | 확인 시각 | 확인할 값 |
|---|---|---|---|---|
| 1 | 0ns | `rst_src_n = 0`, `rst_dst_n = 0` | 20ns | `rst_src_n_sync`, `rst_dst_n_sync`, `tog_src`, `ff1`, `tog_sync`, `tog_dly`, `pulse_dst` = 0 |
| 2 | 20ns | 두 리셋 1 (동기 해제 대기) | 70ns | `rst_src_n_sync = 1`(35ns), `rst_dst_n_sync = 1`(62.5ns), 내부·출력 모두 0 |
| 3 | 70ns | `pulse_src = 1` | 80ns | `tog_src = 1` (75ns), `pulse_dst = 0` |
| 4 | 80ns | `pulse_src = 0` | 100ns | `ff1 = 1` (87.5ns), `tog_sync = 0`, `pulse_dst = 0` |
| 5 | - | - | 130ns | `tog_sync = 1` (112.5ns), `tog_dly = 0`, `pulse_dst = 1` |
| 6 | 130ns | `pulse_src = 1` | 140ns | `tog_src = 0`(135ns), `ff1 = 0`, `tog_sync = 1`, `tog_dly = 1`(137.5ns), `pulse_dst = 0` |
| 7 | 140ns | `pulse_src = 0` | 170ns | `tog_sync = 0` (162.5ns), `tog_dly = 1`, `pulse_dst = 1` |
| 8 | - | - | 190ns | `tog_dly = 0` (187.5ns), `pulse_dst = 0` |
| 9 | 200ns | `pulse_src = 1` | 210ns | `tog_src = 1` (205ns), `pulse_dst = 0` |
| 10 | 210ns | `pulse_src = 0` | 230ns | `ff1 = 1` (212.5ns), `tog_sync = 0`, `pulse_dst = 0` |
| 11 | - | - | 240ns | `tog_sync = 1` (237.5ns), `tog_dly = 0`, `pulse_dst = 1` |
| 12 | 240ns | `pulse_src = 1` (260ns까지 유지, 이벤트 2개) | 250ns | `tog_src = 0` (245ns) |
| 13 | 260ns | `pulse_src = 0` | 270ns | `tog_src = 1`(255ns), `ff1 = 1`, `tog_sync = 1`, `tog_dly = 1`(262.5ns), `pulse_dst = 0` |
| 14 | - | - | 300ns | `pulse_dst = 0`, `sent = 5`, `recv = 3` |
| 15 | 300ns | `rst_dst_n = 0` | 320ns | `tog_src = 1`, `rst_dst_n_sync`, `ff1`, `tog_sync`, `tog_dly`, `pulse_dst` = 0 |
| 16 | 320ns | `rst_dst_n = 1` | 370ns | `rst_dst_n_sync = 1`(362.5ns), `ff1 = 0`, `tog_sync = 0`, `pulse_dst = 0` |
| 17 | - | - | 400ns | `ff1 = 1` (387.5ns), `tog_sync = 0`, `pulse_dst = 0` |
| 18 | - | - | 420ns | `tog_sync = 1` (412.5ns), `tog_dly = 0`, `pulse_dst = 1` (가짜 펄스) |
| 19 | - | - | 450ns | `tog_dly = 1` (437.5ns), `pulse_dst = 0` |
| 20 | 450ns | `pulse_src = 1` | 460ns | `tog_src = 0` (455ns) |
| 21 | 460ns | `pulse_src = 0` | 465ns | `ff1 = 0`, `tog_sync = 1` (462.5ns) |
| 22 | 470ns | 두 리셋 0 | 500ns | `rst_src_n_sync`, `rst_dst_n_sync`, `tog_src`, `ff1`, `tog_sync`, `tog_dly`, `pulse_dst` = 0 |
| 23 | 500ns | 두 리셋 1 | 600ns | `rst_*_n_sync = 1`, 나머지 내부·출력 0 (동기 해제 537.5ns 후 2번째 에지 587.5ns 이후에도 `pulse_dst` 없음), `sent = 6`, `recv = 4` |

## 5. 결과

- 시나리오 23단계 PASS(err=0, 600ns). lint, 합성 체크도 통과.
- 300ns: `sent = 5`, `recv = 3`. 간격 위반 2건(245, 255ns)은 clk_dst 상승 에지 두 개 사이에 `pulse_src`가 2번 와서 토글 2번으로 원래 값이 되어 유실.
- 420ns: dst만 리셋한 뒤 새 `pulse_src` 없이 가짜 펄스 발생. dst만 리셋하면 `ff1`, `tog_sync`, `tog_dly`는 0이 되지만 `tog_src = 1`이 남아 있다. 해제 뒤 `rst_dst_n_sync = 1`이 된 다음 clk_dst 에지에 `ff1`이 1을 잡고, 그다음 에지 직후 `tog_sync = 1`이 되어 `tog_dly = 0`과 XOR로 1클럭 가짜 펄스가 나온다.
- 600ns: `sent = 6`, `recv = 4`. 받은 4개 = 정상 전달 3 + 가짜 펄스 1, 못 받은 3개 = 간격 위반 2 + 전송 중 리셋 1. 전송 중 리셋은 455ns 이벤트가 `ff1`까지만 가고 `tog_sync`로 넘어가기 전에 470ns 리셋으로 모두 0이 된 경우다.

### 리셋을 바꾼 과정
- 처음에는 모두 동기 리셋으로 PASS했다.
- sync_2ff를 비동기 리셋으로 바꾸자 마지막 `check_cnt`에서 `recv` 기대값보다 2 많아 FAIL.
  - 원인: 리셋이 걸리면 `tog_sync`는 바로 0이 되는데 `tog_dly`는 동기 리셋이라 다음 clk_dst 에지까지 1로 남는다. 그 사이 `pulse_dst = 1`이 되어 `recv`가 1 늘었다. dst만 리셋한 구간과 두 리셋을 건 구간에서 1개씩.
  - 마지막 `check_cnt`만 FAIL한 이유: `check_pulse`는 정해진 시각만 보는데, 그때는 가짜 1이 이미 끝나 있어 0을 기대하고 0을 본다. `recv`는 clk_dst 에지마다 세기 때문에 잡혔다.
  - `tog_src`, `tog_dly`도 비동기 리셋으로 맞춰 PASS.
- 그 뒤 리셋 동기화기를 추가했다. 해제가 각 도메인 2번째 에지로 늦어져, 해제와 동시에 넣던 첫 `pulse_src`를 놓치는 FAIL이 났다. TB 입력을 해제 뒤(70ns)로 옮기고, sync_2ff 리셋도 `rst_dst_n_sync`로 맞춰 PASS.