import sys
import subprocess
import re
import csv
import time
import shutil

from pathlib import Path
from datetime import datetime


ROOT = Path(__file__).resolve().parent.parent
BASE = ROOT / "verification"
RESULTS = BASE / "results"

RESULTS.mkdir(parents=True, exist_ok=True)

REPORT = RESULTS / "regression_report.txt"
CSV_FILE = RESULTS / "performance.csv"

PYTHON = sys.executable

V4 = "conv_speed_up_pipeline_in_read_pixel_v4.v"

CASES = [
    "case1_uniform",
    "case2_edge",
    "case3_random"
]

CLOCK_MHZ = 100

logs = []
performance = []

passed = 0
failed = 0


def log(message=""):

    message = str(message)

    print(message)
    logs.append(message)


def run(command):

    log()
    log("$ " + " ".join(map(str, command)))

    result = subprocess.run(
        command,
        cwd=ROOT,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=180
    )

    log(result.stdout)

    if result.returncode != 0:

        raise RuntimeError(
            f"Command failed: {result.returncode}"
        )

    return result.stdout


def python_script(filename, *args):

    return run([
        PYTHON,
        f"verification/{filename}",
        *args
    ])


def compile_tb(top, source, output):

    run([
        "iverilog",
        "-g2012",
        "-s", top,
        "-o", f"verification/results/{output}",
        source,
        f"verification/{top}.v"
    ])


def simulate(filename, *args):

    return run([
        "vvp",
        f"verification/results/{filename}",
        *args
    ])


def compare(expected, actual, name):

    global passed, failed

    try:

        output = python_script(
            "compare_results.py",
            expected,
            actual
        )

        if "RESULT: PASS" not in output:

            raise RuntimeError(
                "PASS result not found"
            )

        passed += 1

        log(f"[PASS] {name}")

    except Exception as error:

        failed += 1

        log(f"[FAIL] {name}")
        log(error)


def compare_golden(case, filename, name):

    compare(
        f"verification/expected/{case}_golden.hex",
        f"verification/results/{filename}",
        name
    )


def get_cycles(output):

    return [
        int(value)
        for value in re.findall(
            r"Elapsed cycles:\s*(\d+)",
            output
        )
    ]


def record_performance(mode, case, cycles):

    processing_ms = cycles / (CLOCK_MHZ * 1000)

    fps = CLOCK_MHZ * 1000000 / cycles

    performance.append({
        "Architecture": mode,
        "Test Case": case,
        "Clock Cycles": cycles,
        "Clock MHz": CLOCK_MHZ,
        "Processing Time (ms)": round(processing_ms, 6),
        "Theoretical FPS": round(fps, 2)
    })


def record_cycles(mode, cases, output):

    cycles = get_cycles(output)

    if len(cycles) != len(cases):

        raise RuntimeError(
            f"{mode}: expected {len(cases)} "
            f"cycle counts, got {len(cycles)}"
        )

    for case, count in zip(cases, cycles):

        record_performance(
            mode,
            case,
            count
        )


def generate_testcases():

    log("=" * 60)
    log("GENERATING TEST CASES")
    log("=" * 60)

    python_script("generate_testcases.py")
    python_script("golden_sobel.py")
    python_script("generate_quad_testcases.py")


def compile_all():

    log("=" * 60)
    log("COMPILING ALL TESTBENCHES")
    log("=" * 60)

    compile_tb(
        "tb_conv_single",
        "conv.v",
        "sim_single.vvp"
    )

    compile_tb(
        "tb_conv_consecutive",
        "conv.v",
        "sim_consecutive.vvp"
    )

    compile_tb(
        "tb_conv_v4",
        V4,
        "sim_v4.vvp"
    )

    compile_tb(
        "tb_conv_v4_consecutive",
        V4,
        "sim_v4_consecutive.vvp"
    )

    compile_tb(
        "tb_conv_quad",
        V4,
        "sim_quad.vvp"
    )

    compile_tb(
        "tb_conv_quad_consecutive",
        V4,
        "sim_quad_consecutive.vvp"
    )


def test_single(mode, simulator, suffix):

    log("=" * 60)
    log(mode)
    log("=" * 60)

    for case in CASES:

        filename = f"{case}_{suffix}.hex"

        output = simulate(
            simulator,
            f"+INPUT=verification/testcases/{case}.hex",
            f"+OUTPUT=verification/results/{filename}"
        )

        record_cycles(
            mode,
            [case],
            output
        )

        compare_golden(
            case,
            filename,
            f"{mode}: {case}"
        )


def test_consecutive(mode, simulator, suffix):

    log("=" * 60)
    log(mode)
    log("=" * 60)

    output = simulate(simulator)

    record_cycles(
        mode,
        CASES,
        output
    )

    for index, case in enumerate(CASES, start=1):

        filename = f"case{index}_{suffix}.hex"

        compare_golden(
            case,
            filename,
            f"{mode}: {case}"
        )


