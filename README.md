# RTL Design Lab
 
Verilog로 디지털 기본 블록을 설계하고 self-checking 테스트벤치로 검증하는 개인 학습 저장소입니다.
모듈마다 사양을 RTL 상단 주석이나 `docs/`의 설계 문서에 적고, 테스트벤치가 기대값과 비교해 PASS/FAIL을 판정합니다.
 
## 개발 환경
 
- WSL2 / Ubuntu 24.04
- Icarus Verilog: 컴파일 및 시뮬레이션
- Verilator: RTL lint (`--lint-only -Wall`)
- Yosys: 합성 구조 확인
- GTKWave: 파형 확인
- Vivado 2025.2: FPGA 합성, 타이밍·자원·CDC 리포트 (`scripts/vivado_synth.tcl`, 클럭 두 개는 `scripts/vivado_synth_2clk.tcl`)
- 설치 버전은 [docs/tool-versions.txt](docs/tool-versions.txt)에 기록했습니다.
 
## 디렉터리
 
| 경로 | 내용 |
|---|---|
| `rtl/` | 설계 코드 |
| `tb/` | 테스트벤치 |
| `docs/` | 환경 기록, 모듈별 설계 문서 |
| `sim/` | 실행 파일, 로그, 파형 (Git 추적 제외) |
| `scripts/` | Vivado 합성·리포트 스크립트 |
| `build/` | Vivado 합성 결과 리포트 |
 
## 실행 방법
 
프로젝트 루트에서 실행합니다. `TOP`은 소문자 `top`으로도 쓸 수 있습니다.
 
```bash
make help                        # 사용법
make sim         TOP=mux2to1     # 컴파일과 시뮬레이션
make lint        TOP=mux2to1     # Verilator lint
make synth-check TOP=mux2to1     # Yosys 합성 구조 확인
make check       TOP=mux2to1     # sim, lint, synth-check를 차례로 실행
make wave        TOP=mux2to1     # 시뮬레이션 후 GTKWave 실행
make clean                       # sim/의 생성 파일 삭제
```
 
`TOP=mux2to1`은 다음 이름을 기준으로 합니다.
 
- RTL: `rtl/mux2to1.v`, 모듈 `mux2to1`
- TB: `tb/tb_mux2to1.v`, 모듈 `tb_mux2to1`
- 파형: `sim/mux2to1.vcd`
 
PASS/FAIL은 테스트벤치가 판정합니다. Yosys 검사가 에러 없이 끝나도 latch가 없다는 뜻은 아니므로,
로그 끝의 부품 목록에서 `$dlatch` 유무를 직접 확인합니다. FPGA 타이밍 충족도 이 검사로는 확인하지 않으며,
타이밍과 자원은 아래 Vivado 스크립트로 봅니다.
 
### Vivado 합성과 리포트
 
top 모듈, 클럭 포트, 클럭 주기(ns), RTL 파일을 인자로 받아 out-of-context로 합성하고 리포트 4종을 `build/`에 만듭니다.
 
```bash
vivado -mode batch -source scripts/vivado_synth.tcl \
    -tclargs sync_fifo clk 10 rtl/sync_fifo.v
```
클럭이 2개인 설계는 `vivado_synth_2clk.tcl`을 씁니다. 결과 폴더 이름용 `tag`, 클럭 두 개와 주기를 받고, 두 클럭을 `set_clock_groups -asynchronous`로 묶은 뒤 리포트 4종과 `report_cdc`를 `build/<top>_<tag>/`에 만듭니다.
 
```bash
vivado -mode batch -source scripts/vivado_synth_2clk.tcl \
    -tclargs async_fifo mem_sep w_clk 10 r_clk 27.027 \
    rtl/async_fifo.v rtl/sync_2ff.v rtl/reset_sync.v
```
 
### 직접 컴파일하는 TB
 
`make`는 하위 모듈을 `rtl/`에서 찾으므로 `sram_bist`, `toggle_sync`, `async_fifo`처럼 RTL 파일이 여러 개인 모듈도 `make sim`으로 실행합니다.
TB 이름이 RTL 파일 이름과 다르거나 TB 파라미터를 바꿔 돌릴 때는 직접 컴파일합니다.
 
