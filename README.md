<div align="center">

# ⚡ APB-Connected UART & SPI Peripheral (RTL-to-GDSII)

**End-to-end ASIC implementation of a 50 MHz AMBA APB peripheral integrating a buffered 8N1 UART and a 4-mode SPI Master on the Sky130 PDK using LibreLane.**

[![PDK](https://img.shields.io/badge/PDK-Sky130A-0A66C2?style=for-the-badge)](https://skywater-pdk.readthedocs.io/)
[![Flow](https://img.shields.io/badge/Flow-LibreLane%20v3.0.14-1B365D?style=for-the-badge)](https://github.com/librelane/librelane)
[![Verification](https://img.shields.io/badge/QuestaSim-50%2F50%20Checks%20PASS-2E7D32?style=for-the-badge)](#functional-verification)
[![Signoff](https://img.shields.io/badge/Signoff-9%20Corners%20%7C%200%20DRC%2FLVS%2FAntenna-2E7D32?style=for-the-badge)](#physical-design--signoff)

</div>

---

## 📑 Table of Contents

- [Overview](#overview)
- [Key Highlights](#key-highlights)
- [Architecture](#architecture)
- [Engineering Workflow](#engineering-workflow)
- [Functional Verification](#functional-verification)
- [Physical Design & Signoff](#physical-design--signoff)
  - [Synthesis Summary](#synthesis-summary)
  - [9-Corner Static Timing Analysis (STA)](#9-corner-static-timing-analysis-sta)
  - [Max-Slew Optimization Study (Before vs. After)](#max-slew-optimization-study-before-vs-after)
  - [Physical Verification & Layout](#physical-verification--layout)
- [Repository Structure](#repository-structure)
- [How to Reproduce](#how-to-reproduce)
- [Engineering Notes & Takeaways](#engineering-notes--takeaways)
- [Author](#author)

---

<a id="overview"></a>
## 🔎 Overview

`apb_uart_spi` is a synthesizable, single-clock-domain (`50 MHz`) **AMBA APB slave peripheral** written in Verilog-2001 and hardened from **RTL to GDSII** on the open-source **Sky130 (`sky130_fd_sc_hd`)** process node.

The design combines two ubiquitous serial interfaces behind a clean, zero-wait-state 32-bit APB register file:
- **UART Engine (8N1):** Dedicated 8-byte TX/RX synchronous FIFOs (FWFT read), programmable 16× baud-rate generator (`baud_div = 27` → `115,741` baud at `50 MHz`, `+0.47%` error), 2-FF input synchronizer on `uart_rxd`, glitch-resistant 16× oversampling, framing-error detection, and an internal loopback mode (`CTRL[4]`).
- **SPI Master Engine:** Full-duplex, MSB-first 16-edge state machine supporting all four SPI modes (`CPOL`/`CPHA`), programmable clock divider, registered `spi_sclk`/`spi_mosi` outputs, and software-controlled chip select (`spi_cs_n`).

---

<a id="key-highlights"></a>
## 🎯 Key Highlights

| Metric | Result | Source / Artifact |
| :--- | :--- | :--- |
| **Target Frequency** | `50 MHz` (`20 ns` clock period) | [`config.json`](config.json) |
| **Functional Verification** | `7` directed tests / `50` self-checking assertions (`PASS`) | [Waveforms](#functional-verification) |
| **Synthesis Area** | `929` standard cells · `13,317.77 µm²` (`51.02%` sequential, `283` FFs) | [`docs/reports/stat.rpt`](docs/reports/stat.rpt) |
| **Post-PnR Die & Density** | `174.245 × 184.965 µm` (`32,229 µm²`) · `1,823` cells · `70.1%` util | [`docs/reports/summary.txt`](docs/reports/summary.txt) |
| **Worst Setup Slack (9 Corners)** | **`+6.241 ns`** (`max_ss_100C_1v60`) · `0` violations | [`docs/reports/metrics.json`](docs/reports/metrics.json) |
| **Worst Hold Slack (9 Corners)** | **`+0.105 ns`** (`min_ff_n40C_1v95`) · `0` violations | [`docs/reports/metrics.json`](docs/reports/metrics.json) |
| **Total Power** | **`1.690 mW`** (`1.183 mW` int · `0.507 mW` sw · `29.50 nW` leak) | [`docs/reports/metrics.json`](docs/reports/metrics.json) |
| **Physical Signoff** | **0** Magic DRC · **0** KLayout DRC · **0** Netgen LVS · **0** Antenna | [`docs/reports/manufacturability.rpt`](docs/reports/manufacturability.rpt) |

---

<a id="architecture"></a>
## 🏗️ Architecture

The top-level module [`rtl/apb_uart_spi.v`](rtl/apb_uart_spi.v) integrates the APB register bank (`7 × 32-bit` registers, W1C status flags, 4-source `irq`), programmable baud generator (`tick16`), two `sp_fifo` instances, `uart_tx`, `uart_rx`, and `spi_master` within a single `50 MHz` clock domain (`pclk`, `presetn` implicit).

<p align="center">
  <a href="docs/architecture.png">
    <img src="docs/architecture.png" alt="apb_uart_spi RTL Block Diagram" width="95%">
  </a>
  <br>
  <em>RTL hierarchy &amp; data/control flow diagram — editable source: <a href="docs/architecture.drawio"><code>docs/architecture.drawio</code></a></em>
</p>

### RTL Modules

| Module | File | Key Implementation Details |
| :--- | :--- | :--- |
| **`apb_uart_spi`** | [`rtl/apb_uart_spi.v`](rtl/apb_uart_spi.v) | 0-wait-state APB slave (`0x00`–`0x18`), W1C status logic (hardware event wins over simultaneous clear), `tx_start` gated with `tick16`, `spi_done_now` single-cycle handshake, `CTRL[4]` UART loopback, 4-source `irq`. |
| **`sp_fifo`** | [`rtl/sp_fifo.v`](rtl/sp_fifo.v) | Parameterized synchronous FIFO (`8 × 8-bit`), extra MSB pointer bit for full/empty distinction, FWFT read, unreset memory array (`128` `dfxtp_2` cells to save area & reset routing). |
| **`uart_tx`** | [`rtl/uart_tx.v`](rtl/uart_tx.v) | 8N1 LSB-first shift register, glitch-free registered `uart_txd = shreg[0]`, reset to `10'h3FF` (idle high), busy-locked load. |
| **`uart_rx`** | [`rtl/uart_rx.v`](rtl/uart_rx.v) | 2-FF input synchronizer (`rx_meta → rx_s`), 16× oversampling (mid-start glitch check at tick 8, data/stop sampling at tick 16), 1-cycle `valid` pulse with `frame_err`. |
| **`spi_master`** | [`rtl/spi_master.v`](rtl/spi_master.v) | Full-duplex MSB-first 16-edge engine, all 4 `CPOL`/`CPHA` modes, `rx_next` lookahead to preserve bit `M0` in `CPHA=1`, registered `spi_sclk` & `spi_mosi`. |

---

<a id="engineering-workflow"></a>
## 🛠️ Engineering Workflow

1. **RTL Micro-Architecture & Coding:** Designed modular, synthesizable Verilog-2001 blocks targeting clean ASIC mapping (registered outputs on external pins, unreset FIFO storage, proper W1C priority, and 2-FF synchronization for asynchronous `uart_rxd`).
2. **Self-Checking Verification (QuestaSim):** Built a 7-test, 50-check testbench covering APB read/write, UART `0x55` bit-timing & framing, loopback, FIFO full/empty boundaries, W1C/IRQ behavior, and SPI Modes 0–3. Caught and resolved two RTL corner-case bugs during bring-up (start-bit truncation when `tx_start` was not gated by `tick16`, and a 1-cycle `busy=0 / done=0` visibility gap on SPI completion).
3. **Waveform Inspection:** Created reproducible QuestaSim `.do` scripts ([`scripts/wave_uart.do`](scripts/wave_uart.do), [`scripts/wave_uart_sync.do`](scripts/wave_uart_sync.do), [`scripts/wave_spi.do`](scripts/wave_spi.do)) to verify bit-level protocol timing and 2-FF synchronizer latency.
4. **RTL-to-GDSII Implementation (LibreLane v3.0.14 / Sky130):** Executed the full 80-step OpenROAD/Yosys/Magic/KLayout/Netgen flow at `50 MHz` (`20 ns`) with `20%` default I/O delays (`4 ns`) and `0.25 ns` clock uncertainty.
5. **Physical Optimization & Signoff:** Diagnosed max-slew violations from an initial baseline run ([`config.first.json`](config.first.json)), tuned core utilization, placement density, and post-GRT slew repair ([`config.json`](config.json)), and verified 9-corner STA, DRC, LVS, and Antenna signoff.

---

<a id="functional-verification"></a>
## ✅ Functional Verification

All **7 directed tests / 50 strict (`===`) checks** pass in QuestaSim. Key protocol behaviors were verified at the waveform level:

<details open>
<summary><b>1. UART 8N1 Frame Transmission &amp; Reception (<code>0x55</code>)</b></summary>
<br>
Verifies exact <code>8,640 ns</code> start-bit width, LSB-first alternating payload (<code>0x55</code>), FSM progression (<code>IDLE → START → DATA → STOP → IDLE</code>), 1-cycle <code>valid</code> pulse, <code>data = 0x55</code>, and clean <code>frame_err = 0</code>.
<p align="center">
  <a href="docs/wave_uart_0x55.png">
    <img src="docs/wave_uart_0x55.png" alt="UART 0x55 Waveform" width="95%">
  </a>
</p>
</details>

<details>
<summary><b>2. Asynchronous <code>uart_rxd</code> 2-FF Synchronizer Latency</b></summary>
<br>
Confirms clean 2-cycle synchronization at <code>50 MHz</code> (<code>20 ns</code> period): <code>uart_txd</code> falls at <code>610 ns</code> on <code>tick16</code>, <code>rx_meta</code> captures at <code>630 ns</code> (+1 clk), and <code>rx_s</code> updates at <code>650 ns</code> (+2 clk).
<p align="center">
  <a href="docs/wave_uart_2ff_sync.png">
    <img src="docs/wave_uart_2ff_sync.png" alt="UART 2-FF Synchronizer Waveform" width="95%">
  </a>
</p>
</details>

<details>
<summary><b>3. SPI Master Full-Duplex Mode 0 (<code>CPOL=0, CPHA=0</code>)</b></summary>
<br>
Verifies simultaneous full-duplex transfer (<code>MOSI = 0x3C</code>, <code>MISO = 0xA5</code>) across 16 <code>SCLK</code> edges (<code>edges_left: 16 → 0</code>), 1-cycle <code>done</code> assertion, and <code>rx_data = 0xA5</code> latch.
<p align="center">
  <a href="docs/wave_spi_mode0.png">
    <img src="docs/wave_spi_mode0.png" alt="SPI Mode 0 Waveform" width="95%">
  </a>
</p>
</details>

---

<a id="physical-design--signoff"></a>
## 🧩 Physical Design & Signoff

<a id="synthesis-summary"></a>
### 1. Synthesis Summary (Yosys → `sky130_fd_sc_hd`)

Full report: [`docs/reports/stat.rpt`](docs/reports/stat.rpt)

| Category | Count / Value | Architectural Mapping |
| :--- | :--- | :--- |
| **Total Standard Cells** | `929` | Post-synthesis `sky130_fd_sc_hd` netlist |
| **Flip-Flops (Sequential)** | `283` (`51.02%` area) | `138` `dfrtp_2` (async reset 0) + `17` `dfstp_2` (async set 1, idle-high UART) + `128` `dfxtp_2` (unreset 2×8×8-bit FIFO storage) |
| **Multiplexers** | `231` `mux2_1` + `28` `mux4_2` | APB register decode and FIFO read paths |
| **Tie Cells** | `18` `conb_1` | Constant tied outputs (`prdata[31:16]`, `pready`, `pslverr`) |
| **Synthesis Cell Area** | `13,317.77 µm²` | Sequential elements occupy `6,795.27 µm²` |

<a id="9-corner-static-timing-analysis-sta"></a>
### 2. 9-Corner Static Timing Analysis (STA)

Full metrics: [`docs/reports/metrics.json`](docs/reports/metrics.json) · Summary: [`docs/reports/summary.txt`](docs/reports/summary.txt)

Timing closes cleanly across all **9 PVT + RC extraction corners** (`ss`/`tt`/`ff` × `min`/`nom`/`max` wire parasitics) at `50 MHz`:

| Corner | Setup Slack (`ns`) | Hold Slack (`ns`) | Max Slew Warnings | Status |
| :--- | :---: | :---: | :---: | :---: |
| `min_ss_100C_1v60` | `+6.476` | `+0.851` | `48` | ✅ Timing MET |
| `nom_ss_100C_1v60` | `+6.366` | `+0.857` | `48` | ✅ Timing MET |
| `max_ss_100C_1v60` | **`+6.241`** *(worst setup)* | `+0.863` | `48` | ✅ Timing MET |
| `min_tt_025C_1v80` | `+9.131` | `+0.311` | `0` | ✅ Clean |
| `nom_tt_025C_1v80` | `+9.070` | `+0.314` | `0` | ✅ Clean |
| `max_tt_025C_1v80` | `+9.000` | `+0.317` | `0` | ✅ Clean |
| `min_ff_n40C_1v95` | `+10.109` | **`+0.105`** *(worst hold)* | `0` | ✅ Clean |
| `nom_ff_n40C_1v95` | `+10.070` | `+0.107` | `0` | ✅ Clean |
| `max_ff_n40C_1v95` | `+10.026` | `+0.108` | `0` | ✅ Clean |

> **Critical Setup Path (`nom_tt_025C_1v80`):** `paddr[1]` → address decode & read mux → `prdata[6]` (`in-to-out` APB path).  
> Budget: `20.000 ns` period − `0.250 ns` uncertainty − `4.000 ns` output delay = `15.750 ns` required; arrival = `4.000 ns` input delay + `2.680 ns` internal logic/wire = `6.680 ns` → **`+9.070 ns` slack (MET)**.

<a id="max-slew-optimization-study-before-vs-after"></a>
### 3. Max-Slew Optimization Study (Before vs. After)

The initial baseline ([`config.first.json`](config.first.json) → [`summary_first.txt`](docs/reports/summary_first.txt)) exhibited `303` max-slew violations in slow corners and `11` in typical corners due to long nets driven by small buffers (`buf_1`). Tightening floorplan density (`FP_CORE_UTIL: 40 → 50`, `PL_TARGET_DENSITY_PCT: 50 → 60`), increasing repair slew margin to `40%`, and enabling post-GRT repair ([`config.json`](config.json)) yielded simultaneous area, timing, and slew improvements:

| Metric | Baseline (`config.first.json`) | Optimized (`config.json`) | Improvement |
| :--- | :---: | :---: | :---: |
| **Die Dimensions (`µm`)** | `193.505 × 204.225` (`39,519 µm²`) | `174.245 × 184.965` (`32,229 µm²`) | **`-18.4%` die area** |
| **Post-PnR Standard Cells** | `1,870` | `1,823` | `-47` cells (`-2.5%`) |
| **Core Utilization** | `56.1%` | `70.1%` | `+14.0%` |
| **Routed Wirelength (`µm`)** | `34,490` (`34.49 mm`) | `34,286` (`34.29 mm`) | `-204 µm` |
| **Worst Setup Slack (`ns`)** | `+5.080` | **`+6.241`** | **`+1.161 ns`** |
| **Worst Hold Slack (`ns`)** | `+0.105` | **`+0.105`** | Preserved (`0` hold reg.) |
| **Max Slew (`ss`: min/nom/max)** | `275 / 297 / 303` | **`48 / 48 / 48`** | **`-84.2%` peak** |
| **Max Slew (`tt`: min/nom/max)** | `11 / 11 / 11` | **`0 / 0 / 0`** | **100% resolved** |
| **Total Power (`mW`)** | `1.696` | **`1.690`** | `-0.35%` |
| **DRC / LVS / Antenna** | `0 / 0 / 0` | **`0 / 0 / 0`** | Clean |

<a id="physical-verification--layout"></a>
### 4. Physical Verification & Layout

All manufacturing signoff checks pass cleanly with **0 errors**:
- **DRC:** `0` Magic DRC errors, `0` KLayout DRC errors ([`docs/reports/manufacturability.rpt`](docs/reports/manufacturability.rpt))
- **LVS:** Netgen `Circuits match uniquely` — `0` differences ([`docs/reports/lvs.netgen.rpt`](docs/reports/lvs.netgen.rpt))
- **Antenna:** `0` antenna violations ([`docs/reports/manufacturability.rpt`](docs/reports/manufacturability.rpt))
- **Final GDSII:** `apb_uart_spi.gds` (`2.54 MB`)

<table>
  <tr>
    <td align="center" width="50%">
      <a href="docs/layout_routed.png">
        <img src="docs/layout_routed.png" alt="Full Die Routed Layout in OpenROAD" width="100%">
      </a>
      <br>
      <em>Full-die routed layout (<code>174.2 × 185.0 µm</code>, M4/M5 PDN) in OpenROAD GUI</em>
    </td>
    <td align="center" width="50%">
      <a href="docs/gds_zoom_20um.png">
        <img src="docs/gds_zoom_20um.png" alt="20x20 um Zoomed GDSII View in KLayout" width="100%">
      </a>
      <br>
      <em><code>20 × 20 µm</code> GDSII close-up in KLayout showing standard-cell rows, decap/logic cells &amp; routing</em>
    </td>
  </tr>
</table>

---

<a id="repository-structure"></a>
## 📁 Repository Structure

```text
apb_uart_spi/
├── rtl/
│   ├── apb_uart_spi.v              # Top-level APB slave, register file, baud gen, IRQ
│   ├── sp_fifo.v                   # Synchronous 8x8-bit FWFT FIFO
│   ├── uart_tx.v                   # 8N1 UART transmitter
│   ├── uart_rx.v                   # 8N1 UART receiver (2-FF sync + 16x oversampling)
│   └── spi_master.v                # 4-mode full-duplex SPI master
├── scripts/
│   ├── show_metrics.py             # Extracts key PPA & signoff metrics from metrics.json
│   ├── wave_uart.do                # QuestaSim waveform script: UART 0x55 frame
│   ├── wave_uart_sync.do           # QuestaSim waveform script: 2-FF synchronizer
│   └── wave_spi.do                 # QuestaSim waveform script: SPI Mode 0 transfer
├── docs/
│   ├── architecture.drawio         # Editable RTL block diagram source
│   ├── architecture.png            # Rendered RTL block diagram
│   ├── wave_uart_0x55.png          # UART 0x55 waveform snapshot
│   ├── wave_uart_2ff_sync.png      # 2-FF sync waveform snapshot
│   ├── wave_spi_mode0.png          # SPI Mode 0 waveform snapshot
│   ├── layout_routed.png           # Full-die routed layout (OpenROAD)
│   ├── gds_zoom_20um.png           # 20x20 um GDSII close-up (KLayout)
│   └── reports/
│       ├── stat.rpt                # Yosys synthesis cell/area breakdown
│       ├── metrics.json            # Full 9-corner signoff metrics (optimized)
│       ├── summary.txt             # Condensed PPA/signoff summary (optimized)
│       ├── metrics_first.json      # Baseline signoff metrics (before slew fix)
│       ├── summary_first.txt       # Baseline summary (before slew fix)
│       ├── manufacturability.rpt   # DRC / LVS / Antenna signoff summary
│       └── lvs.netgen.rpt          # Netgen LVS verification report
├── config.json                     # Optimized LibreLane Sky130 configuration
└── config.first.json               # Initial baseline configuration (slew lab)
```

---

<a id="how-to-reproduce"></a>
## 🚀 How to Reproduce

### 1. Run RTL-to-GDSII Flow (LibreLane Docker)

```bash
docker run --rm -it \
  -u "$(id -u):$(id -g)" \
  -e HOME=/tmp \
  -e PDK_ROOT=/path/to/sky130/pdk \
  -v "$(pwd)":/work \
  -w /work \
  ghcr.io/librelane/librelane:3.0.14 \
  librelane config.json --run-tag good
```

### 2. Extract Signoff Metrics

```bash
python3 scripts/show_metrics.py runs/good
```

### 3. View QuestaSim Waveforms

```bash
vsim -view vsim.wlf -do scripts/wave_uart.do &
vsim -view vsim.wlf -do scripts/wave_uart_sync.do &
vsim -view vsim.wlf -do scripts/wave_spi.do &
```

---

<a id="engineering-notes--takeaways"></a>
## 📝 Engineering Notes & Takeaways

- **Why `48` Max-Slew Warnings Remain in `ss_100C_1v60`:** All `48` remaining slew warnings occur exclusively in the worst-case slow/hot/low-voltage corner (`ss`, `100 °C`, `1.60 V`), while all `tt` and `ff` corners are `0`. Pushing `DESIGN_REPAIR_MAX_SLEW_PCT` to `60%` causes out-of-memory failures on 16 GB hosts, and targeting only the `ss` corner introduces hold violations in `ff`. Thus, the `40%` margin + post-GRT repair configuration represents the balanced signoff point; in a tapeout flow, these `48` nets would be inspected individually for transition waiver or local upsizing.
- **Unreset FIFO Storage Saves Real Silicon:** Leaving the `sp_fifo` memory array unreset maps directly to `128` `sky130_fd_sc_hd__dfxtp_2` cells instead of larger resettable flip-flops, reducing both cell area and reset-tree routing congestion.
- **I/O Delay Budget on APB Combinational Read Path:** With default `20%` I/O delays (`4 ns` in + `4 ns` out) plus `0.25 ns` clock uncertainty, external constraints consume `41.25%` of the `20 ns` period on `paddr[1] → prdata[6]`. Scaling this block to `100 MHz` (`10 ns`) under fixed external delays would require registering `prdata` (adding 1 wait state) or tightening the APB interface timing budget.

---

<a id="author"></a>
<h2><strong>👨‍💻 Author</strong></h2>
<table>
  <tr>
    <td colspan="3" align="center">
      <br>
      <h2>⚡ Hoàng Ngọc Gia Bão</h2>
      <p><b>Integrated Circuit Design · FPT University</b></p>
      <br>
      <p><b>📬 Connect with me</b></p>
    </td>
  </tr>
  <tr>
    <td align="center" width="300">
      <br>
      <a href="mailto:baohoang037@gmail.com"><img src="https://img.shields.io/badge/EMAIL-1B365D?style=for-the-badge" alt="Email Gia Bão"></a>
      <p><a href="mailto:baohoang037@gmail.com">baohoang037@gmail.com</a></p>
    </td>
    <td align="center" width="300">
      <br>
      <a href="https://www.linkedin.com/in/hoang-ngoc-gia-bao-883124235/"><img src="https://img.shields.io/badge/LINKEDIN-0A66C2?style=for-the-badge" alt="Gia Bão on LinkedIn"></a>
      <p><a href="https://www.linkedin.com/in/hoang-ngoc-gia-bao-883124235/">View professional profile ↗</a></p>
    </td>
    <td align="center" width="300">
      <br>
      <a href="https://github.com/baohoang037"><img src="https://img.shields.io/badge/GITHUB-1B365D?style=for-the-badge&logo=github&logoColor=white" alt="Gia Bão on GitHub"></a>
      <p><a href="https://github.com/baohoang037">@baohoang037 ↗</a></p>
    </td>
  </tr>
</table>