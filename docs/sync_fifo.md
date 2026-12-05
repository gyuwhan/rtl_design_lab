# sync_fifo

## 1. 사양
- 파라미터: `DEPTH`(FIFO 메모리 칸 수), `WIDTH`(한 칸의 비트 수)
- `PTR = $clog2(DEPTH) + 1`: extra MSB 방식. `DEPTH`는 2 이상 2의 거듭제곱이고, +1로 MSB까지 표현한다.
- 포트
  - 입력: `clk`, `rst_n`, `wr_en`, `rd_en`, `wr_data`(`WIDTH`비트)
  - 출력: `empty`, `full`(조합), `rd_data`(`WIDTH`비트)
- 리셋: `posedge clk`만 있는 동기 리셋, active low. 포인터와 `rd_data`는 0, `mem`은 리셋하지 않는다.
  포인터가 둘 다 0이 되어 `empty = 1`, `full = 0`.
- full/empty(조합)
  - empty: 두 포인터가 같으면
  - full: MSB가 반대이고 나머지가 같으면
- `wr_accept`, `rd_accept`를 따로 둬서 full에서 쓰기, empty에서 읽기를 막는다.
- 동시 읽기·쓰기: 둘 다 받는다. full에서는 읽기만, empty에서는 쓰기만 동작한다.
  보통 상태에서는 에지 직전 `rd_ptr` 주소의 값을 읽고 `wr_ptr` 주소에 쓴 뒤, 에지 직후 두 포인터가 1씩 올라간다.
- `rd_data`: `rd_ptr`는 지금 읽을 곳을 가리킨다. 읽기를 받는 상승 에지 직후 그 주소의 값으로 바뀌고
  `rd_ptr`가 1 올라간다. 다음 읽기를 받을 때까지 유지된다.

### 신호 분류

| 신호 | 종류 | 정해지는 방식 |
|---|---|---|
| clk, rst_n, rd_en, wr_en, wr_data | 입력 | - |
| empty | 조합 | `wr_ptr == rd_ptr` |
| full | 조합 | `wr_ptr[PTR-1] != rd_ptr[PTR-1] && wr_ptr[PTR-2:0] == rd_ptr[PTR-2:0]` |
| wr_accept | 조합 | full과 wr_en |
| rd_accept | 조합 | rd_en과 empty |
| mem | 순차 | wr_ptr, wr_accept를 보고 wr_data를 씀 |
| wr_ptr | 순차 | 기존 wr_ptr, wr_accept, rst_n |
| rd_ptr | 순차 | 기존 rd_ptr, rd_accept, rst_n |
| rd_data | 순차 | mem, rd_ptr, rd_accept, rst_n |

## 2. 구조 선택

### full/empty 판정
- extra MSB: `wr_ptr`, `rd_ptr`에 주소 비트 외에 MSB 1개를 추가한다. wrap-around 하면서 MSB가
  반전하는 것으로 full과 empty를 판정한다.
- extra MSB를 선택한 건 나중에 Async로 확장하기 위해서다. count 방식은 쓰기 클럭에서 +1, 읽기 클럭에서 −1을
  해야 하는데, FF는 클럭을 1개만 받을 수 있어서 만들 수 없다. extra MSB는 `wr_ptr`는 쓰기 클럭,
  `rd_ptr`는 읽기 클럭으로만 바뀌고, 상대 도메인에는 Gray code로 바꿔 2FF로 넘긴다.
- count 방식: 내부 데이터 수를 세는 카운터를 하나 둔다. 쓰기 시 +1, 읽기 시 −1.
  동시에 오면 카운터는 그대로이고 `wr_ptr`, `rd_ptr`는 올라간다.
  카운터는 0~DEPTH(DEPTH+1개)를 표현해야 하고, 0이면 empty, DEPTH면 full.
  - 포인터는 MSB를 떼고 주소 비트만 두면 된다. 시프트는 필요 없다.
  - 시프트로 하는 방법도 있다: 항상 0번지를 읽고, 한 번 읽으면 시프트해서 다음 데이터를 0번지에 준비한다.