```bash
mkdir -p sim
 
# 1011 검출기: Moore/Mealy 공용 TB
iverilog -g2012 -Wall -Wno-timescale -s tb_seq_det_1011 -o sim/seq_det_1011.vvp \
    tb/tb_seq_det_1011.v rtl/seq_det_1011_moore.v rtl/seq_det_1011_mealy.v
vvp sim/seq_det_1011.vvp
 
# Sync FIFO: 랜덤 TB (참조 모델 비교)
iverilog -g2012 -Wall -Wno-timescale -s tb_sync_fifo_rand -o sim/sync_fifo_rand.vvp \
    tb/tb_sync_fifo_rand.v rtl/sync_fifo.v
vvp sim/sync_fifo_rand.vvp
 
# 2FF 동기화기: 펄스 유실 실험
iverilog -g2012 -Wall -Wno-timescale -s tb_sync_2ff_pulse -o sim/sync_2ff_pulse.vvp \
    tb/tb_sync_2ff_pulse.v rtl/sync_2ff.v
vvp sim/sync_2ff_pulse.vvp
 
# Async FIFO: 쓰기가 느린 설정 (쓰기 37MHz / 읽기 100MHz). 기본값은 쓰기가 빠른 설정
iverilog -g2012 -Wall -Wno-timescale -y rtl -s tb_async_fifo \
    -Ptb_async_fifo.WCYCLE=27.027 -Ptb_async_fifo.RCYCLE=10 \
    -Ptb_async_fifo.WR_PROB=60 -Ptb_async_fifo.RD_PROB=25 \
    -o sim/async_fifo_slow_wr.vvp tb/tb_async_fifo.v rtl/async_fifo.v
vvp sim/async_fifo_slow_wr.vvp
 
# handshake: 반대 클럭 비율 (src 25ns / dst 10ns)
iverilog -g2012 -Wall -Wno-timescale -y rtl -s tb_hs_sync \
    -Ptb_hs_sync.T_SRC=25 -Ptb_hs_sync.T_DST=10 \
    -o sim/hs_sync_25_10.vvp tb/tb_hs_sync.v rtl/hs_sync.v
vvp sim/hs_sync_25_10.vvp
```
 
## 모듈
 
### 조합회로
 
| 모듈 | 하는 일 | 확인한 것 |
|---|---|---|
| `mux2to1` | 2:1 선택기 | 입력 전 조합 비교 |
| `mux4to1` | 4:1 선택기 (`case`) | 64조합 전수 검사. RTL에 버그를 넣어 TB가 예상 개수(16개)의 FAIL을 내는지 확인 |
| `dec3to8` | 3비트 입력으로 8줄 중 하나를 켬 | 8조합 전수 검사. 기대값을 시프트로 독립 계산해 입력 0의 RTL 버그 발견 |
| `priority_enc8to3` | 8입력 우선순위 인코더 (7번 우선), `valid` 출력 | 256조합 전수 검사. 입력이 0일 때 번호 0, `valid` 0 |
 
### 순차회로
 
| 모듈 | 하는 일 | 확인한 것 |
|---|---|---|
| `shift_reg_nb` | 3단 shift register (nonblocking), 동기 리셋 | 입력 순서열과 3클럭 지연 기대값 비교. 플립플롭 3개 |
| `up_down_counter` | 4비트 카운터. 우선순위 리셋 > load > enable, 양방향 순환 | 8개 장면 확인. 동시 입력 시 우선순위, 15→0, 0→15 |
| `param_shift_reg` | 병렬 load, 양방향 shift (`WIDTH` ≥ 2) | 9단계 기대값 비교. 방향, 유지, 리셋 |
| `edge_detector` | 상승/하강 엣지 검출, 레지스터 출력 (입력은 동기 신호로 가정) | 14클럭 순서열 비교. 출력이 1클럭 늦고 폭이 1클럭 |
| `register_2r1w` | 16 x 16비트 register file, 읽기 2 / 쓰기 1, 조합 읽기 | 쓰기와 읽기, 두 창구의 write-first 우회(엣지 전 확인), `w_en`=0일 때 우회와 쓰기 차단 |
 
### FSM과 인터페이스
 