def test_quad():

    log("=" * 60)
    log("V4 QUAD CORE")
    log("=" * 60)

    for case in CASES:

        output = simulate(
            "sim_quad.vvp",
            f"+CASE={case}"
        )

        record_cycles(
            "V4 Quad",
            [case],
            output
        )

        python_script(
            "merge_quad_results.py",
            case
        )

        compare_golden(
            case,
            f"{case}_quad.hex",
            f"V4 Quad: {case}"
        )

        compare(
            f"verification/results/{case}_v4.hex",
            f"verification/results/{case}_quad.hex",
            f"Single vs Quad: {case}"
        )


def test_quad_consecutive():

    log("=" * 60)
    log("V4 QUAD CONSECUTIVE")
    log("=" * 60)

    output = simulate(
        "sim_quad_consecutive.vvp"
    )

    record_cycles(
        "V4 Quad Consecutive",
        CASES,
        output
    )

    for case in CASES:

        python_script(
            "merge_quad_consecutive_results.py",
            case
        )

        compare_golden(
            case,
            f"{case}_quad_consecutive.hex",
            f"V4 Quad Consecutive: {case}"
        )


def save_performance():

    fields = [
        "Architecture",
        "Test Case",
        "Clock Cycles",
        "Clock MHz",
        "Processing Time (ms)",
        "Theoretical FPS"
    ]

    with open(
        CSV_FILE,
        "w",
        newline="",
        encoding="utf-8-sig"
    ) as file:

        writer = csv.DictWriter(
            file,
            fieldnames=fields
        )

        writer.writeheader()
        writer.writerows(performance)


def performance_summary():

    log()
    log("=" * 60)
    log("PERFORMANCE SUMMARY")
    log("=" * 60)

    averages = {}

    for mode in [
        "Baseline Single",
        "V4 Single",
        "V4 Quad"
    ]:

        values = [
            item["Clock Cycles"]
            for item in performance
            if item["Architecture"] == mode
        ]

        if values:

            averages[mode] = sum(values) / len(values)

            log(
                f"{mode}: "
                f"{averages[mode]:.2f} cycles"
            )

    if len(averages) == 3:

        baseline = averages["Baseline Single"]
        single = averages["V4 Single"]
        quad = averages["V4 Quad"]

        log(
            f"V4 Single speedup: "
            f"{baseline / single:.4f}x"
        )

        log(
            f"V4 Quad speedup: "
            f"{baseline / quad:.4f}x"
        )

        log(
            f"Quad vs Single speedup: "
            f"{single / quad:.4f}x"
        )

        log(
            f"Parallel efficiency: "
            f"{single / quad / 4 * 100:.2f}%"
        )

    log("Performance is based on RTL simulation.")
    log("Board and DMA overhead are not included.")


def main():

    start_time = time.perf_counter()

    fatal_error = False

    log("=" * 60)
    log("SOBEL ACCELERATOR REGRESSION TEST")
    log("=" * 60)

    log(
        "Date: "
        + datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    )

    try:

        for tool in ["iverilog", "vvp"]:

            if shutil.which(tool) is None:

                raise RuntimeError(
                    f"Required tool not found: {tool}"
                )

        generate_testcases()

        compile_all()

        test_single(
            "Baseline Single",
            "sim_single.vvp",
            "single"
        )

        test_consecutive(
            "Baseline Consecutive",
            "sim_consecutive.vvp",
            "consecutive"
        )

        test_single(
            "V4 Single",
            "sim_v4.vvp",
            "v4"
        )

        test_consecutive(
            "V4 Consecutive",
            "sim_v4_consecutive.vvp",
            "v4_consecutive"
        )

        test_quad()

        test_quad_consecutive()

    except Exception as error:

        fatal_error = True

        log()
        log("[FATAL ERROR]")
        log(error)

    finally:

        performance_summary()

        save_performance()

        elapsed = time.perf_counter() - start_time

        log()
        log("=" * 60)
        log("FINAL REGRESSION SUMMARY")
        log("=" * 60)

        log(f"Total comparisons: {passed + failed}")
        log(f"Passed: {passed}")
        log(f"Failed: {failed}")
        log(f"Fatal error: {fatal_error}")
        log(f"Elapsed time: {elapsed:.2f} seconds")

        success = (
            passed == 21
            and failed == 0
            and not fatal_error
            and len(performance) == 18
        )

        if success:

            log("OVERALL RESULT: PASS")

        else:

            log("OVERALL RESULT: FAIL")

        log(f"Report: {REPORT}")
        log(f"Performance CSV: {CSV_FILE}")

        REPORT.write_text(
            "\n".join(logs),
            encoding="utf-8"
        )

    return 0 if success else 1


if __name__ == "__main__":

    sys.exit(main())