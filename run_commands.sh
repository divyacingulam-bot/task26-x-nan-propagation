#!/bin/bash
# Task 26 - X / NaN propagation in VSDBabySoC
# All commands used, in order. Run from your home folder.

# ---------- Setup ----------
sudo apt install -y git iverilog gtkwave python3-pip
pip3 install pyyaml click sandpiper-saas --break-system-packages
cd ~ && git clone https://github.com/manili/VSDBabySoC.git && cd VSDBabySoC
sandpiper-saas -i ./src/module/*.tlv -o rvmyth.v --bestsv --noline -p verilog --outdir ./src/module/

# ---------- Baseline ----------
mkdir -p output/baseline
iverilog -o output/baseline/sim.out -DPRE_SYNTH_SIM -I src/include -I src/module src/module/testbench.v
(cd output/baseline && ./sim.out)

# ---------- Make experiment testbenches ----------
cp src/module/testbench.v src/module/tb_a_noreset.v
sed -i 's/reset *= *1/reset = 0/g' src/module/tb_a_noreset.v

cp src/module/testbench.v src/module/tb_b_vrefh_x.v
sed -i 's/^\(\s*VREFH *=.*\)/\/\/ \1/' src/module/tb_b_vrefh_x.v

cp src/module/testbench.v src/module/tb_c_vrefh_nan.v
sed -i 's/VREFH = 3.3;/VREFH = 0.0\/0.0;/' src/module/tb_c_vrefh_nan.v

# ---------- Run experiments (original code) ----------
for tb in a_noreset b_vrefh_x c_vrefh_nan; do
  mkdir -p output/$tb
  iverilog -o output/$tb/sim.out -DPRE_SYNTH_SIM -I src/include -I src/module src/module/tb_$tb.v
  (cd output/$tb && ./sim.out)
done

# Check where NaN appears in (c)
grep -i nan output/c_vrefh_nan/pre_synth_sim.vcd
grep '\$var real' output/c_vrefh_nan/pre_synth_sim.vcd
grep -n "VREF\|OUT" src/module/vsdbabysoc.v

# ---------- Apply fixes in a copy ----------
cp -r src src_fixed
sed -i 's/input  wire VREFH/input  real VREFH/; s/output wire OUT/output real OUT/' src_fixed/module/vsdbabysoc.v
sed -i 's/(VREFH == NaN)/(VREFH != VREFH)/g; s/(VREFL == NaN)/(VREFL != VREFL)/g' src_fixed/module/avsddac.v

# ---------- Run (c) again with fixes ----------
mkdir -p output/c_fixed
iverilog -g2012 -o output/c_fixed/sim.out -DPRE_SYNTH_SIM -I src_fixed/include -I src_fixed/module src_fixed/module/tb_c_vrefh_nan.v
(cd output/c_fixed && ./sim.out)
grep -i nan output/c_fixed/pre_synth_sim.vcd

# View any waveform with:  gtkwave output/<folder>/pre_synth_sim.vcd