### `mem`을 리셋하지 않는 이유
- 실제 회로에서 메모리에는 리셋 로직을 잘 넣지 않고, 지금 동작에 필요가 없다.
- 리셋일 때 `mem` 동작을 넣지 않았으니 셀마다 0을 쓰는 로직이 생기지 않는다.
- 리셋하면 읽기·쓰기 포인터는 0, `full = 0`, `empty = 1`이 된다. `rd_data`는 `rd_accept`일 때만 갱신되고,
  `rd_accept`는 empty가 아닐 때만 올라간다. empty가 아니려면 쓰기 포인터가 올라가야 하고, 쓰기 포인터는
  쓰기가 완료되면 올라간다. 쓰기 위치는 초기화된 0번이고 읽기 포인터도 0번을 가리키므로, 초기화 후
  데이터가 쓰여야 읽을 수 있고 읽는 위치는 초기화 후 쓰기를 완료한 위치다. 그래서 `mem`을 리셋하지 않아도 된다.
- 리셋 중에 `mem`에 쓰기가 일어나도 괜찮다. 초기화 이후 쓰기를 완료한 곳만 읽으므로,
  기존에 어떤 값이 있었든 덮어쓴 뒤에만 읽는다.

### `rd_data`를 레지스터로 낸 이유
- 조합으로 내면 `rd_ptr`가 읽을 주소를 보고 있어서, 읽기를 받기 전에는 이전에 읽은 주소의 값을 내야 해
  로직이 복잡해진다.
- 출력을 레지스터로 내야 타이밍 여유가 생긴다.

### `PTR`을 localparam으로 둔 이유
- parameter는 외부에서 수정할 수 있는데, `PTR`은 `DEPTH`를 따라가는 값이다.

### 넣지 않은 것
- 처음이라 간단하게 하려고 넣지 않았다.
- bypass: empty에서 동시 읽기·쓰기가 오면 그 상승 에지 직후 `wr_data`를 `rd_data`로 바로 내보내고,
  `wr_ptr`와 `rd_ptr`가 둘 다 올라간다.
- full에서 동시 쓰기 수락: 읽기가 같이 오면 읽고 쓰게 한다. `wr_accept = wr_en && (!full || rd_en)`.

## 3. 타이밍
directed TB 기준, A를 받는 상승 에지를 1번째 에지로 센다.
- `empty`: 1번째 에지 직후 0. `empty`는 조합 회로라 두 포인터가 같아야 1인데,
  A를 받으면 `wr_ptr`가 올라가서 0이 된다.
- `full`: F를 받는 에지 직후 1. 그 에지에서 실제로 바뀌는 건 `wr_ptr`가 1 올라가고,
  에지 직전 포인터의 주소에 캡처한 `wr_data`가 들어가는 것이다.
  `full`은 조합 회로(MSB 반대, 나머지 같음)라 이걸 만족하는 에지 직후 바로 1이 된다.
- full에서 Y와 읽기가 동시에 오는 에지 직후: `rd_ptr`는 올라가고, full에서 동시 쓰기를 허용하지 않아
  `wr_ptr`는 그대로라 `full = 0`. `rd_data`는 에지 직전 `rd_ptr` 주소의 `mem` 값을 출력한다.

### 예측표
기준: 에지 전 값 / 같은 줄의 FULL·EMPTY로 판정 / DEPTH = 4, 포인터 3비트

| 사이클 | WR_EN | RD_EN | WR_DATA | WR_PTR | RD_PTR | FULL | EMPTY | RD_DATA | MEM[0:3] |
|---|---|---|---|---|---|---|---|---|---|
| 0/reset | 0 | 0 | X | XXX | XXX | X | X | X | XXXX |
| 1 | 1 | 0 | A | 000 | 000 | 0 | 1 | 0 | XXXX |
| 2 | 1 | 0 | B | 001 | 000 | 0 | 0 | 0 | AXXX |
| 3 | 0 | 1 | X | 010 | 000 | 0 | 0 | 0 | ABXX |
| 4 | 1 | 1 | C | 010 | 001 | 0 | 0 | A | ABXX |
| 5 | 1 | 0 | D | 011 | 010 | 0 | 0 | B | ABCX |
| 6 | 1 | 0 | E | 100 | 010 | 0 | 0 | B | ABCD |
| 7 | 1 | 0 | F | 101 | 010 | 0 | 0 | B | EBCD |
| 8 | 1 | 0 | G | 110 | 010 | 1 | 0 | B | EFCD |
| 9 | 1 | 1 | Y | 110 | 010 | 1 | 0 | B | EFCD |
| 10 | 0 | 1 | X | 110 | 011 | 0 | 0 | C | EFCD |
| 11 | 0 | 1 | X | 110 | 100 | 0 | 0 | D | EFCD |
| 12 | 0 | 1 | X | 110 | 101 | 0 | 0 | E | EFCD |
| 13 | 0 | 1 | X | 110 | 110 | 0 | 1 | F | EFCD |
| 14 | 1 | 1 | H | 110 | 110 | 0 | 1 | F | EFCD |
| 15 | 1 | 1 | I | 111 | 110 | 0 | 0 | F | EFHD |
| 16 | 0 | 1 | X | 000 | 111 | 0 | 0 | H | EFHI |
| 17 | 0 | 0 | X | 000 | 000 | 0 | 1 | I | EFHI |