| 모듈 | 하는 일 | 확인한 것 |
|---|---|---|
| `seq_det_1011_moore`, `seq_det_1011_mealy` | "1011" 검출기 (overlapping 허용). Moore는 검출 다음 클럭, Mealy는 검출 즉시 `det` | 공용 TB로 같은 입력을 넣어 비교. overlapping 2회 검출, 검출 없는 순서열, 검출 후 상태 복귀. 출력 시점 차이와 Mealy의 짧은 펄스는 [docs/moore_mealy.md](docs/moore_mealy.md)에 정리 |
| `vr_proc` | valid/ready로 8비트 1개를 받아 `PROC_CYCLES` 클럭 처리 후 valid/ready로 내보냄 | 사이클별 예측표와 비교. 처리 중 `in_ready`=0, 응답 대기 중 `out_valid`·`out_data` 유지, 응답을 보내는 사이클에 다음 요청 수신. RESP의 `in_ready = out_ready`를 지우면 TB가 FAIL을 내는지 확인 |
 
### 메모리 테스트 (BIST)
 
| 모듈 | 하는 일 | 확인한 것 |
|---|---|---|
| `sram` | 시뮬레이션용 단일 포트 동기 SRAM (256 x 10비트). 읽기 지연 1, 쓸 때도 읽기 주소 갱신 | 아래 두 BIST TB에서 함께 사용 |
| `sram_bist` | 교육 과제 사양으로 다시 만든 BIST. 전체 주소에 3FF → 000 → 2AA를 쓰고 읽어 비교 | 정상이면 1541사이클에 완료. 첫 패턴 0번지, 마지막 패턴 255번지 고장의 검출 사이클 확인. 첫 주소 비교 제외와 마지막 비교 상태를 지우면 TB가 FAIL을 내는지 확인. 플립플롭 16개 |
| `sram_bist_march` | March C- BIST. ⇑(w0) → ⇑(r0,w1) → ⇑(r1,w0) → ⇓(r0,w1) → ⇓(r1,w0) → ⇓(r0) | 정상이면 2563사이클에 완료. 동작 중과 `DONE`에서 `bist_en` 무시. 원소 4(152번지), 원소 5(0번지) 고장의 검출 사이클 확인. RTL에 버그 2개를 넣어 TB가 잡는지 확인 (그중 하나는 고장 주입 시점을 옮겨야 잡힘). 플립플롭 17개 |
 
고장은 TB가 SRAM 모델의 값을 한 번 바꿔 넣는 방식입니다. 계속 고정된 stuck-at 고장이나 coupling·주소 디코더 고장은 SRAM 모델에 구현하지 않았으므로, 확인한 범위는 값을 바꿔 넣은 고장의 검출까지입니다.
 
### FIFO
 
| 모듈 | 하는 일 | 확인한 것 |
|---|---|---|
| `sync_fifo` | 파라미터화한 동기 FIFO (`DEPTH`는 2 이상의 2의 거듭제곱). 포인터에 1비트를 더한 extra MSB 방식으로 full/empty 판정. full이면 쓰기, empty면 읽기 무시. `rd_data`는 읽기를 받은 다음 클럭에 출력 | TB: DEPTH 4 사이클별 예측표 순서로 입력해 매 사이클 비교 (동시 R/W, full에서 쓰기, empty에서 읽기, wrap-around 2회). 랜덤 TB(`tb_sync_fifo_rand`): count 방식 참조 모델과 비교, seed 1, 1000사이클, full 158, empty 89사이클 도달 확인. RTL에 버그 2개를 넣어 두 TB 모두 FAIL을 내는지 확인. lint는 기본값과 DEPTH=16·WIDTH=8에서 모두 경고 0개. Vivado 10ns 제약: WNS 6.621ns, WHS 0.232ns, FF 18개, 메모리는 Distributed RAM(RAM32M 2개), BRAM 0개. 사양·예측표·설계 결정·합성 결과는 [docs/sync_fifo.md](docs/sync_fifo.md) |
| `async_fifo` | 서로 다른 두 클럭 사이 FIFO (`DEPTH`는 2의 거듭제곱으로 올림, 두 리셋을 함께 건다). 다음 포인터를 Gray로 바꿔 레지스터에 담고 `sync_2ff`로 넘김. 받은 Gray를 binary로 바꿔 extra MSB 방식으로 full·empty 판정(다음 포인터로 계산한 레지스터 출력). 도메인마다 `reset_sync`. 확장 출력으로 도메인마다 저장 개수(`wr_count`, `rd_count`)와 `almost_full`·`almost_empty`(임계값 `N`) | TB(`tb_async_fifo`): 직접 입력 시나리오 7개(리셋, full·empty가 뜨는 에지와 3번째 상승 에지 직후 풀림, 무시 동작, 순서)와 두 도메인 랜덤 입력(도메인별 seed, 각 1000사이클). 참조 배열·개수·Gray 일치 검사기를 항상 켜 둠. 확장 출력은 직접 테스트(full까지 쓰기 → empty까지 읽기 → 다시 쓰기, 포인터가 DEPTH를 넘는 구간 포함)와 클럭마다 개수·플래그 일치 검사(쓰기 쪽 개수 ≥ 실제, 읽기 쪽 개수 ≤ 실제)로 확인. 쓰기 100MHz/읽기 37MHz와 반대 설정 모두 PASS, full·empty 도달과 무시된 요청 모두 0보다 큼. RTL에 버그 3개를 넣어 모두 FAIL을 내는지 확인(Gray 레지스터에 현재 포인터를 담은 버그는 데이터·개수 검사로는 드러나지 않고 Gray 일치 검사에서 잡힘). Vivado: 메모리 쓰기를 리셋 블록에서 분리하자 FF 128개 → 48개, 메모리가 FF에서 Distributed RAM으로 바뀜. 확장 출력을 더한 최종 결과는 FF 58개, LUT 51개, WNS 7.152ns(`w_clk` 10ns), WHS 0.164ns, recovery·removal 통과. `report_cdc` 경고 2종의 이유와 걸지 않은 제약(Gray 버스 스큐, 입출력 지연) 정리. 사양·예측표·검증·합성 결과는 [docs/async_fifo.md](docs/async_fifo.md) |
 
