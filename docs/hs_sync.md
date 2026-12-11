# 4-phase handshake (hs_sync)

## 1. 하는 일

- 다른 클럭 도메인으로 WIDTH비트 데이터를 보내는 handshake 모듈
- 입력: `clk_src`, `rst_src_n`, `data_in[WIDTH-1:0]`, `send` (src) / `clk_dst`, `rst_dst_n` (dst)
- 출력: `busy` (src) / `data_out[WIDTH-1:0]`, `valid_dst` (dst)
- 내부 신호: `req`, `data_hold` (src), `ack` (dst). `req`는 dst 쪽 `sync_2ff`를 지나 `req_sync`가 되고, `ack`는 src 쪽 `sync_2ff`를 지나 `ack_sync`가 된다.
- 리셋: src는 `data_hold`, `req`, `busy` = 0 / dst는 `data_out`, `valid_dst`, `ack` = 0
- 동작
  1. `busy = 0`이고 `send`가 들어오면 `data_in`을 `data_hold`에 저장하고 `busy`, `req`를 1로 올린다. `busy = 1`인 동안 들어온 `send`는 전송되지 않는다.
  2. `req_sync = 1`이고 `ack = 0`이면 `data_out`에 `data_hold`를 넣고 `valid_dst`, `ack`를 1로 올린다. `valid_dst`는 기본값이 0이라 다음 dst 에지 직후 0으로 내려가서, dst 1클럭 펄스가 된다.
  3. `req = 1`이고 `ack_sync = 1`이면 `req`를 0으로 내린다.
  4. `req_sync = 0`이고 `ack = 1`이면 `ack`를 0으로 내린다.
  5. `busy = 1`, `ack_sync = 0`, `req = 0`이면 `busy`를 0으로 내리고 다음 입력을 받는다.
- 한계
  - 한 번 보내는 데 req와 ack가 각각 두 번씩 2FF를 지나서 느리다. 한 번 전송에 도메인을 4번 건너고 `busy`로 다음 전송을 막기 때문에, 연속 전송에는 Async FIFO를 쓴다.
  - 두 도메인을 함께 리셋한다고 가정한다. 한쪽만 리셋하면 req, ack 상태가 어긋날 수 있다.
- `data_hold`: `data_out`을 `data_in`에 바로 연결하면 전송이 끝날 때까지 사용자가 `data_in`을 유지해 줘야 한다. `data_hold`를 넣어 WIDTH비트 레지스터가 늘었지만, 대신 `send`가 받아들여진 뒤에 `data_in`을 바꿔도 된다.

## 2. 왜 이 구조인가

- 멀티비트를 비트마다 2FF로 보내면 데이터 도착 시점, 캡처 시점, 안정되는 값에 따라 이전 값도 새 값도 아닌 값이 나올 수 있다.
- 카운터나 포인터처럼 1씩 변하는 값은 Gray 코드로 바꿔 한 번에 한 비트만 바뀌게 보낼 수 있지만, 일정하게 오르내리지 않는 값에는 쓰기 어렵다.
- 그래서 데이터를 먼저 고정해 두고(`data_hold`), 1비트 `req`로 데이터가 준비됐다고 알려서 캡처 시점을 정한다. `req`가 2FF를 지나는 동안(dst 기준 최소 3번째 상승 에지 직전까지) 데이터가 도착하고 안정될 시간이 있어서, 데이터 경로 지연이 그보다 길지 않으면 올바른 값을 캡처한다.
- 다음 데이터도 req/ack를 2FF로 주고받은 뒤 `busy`가 풀려야 받기 때문에 안전하다.
- 2-phase toggle handshake와 비교: 2-phase는 req와 ack를 한 번씩만 토글해서 도메인을 2번만 건너므로 4-phase보다 빠르다. 대신 양쪽 모두 토글을 지연 FF와 XOR로 에지 검출해야 하고, 상태가 두 토글의 같고 다름으로만 표현돼서 파형에서 읽기 어렵다. 한쪽만 리셋되면 토글이 어긋나 가짜 이벤트가 생길 수도 있다. 4-phase는 레벨로 동작하고 매 전송 뒤 req와 ack가 0으로 돌아와 리셋 상태와 같아지므로 단순하고 안정적이지만, 도메인을 4번 건너서 느리다.
- handshake 구조 학습을 위해 4-phase 로 구성함. 따라서 상태를 확인하고 디버깅 하기 쉬움. 추후 연속 데이터 전송을 위한 Async fifo도 설계 예정.

## 3. 타이밍