## 4. 검증
- 입력은 race를 막기 위해 상승 에지가 아닌 시각에 바꿔야 한다. 상승 에지 후 딜레이를 주고 바꾸거나
  하강 에지에서 바꾸는 방법이 있는데, 편해서 하강 에지에서 바꿨다.

### directed TB (`tb/tb_sync_fifo.v`)
- 입력 순서와 기대값을 직접 정해 넣는다(위 예측표 순서).
- 리셋 값, 쓰기, 읽기, 동시 읽기·쓰기를 보통 상태, full, empty에서 각각 넣어 보고 값이 같은지 본다.
  포인터가 한 바퀴 도는 것(wrap-around)도 지나간다.
- `fifo_in`: 하강 에지에서 입력을 넣고 상승 에지 후 `#1`까지 기다린다.
- `check`: 그 바로 뒤(상승 에지 후 1ns)에 `full`, `empty`, `rd_data`를 비교한다.

### 랜덤 TB (`tb/tb_sync_fifo_rand.v`)
- 조건: DEPTH = 4, WIDTH = 10, seed 1, 1000사이클, wr_en 55% / rd_en 50%
- `$random(seed)`로 랜덤 값을 넣는다. seed를 고정하면 항상 같은 값이 나온다.
- 1비트 enable은 `랜덤값 % 100 < N`으로 확률 N%를 정한다.
- `{$random(seed)}`: `$random`은 signed 값이라, 중괄호를 씌우지 않으면 음수가 나올 때 모두 설정값보다 작은 값으로
  인식되어 설정 확률로 동작하지 않는다.
- 참조 모델: `ref_q`와 개수 카운터 `ref_cnt`. 읽기는 0번을 읽고 시프트해서 0번을 채우고,
  쓰기는 개수 카운터 위치에 넣는다.
- 읽기와 쓰기를 같이 받으면: `ref_q[0]`을 보내고 시프트하면 원래 `ref_cnt`가 1 줄어야 하는데,
  쓰기도 받아서 `ref_cnt`는 그대로 두므로 `ref_cnt-1`에 `wr_data`를 쓴다.
- 같은 `always` 블록에서 같은 변수에 `<=`를 두 번 쓰면 나중에 나온 쪽이 값을 업데이트하므로,
  시프트 뒤에 쓴 `ref_q[ref_cnt-1] <= wr_data`가 남는다.
- 참조 모델은 DUT 출력을 읽지 않는다. DUT 출력을 읽어서 계산하면, DUT가 잘못 계산해
  출력 자체가 에러일 때 잡지 못한다.
- 참조 모델은 상승 에지에 갱신하고, 비교는 하강 에지에서 한다.
- 같은 하강 에지에서 비교한 뒤 입력을 넣는다. 입력을 먼저 바꿔도, 비교하는 값(DUT 출력, `ref_cnt`)은
  모두 상승 에지에서 바뀌므로 결과는 같다. `full`/`empty`는 조합이지만 `wr_ptr`, `rd_ptr`로만 정해지고,
  포인터는 FF 출력이라 FF가 업데이트된 뒤에 바뀐다.
- `cnt_full`, `cnt_empty`: full과 empty에 한 번이라도 갔는지 확인한다. 0이면 사이클이 충분하지 않다고 출력한다.

### `wr_accept`에서 `!full`을 빼면
- directed TB: full 이후 쓰기에서 `check`에 걸린다.
- 랜덤 TB: 참조 모델은 쓰기를 받지 않고 DUT는 받아서 `full` 비교에서 걸린다.
  full에서 기존 유효 데이터를 덮어쓰니까 그 뒤 읽기에서 `rd_data` 에러가 난다.