### CDC와 리셋
 
| 모듈 | 하는 일 | 확인한 것 |
|---|---|---|
| `sync_2ff` | 2FF 동기화기. 폭 파라미터 `WIDTH`(기본 1), 비동기 리셋, 두 단에 `ASYNC_REG` | RTL에 버그 2개를 넣어 TB가 잡는지 확인. 펄스 유실 실험: 수신 posedge가 없는 구간의 10ns 펄스가 사라짐(필요한 펄스 폭 > Tdst + setup + hold). [docs/sync_2ff.md](docs/sync_2ff.md) |
| `reset_sync` | 리셋 동기화기. 걸릴 때는 비동기, 풀릴 때는 수신 클럭에 동기. 두 FF에 `ASYNC_REG` | RTL에 버그 2개(동기 리셋, 1단 구조)를 넣어 TB가 잡는지 확인. [docs/reset_sync.md](docs/reset_sync.md) |
| `toggle_sync` | 펄스를 레벨 토글로 바꿔 전달하고 수신 쪽에서 XOR로 복원. 도메인마다 `reset_sync` | 보낸 수·받은 수 비교. 간격을 지키지 않으면 이벤트 2개 유실, 수신 쪽만 리셋하면 가짜 펄스 발생, 전송 중 두 리셋을 걸면 그 이벤트는 전달되지 않음. [docs/toggle_sync.md](docs/toggle_sync.md) |
| `hs_sync` | 4-phase req/ack handshake로 멀티비트 데이터 전달. 전송 중 `data_hold` 유지, `valid_dst`는 레지스터 출력 | 신호를 기다리는 TB로 두 클럭 비율(10/25ns, 25/10ns)에서 PASS. RTL에 버그 1개(`data_hold` 대신 `data_in` 캡처)를 넣어 TB가 잡는지 확인. [docs/hs_sync.md](docs/hs_sync.md) |
 
사양·예측표·확인 내용은 모듈별 문서에 있습니다.
실제 메타스터빌리티(확률, MTBF)는 RTL 시뮬레이션으로 볼 수 없으므로, 확인한 범위는 구조와 시뮬레이션 동작까지입니다.
 
### 실험
 
일부러 문제를 만들어 lint와 합성 결과를 비교한 모듈입니다. lint가 실패하는 것이 의도한 결과입니다.
 
| 모듈 | 내용 | 결과 |
|---|---|---|
| `shift_reg_blk_a` | 순차 블록에 blocking, `q1 = d` → `q2 = q1` → `q3 = q2` | 플립플롭 1개로 합성 (3단 지연 사라짐). lint `BLKSEQ` |
| `latch` | `else` 없는 `if`, 덜 쓴 `case`, 조합 자기참조 | `$dlatch` 3개. lint 경고 이름이 원인마다 다름 (`LATCH`, `CASEINCOMPLETE`, `UNOPTFLAT`) |
| `latch_fixed` | 위 세 블록을 수정 | lint 경고 0개, `$dlatch` 0개 |