메타스터빌리티는 없다고 가정한다. "k번째"는 그 신호가 바뀐 뒤 받는 쪽 도메인의 k번째 상승 에지다.

| 단계 | 도메인 | 시작 | 1번째 에지 직후 | 2번째 에지 직후 | 3번째 에지 직후 |
|---|---|---|---|---|---|
| 0 | src | `busy = 0`에서 `send = 1` | `data_hold = data_in`, `busy = 1`, `req = 1` | | |
| 1 | dst | `req` 0→1 | ff1 = 1 | `req_sync = 1` | `data_out = data_hold`, `valid_dst = 1`, `ack = 1` (다음 에지 직후 `valid_dst = 0`) |
| 2 | src | `ack` 0→1 | ff1 = 1 | `ack_sync = 1` | `req = 0` |
| 3 | dst | `req` 1→0 | ff1 = 0 | `req_sync = 0` | `ack = 0` |
| 4 | src | `ack` 1→0 | ff1 = 0 | `ack_sync = 0` | `busy = 0` |

- 한 번 전송하는 동안 도메인을 4번 건넌다.
- 꼭 필요한 에지: src 7개(`send` 1 + ack 동기화 2 + req 내림 1 + ack 동기화 2 + busy 내림 1), dst 6개(req 동기화 2 + data_out 1 + req 동기화 2 + ack 내림 1)
- 메타스터빌리티는 네 번 건널 때 모두 생길 수 있다. 에지와 겹쳐 이전 값으로 안정되면 늦어지므로, 최대 src 에지 2개, dst 에지 2개가 늘 수 있다.

## 4. TB

- 클럭: `T_SRC`, `T_DST` 파라미터로 주기를 바꾼다. 반 주기를 `/2.0`으로 나눠 정수 나눗셈으로 잘리지 않게 했다.
- `reset` task: 두 리셋을 0으로, `data_in`, `send`를 0으로 두고 각 클럭 하강 에지를 2번씩 기다린 뒤 해제한다.
- `send_data` task: src 하강 에지마다 `busy`를 보고, `busy = 0`이면 `data_in`에 값을 넣고 `send = 1`. 다음 하강 에지에 `send = 0`, `mem[sent]`에 보낸 값을 저장하고 `sent`를 1 올린다. `sent`는 보낸 순서이자 보낸 개수다.
- 시나리오
  1. 리셋
  2. A 전송
  3. busy 중에 B와 `send` 1클럭. `busy`가 1이 아니면 에러
  4. `send = 0`, `data_in`만 C로 바꿈
  5. D, E 전송
  6. `busy = 0`까지 기다린 뒤 `sent`와 `recv` 비교, PASS/FAIL 출력
- 검사기: dst 상승 에지마다 `valid_dst = 1`이면 `data_out`과 `mem[recv]`를 비교한다. 틀려도 `recv`를 올려서 다음 비교가 맞게 한다. `valid_dly`로 `valid_dst`가 연속 2클럭 1이면 에러를 낸다.
- 잡는 것: 보낸 값과 순서, busy 중 `send`가 전송되지 않는 것(B가 들어가면 데이터 비교에서 걸림), A를 보낸 직후 한 시점에서 `busy = 1`인지(한 번만 검사), `send` 뒤 `data_in`이 바뀌어도(B, C) `data_hold` 덕분에 보낸 값이 도착하는 것, `valid_dst` 1클럭, 보낸 수 = 받은 수
- 못 잡는 것: 몇 번째 에지에 도착하는지(지연), 두 리셋이 동시에 풀리지 않는 경우, 메타스터빌리티와 그로 인한 추가 지연(시뮬레이션에서 메타스테이블 상태를 만들 수 없음)

## 5. 결과

- src 10ns·dst 25ns: PASS (670000ps)
- src 25ns·dst 10ns: PASS (700000ps)
- 버그 주입 `data_out <= data_hold` → `data_out <= data_in`
  - lint: `data_hold`를 읽는 곳이 없어 UNUSEDSIGNAL
  - 10/25: no.0 보낸 값 A, 받은 값 C, error=1 / 25/10: 받은 값 B, error=1
  - 데이터 비교만 FAIL한다. `mem[0]`은 A인데 `data_out`에는 그때의 `data_in`이 나온다. `valid_dst`는 그대로 1클럭이고, `busy`도 유지되며, 개수는 `recv`가 에러에도 올라가서 PASS한다.
  - 어떤 값이 잡히는지는 클럭 비율에 따라 다르다. 캡처 시점의 `data_in` 값이 다르기 때문이다.