# Task 26 – X / NaN Propagation and a Hidden Model Bug (VSDBabySoC)

**Name:** Divya  
**Topic:** Debug  
**Design used:** [manili/VSDBabySoC](https://github.com/manili/VSDBabySoC)  
**Tools:** Icarus Verilog (iverilog), GTKWave, sandpiper-saas, Ubuntu (VirtualBox)

---

## 1. Block Diagram (hand-drawn)

![Block diagram](images/drawing1_block.jpg)

VSDBabySoC has three blocks:

| Block | Job |
|---|---|
| **AVSDPLL** | Makes the CPU clock `CLK` from the reference clock `REF` |
| **RVMYTH** (RISC-V CPU) | Runs a program and outputs a 10-bit number `RV_TO_DAC[9:0]` |
| **AVSDDAC** (10-bit DAC) | Converts the number into a voltage `OUT` |

DAC formula: `OUT = VREFL + (D / 1023) × (VREFH − VREFL)`

---

## 2. Task

| Run | What was changed in the testbench |
|---|---|
| Baseline | Nothing (original testbench) |
| (a) | Reset never asserted (`reset = 1` changed to `reset = 0`) |
| (b) | `VREFH = 3.3;` commented out (VREFH left unassigned) |
| (c) | `VREFH = 0.0/0.0;` (NaN) |

---

## 3. Predictions (hand-drawn, made BEFORE simulation)

![Predictions](images/drawing2_predictions.jpg)

| Run | Predicted RV_TO_DAC | Predicted OUT |
|---|---|---|
| Baseline | Changing values | Staircase voltage |
| (a) No reset | X (unknown) | 0 |
| (b) VREFH unassigned | Same as baseline | 0 |
| (c) VREFH = NaN | Same as baseline | NaN |

---

## 4. Step 4 Answer + Hidden Bug (hand-drawn)

![NaN answer](images/drawing3_nan_answer.jpg)

**Can `VREFH == NaN` ever be true?**  
**No.** Under IEEE-754, NaN is *unordered*: every comparison with NaN is false, even `NaN == NaN`.
So the checks `if (VREFH == NaN)` and `if (VREFL == NaN)` in `avsddac.v` are dead code.

**Fix 1 – NaN check (`avsddac.v`):** NaN is the only value not equal to itself.

```verilog
// Before (never true)
else if (VREFH == NaN) begin
// After (true only for NaN)
else if (VREFH != VREFH) begin
```

**Fix 2 – Hidden model bug (`vsdbabysoc.v`):** while running (c), I found that the NaN never
reached the DAC. In the top module, `VREFH` and `OUT` are declared as 1-bit wires, so any real
value is cut down to 0 or 1:

```verilog
// Before
output wire OUT,
input  wire VREFH
// After
output real OUT,
input  real VREFH
```

This also explains the baseline: VREFH = 3.3 was cut to **1**, so the DAC output was
`D / 1023` instead of `3.3 × D / 1023`.
Example: `RV_TO_DAC = 0x276 = 630` gives `630 / 1023 = 0.6158` (seen in GTKWave).

---

## 5. Code

| File | Description |
|---|---|
| [code/original/testbench.v](code/original/testbench.v) | Original testbench (baseline) |
| [code/original/tb_a_noreset.v](code/original/tb_a_noreset.v) | Experiment (a) – no reset |
| [code/original/tb_b_vrefh_x.v](code/original/tb_b_vrefh_x.v) | Experiment (b) – VREFH unassigned |
| [code/original/tb_c_vrefh_nan.v](code/original/tb_c_vrefh_nan.v) | Experiment (c) – VREFH = NaN |
| [code/original/avsddac.v](code/original/avsddac.v) | Original DAC (with `== NaN` bug) |
| [code/original/vsdbabysoc.v](code/original/vsdbabysoc.v) | Original top module (1-bit VREFH/OUT) |
| [code/fixed/avsddac.v](code/fixed/avsddac.v) | Fixed DAC (`x != x` NaN check) |
| [code/fixed/vsdbabysoc.v](code/fixed/vsdbabysoc.v) | Fixed top module (real VREFH/OUT) |
| [code/run_commands.sh](code/run_commands.sh) | All commands used |

---

## 6. Simulation – Inputs (commands)

```bash
git clone https://github.com/manili/VSDBabySoC.git && cd VSDBabySoC
sandpiper-saas -i ./src/module/*.tlv -o rvmyth.v --bestsv --noline -p verilog --outdir ./src/module/

# Baseline
iverilog -o output/baseline/sim.out -DPRE_SYNTH_SIM -I src/include -I src/module src/module/testbench.v

# (a) no reset
sed -i 's/reset *= *1/reset = 0/g' src/module/tb_a_noreset.v
# (b) VREFH unassigned
sed -i 's/^\(\s*VREFH *=.*\)/\/\/ \1/' src/module/tb_b_vrefh_x.v
# (c) VREFH = NaN
sed -i 's/VREFH = 3.3;/VREFH = 0.0\/0.0;/' src/module/tb_c_vrefh_nan.v

# (c) with fixes
iverilog -g2012 -o output/c_fixed/sim.out -DPRE_SYNTH_SIM -I src_fixed/include -I src_fixed/module src_fixed/module/tb_c_vrefh_nan.v
```

Full list: [code/run_commands.sh](code/run_commands.sh)

---

## 7. Simulation – Outputs (GTKWave)

Signals shown: `REF`, `CLK`, `reset`, `RV_TO_DAC[9:0]`, `OUT` (`uut.dac.OUT` = real DAC voltage)

### Baseline
![Baseline](images/baseline_wave.png)
RV_TO_DAC changes normally; `uut.dac.OUT = D/1023` (e.g. 0.6158 for 0x276).

### (a) Reset never asserted
![No reset](images/a_wave.png)
RV_TO_DAC stays `xxx` (red) for the whole run. OUT stays 0 — the X is silently turned into 0 inside the DAC.

### (b) VREFH unassigned
![VREFH unassigned](images/b_wave.png)
CPU works normally, but OUT stays 0 because VREFH is 0.

### (c) VREFH = NaN – original code
![c original](images/c_original_wave.png)
OUT = 0, **not NaN** (different from my prediction).

Checking the VCD file shows NaN only in the testbench VREFH, not inside the DAC:
![c grep](images/c_original_grep.png)

Reason – VREFH and OUT are 1-bit wires in `vsdbabysoc.v`:
![ports bug](images/c_ports_bug.png)

### (c) VREFH = NaN – after both fixes
![c fixed grep](images/c_fixed_grep.png)
![c fixed wave](images/c_fixed_wave.png)
NaN now reaches the DAC input, the DAC output and the top OUT. Both OUT signals show `nan`.

Logs: [logs/](logs/)

---

## 8. Conclusion

My predictions for the baseline, (a) and (b) matched: an unreset CPU gave X on RV_TO_DAC, but OUT showed a clean 0 V because X and unassigned reals become 0.0 at the digital-to-real boundary, so the failure is silent.
For (c) I predicted OUT = NaN but got 0, because `VREFH` and `OUT` are 1-bit wires in the top module, which cut NaN to 0 (and 3.3 to 1 in the baseline).
Also, the `VREFH == NaN` checks can never be true under IEEE-754.
After changing the ports to `real` and the check to `VREFH != VREFH`, NaN correctly reached OUT.
