# A70Q Factory-Frequency Validation Report

## Scope

This report distinguishes values confirmed from the supplied A70Q runtime
hardware map from values present in the kernel source or Device Tree.

## Runtime-confirmed hardware table

| Domain | Confirmed runtime evidence | Maximum | Status |
|---|---|---:|---|
| CPU policy0 (CPU 0-5) | `cpufreq/scaling_available_frequencies` | 1708800 kHz | Confirmed by runtime table |
| CPU policy6 (CPU 6-7) | `cpufreq/scaling_available_frequencies` | 2016000 kHz | Confirmed by runtime table |
| Adreno 612 / KGSL | `soc:qcom,kgsl-busmon` | 745 MHz | Confirmed by runtime table |
| LLCC bandwidth vote | `cpu-cpu-llcc-bw` devfreq | 14236 MB/s unit | Confirmed by runtime table |
| DDR bandwidth vote | `cpu-llcc-ddr-bw` devfreq | 6881 MB/s unit | Confirmed by runtime table |
| L3 policy6 | `cpu6-cpu-l3-lat` devfreq | 1363200000 Hz | Confirmed by runtime table |

The CPU, GPU, LLCC and DDR values above are hardware/software observations
from the supplied archive. They are not extrapolated percentages or arbitrary
overclock values.

## GPU speed-bin determination

The runtime KGSL table exposes:

`745, 700, 550, 435, 290 MHz`

The live A70Q thermal interfaces also report `max_clock_mhz=745`. This matches
the 745 MHz speed-bin block in `sm6150-gpu.dtsi` for speed-bin `156`.

The supplied archive does not include a direct numeric eFuse read or a signed
silicon-bin proof. Therefore, while the active runtime table is consistent
with the 156 bin and definitively excludes 895 MHz at runtime, the exact
eFuse value cannot be claimed from the archive alone. The 895 MHz table is
present only for speed-bin `187` and has not been enabled.

## Source-table cross-reference

| Speed bin | Maximum in source DTS |
|---:|---:|
| 0 | 845 MHz |
| 177 | 845 MHz |
| 187 | 895 MHz |
| 156 | 745 MHz |
| 136 | 650 MHz |
| 105 | 500 MHz |
| 73 | 350 MHz |

No GPU frequency above 745 MHz was written into the source or final build
configuration.

## DDR, LLCC and interconnect

The source DTS and runtime archive agree on the maximum listed bandwidth
votes:

- LLCC: 2288, 4577, 7110, 9155, 12298, 14236
- DDR: 762, 1144, 1720, 2086, 2597, 2929, 3879, 5161, 5931, 6881

The current build preserves `bw_hwmon`, `mem_latency`, `compute` and
`bw_vbif` runtime governors where present. It does not replace them with
one constant DDR or LLCC vote. Sustained maximum achievement requires a real
load and an actual runtime vote trace.

## UFS and storage

The runtime archive shows:

- UFS host `1d84000.ufshc`
- UFS PHY `1d87000.ufsphy_mem`
- UFS ICE `1d90000.ufsice`

The source DTS lists core 50-200 MHz, UniPro 37.5-150 MHz and ICE 75-300 MHz.
The runtime capture does not provide a successful sustained UFS mode/frequency
measurement. No storage clock was raised beyond the DTS clock table.

## Thermal and voltage safety

- GPU runtime reports `thermal_pwrlevel=0`, `throttling=1`, and
  `max_clock_mhz=745`.
- CPU thermal, LMH/DCVS and cooling nodes remain enabled and unchanged.
- The GPU GDSC, CPU OPP, voltage and thermal dependencies were not rewritten.
- The performance CPU governor is a policy change only; it cannot extend a
  CPU policy above `cpuinfo_max_freq`.
- A GPU value of 895 MHz was not adopted because it is a bin-187 source entry,
  not the active A70Q runtime table.

## Build and build-path validation

- Linux source version: `4.14.357-openela`
- `olddefconfig` succeeds for the A70Q profile.
- Full kernel and module build succeeds with the final configuration.
- Final artifacts include `Image`, `vmlinux`, `sm6150.dtb`, and 12 A70Q DTBO
  files.
- `build.sh` has separate `out-a70q` and `a70q_temp_defconfig` paths.
- A70Q preparation copies AnyKernel3 into a build-output-local directory.
- `build_kernel.sh` remains the independent A71 build path.

## Remaining validation

No claim of 895 MHz, CPU sustained operation at policy maxima, actual DDR
clock, GPU sustained-load frequency, UFS mode/frequency, or silicon bin is
made without a live runtime sample. The supplied runtime archive confirms
the listed maximum OPP tables and maximums, but sustained-load validation
requires repeated Android-side measurements over a stable thermal window.
