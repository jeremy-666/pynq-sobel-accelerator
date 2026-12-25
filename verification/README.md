# Sobel Accelerator Verification

## 1. Overview

This verification framework provides automated RTL
simulation, software golden model comparison, boundary
verification, consecutive start testing, and performance
evaluation for the Sobel accelerator.

The framework supports three hardware configurations:

- Baseline single-core Sobel accelerator
- V4 pipelined single-core Sobel accelerator
- V4 parallel quad-core Sobel accelerator

The verification framework does not modify the original
hardware RTL source files.

## 2. Environment

- Windows
- Python 3
- Icarus Verilog
- NumPy
- Pillow
- OpenCV
- Visual Studio Code

Install Python dependencies:

```bash
py -m pip install numpy pillow opencv-python
```

Check the simulation tools:

```bash
iverilog -V
vvp -V
```

## 3. Test Cases

All input images have a resolution of 256 x 256 pixels
with 8-bit grayscale pixel values.

| Test Case | Description |
|---|---|
| case1_uniform | Uniform image with pixel value 128 |
| case2_edge | Vertical black-white edge |
| case3_random | Random grayscale image with seed 42 |

The test cases verify uniform regions, edge detection,
zero-padding boundaries, and complex pixel patterns.

## 4. Golden Model

The Python golden model implements the Sobel operator
using two 3 x 3 convolution kernels.

The output magnitude is calculated as:

Magnitude = min(255, abs(Gx) + abs(Gy))

Zero padding is applied to the image boundaries.

The golden model generates reference images and HEX
files for pixel-by-pixel RTL output comparison.

## 5. Quad-Core Verification

The original 256 x 256 image is divided into four
129 x 129 overlapping tiles.

Each tile contains the required halo pixels for
correct convolution near the partition boundaries.

Four V4 accelerator instances process the tiles
in parallel using independent simulated BRAMs.

After processing, the overlapping output regions
are cropped and merged into a 256 x 256 image.

The merged output is compared against both the
software golden model and the V4 single-core output.

## 6. Verification Coverage

The testbenches verify:

- Correct pixel values
- Correct output pixel count
- Valid BRAM read and write addresses
- Valid write enable signals
- Duplicate pixel writes
- Missing pixel writes
- Unknown output values
- Simulation timeout
- Outer image boundaries
- Center partition boundaries
- Single-core and quad-core consistency
- Consecutive start without resetting the accelerator

## 7. Automated Regression Test

Run the complete verification framework from the
repository root:

```bash
py verification/run_regression.py
```

The regression script automatically:

1. Generates input test cases.
2. Generates software golden outputs.
3. Generates quad-core input tiles.
4. Compiles all six Verilog testbenches.
5. Executes RTL simulations.
6. Merges quad-core output tiles.
7. Compares output pixels.
8. Calculates performance metrics.
9. Generates verification reports.

Generated reports:

- verification/results/regression_report.txt
- verification/results/performance.csv

The program returns exit code 0 when all tests pass
and exit code 1 when verification fails.

## 8. Verification Results

| Configuration | Uniform | Edge | Random |
|---|---|---|---|
| Baseline Single | PASS | PASS | PASS |
| Baseline Consecutive | PASS | PASS | PASS |
| V4 Single | PASS | PASS | PASS |
| V4 Consecutive | PASS | PASS | PASS |
| V4 Quad | PASS | PASS | PASS |
| V4 Quad Consecutive | PASS | PASS | PASS |
| Single vs Quad | PASS | PASS | PASS |

Regression results:

- Total comparisons: 21
- Passed: 21
- Failed: 0
- Hardware frame outputs: 18
- Pixels compared against golden outputs: 1,179,648
- Incorrect pixels: 0
- Accuracy: 100%
- Maximum error: 0
- Mean error: 0
- Boundary errors: 0
- Center seam errors: 0
- Overall result: PASS

## 9. Performance Evaluation

The following results are obtained from RTL simulation.

| Architecture | Clock Cycles | Speedup |
|---|---:|---:|
| Baseline Single | 525827 | 1.0000x |
| V4 Single | 66823 | 7.8690x |
| V4 Quad | 17293 | 30.4069x |

At an assumed clock frequency of 100 MHz:

| Architecture | Processing Time |
|---|---:|
| Baseline Single | 5.25827 ms |
| V4 Single | 0.66823 ms |
| V4 Quad | 0.17293 ms |

Quad-core speedup over V4 single-core: 3.8642x

Parallel efficiency: 96.60%

## 10. Project Structure

```text
verification/
├── README.md
├── .gitignore
├── generate_testcases.py
├── golden_sobel.py
├── compare_results.py
├── generate_quad_testcases.py
├── merge_quad_results.py
├── merge_quad_consecutive_results.py
├── run_regression.py
├── tb_conv_single.v
├── tb_conv_consecutive.v
├── tb_conv_v4.v
├── tb_conv_v4_consecutive.v
├── tb_conv_quad.v
├── tb_conv_quad_consecutive.v
├── testcases/
├── expected/
├── quad_testcases/
└── results/
```

Input images, golden outputs, simulation binaries,
and simulation results are generated automatically.

## 11. Limitations

The quad-core architecture is verified using four
parallel RTL instances with independent simulated BRAMs.

Performance results do not include DMA transfer,
host software overhead, memory bandwidth limitations,
or FPGA implementation timing.

Consecutive start tests issue a new start signal
after the previous operation has completed.

Busy-state start behavior and other image dimensions
are outside the current verification scope.

Physical FPGA integration requires separate validation.