### 못 잡는 것
- 랜덤 TB는 마지막에 `empty = 1`을 확인하지 않고 끝낸다.
- `DEPTH`는 4로만 확인했다(RTL 기본값은 8).
- 리셋은 처음에 한 번만 한다.
- `cnt_empty`는 리셋 직후 사이클에서 항상 1 이상이라 empty 미도달은 알 수 없다.

## 5. 결과

### 시뮬레이션
- 두 TB 모두 최종 PASS.
- 랜덤 TB 경계 도달: full 158사이클, empty 89사이클. wr_en 확률(55%)이 rd_en(50%)보다 높아서 full에 더 많이 간다.
  CYCLES를 10으로 줄였을 때 full 도달 0 → 미도달 메시지가 나오는 것도 확인.

### 버그 주입
`[n]`과 "n사이클"은 TB의 `cycle` 값이다. A를 받는 에지에서 2라서 3장 번호보다 1 크다.
- directed TB
  - 버그 1(`wr_accept`에서 `!full` 제거): [9] full 오류로 처음 검출. full에서 G가 써지며 아직 읽지 않은 C를
    덮어썼다(EFCD → EFGD). full에서도 쓰기가 되면 `wr_ptr`가 올라가 full 조건에서 벗어나 full이 내려가고,
    이후 읽기로 `rd_ptr`도 올라가면 둘 다 full에서 같은 수만큼 올라간 셈이라 다시 full 조건을 만족해 읽기만 해도 full이 뜬다.
  - 버그 2(empty를 주소 비트만 비교): [8] empty 오류로 처음 검출. full과 empty는 주소 비트가 같아야 하는 건 같고,
    full은 MSB가 반대, empty는 MSB가 같다. empty에서 MSB 조건을 빼면 full에서도 empty가 떠서,
    full이라 쓰기 차단, empty라 읽기 차단이 되어 동작하지 않는다.
  - 버그 2를 처음 넣을 때 RTL 기본값(DEPTH = 8) 기준으로 `[2:0]`을 직접 적었는데, TB는 DEPTH = 4라
    `[2:0]`이 MSB를 포함한 포인터 전체여서 버그가 들어가지 않고 PASS가 나옴. 웨이브폼에서 포인터가
    MSB 1비트, 주소 2비트로 동작하는 것을 확인하고 `[PTR-2:0]`으로 고친 뒤 정상적으로 검출.
- 랜덤 TB
  - 버그 1: 16사이클 full 오류로 처음 검출. 같은 seed로 다시 돌려 15사이클 값을 출력해 보니 full에서
    wr_en = 1(wr_data = 10'h105)이 들어왔고, 17사이클 첫 읽기에서 참조 모델은 10'h300, DUT는 덮어쓴 10'h105를 내보냄.
  - 버그 2: 14사이클 full 첫 도달 시점에 empty 오류로 처음 검출. 이후 DUT가 full = 1, empty = 1로 멈춤.
  - 버그 2를 `[PTR-2:0]` 대신 `[PTR-2]`로 잘못 넣었을 때 3사이클에서 바로 검출. 한 번 쓴 뒤에도
    empty = 1로 남는 것을 보고 1번 비트 하나만 비교하고 있었음을 확인.
- 버그를 되돌린 뒤 두 TB 모두 다시 PASS.

### 합성 (Vivado)
- 조건: xc7a35t, 10ns(100MHz), DEPTH 8, WIDTH 10, out_of_context, 합성 직후 리포트.
- out_of_context: 입출력 포트에 버퍼를 넣지 않고 합성한다. 입출력 버퍼는 외부 신호와 연결되는 최상위 모듈에 필요하고,
  내부 신호만 연결되는 하위 모듈에는 필요 없어서 out_of_context로 합성했다.
- 타이밍: WNS 6.621ns, WHS 0.232ns로 위반 없이 통과. WNS는 가장 작은 setup slack, WHS는 가장 작은 hold slack이고,
  둘 다 0 이상이면 위반이 아니다.
- 자원: FF 18개 = wr_ptr 4 + rd_ptr 4 + rd_data 10. `mem`은 Distributed RAM으로 구현, BRAM 0.
  BRAM은 큰 메모리 블록인데 지금 설계의 메모리는 작아서 Distributed RAM으로 합성됐다.