# Repository Guidelines

## Project Structure & Module Organization

This repository contains the VeeR EL2 RISC-V core RTL and verification collateral. Core SystemVerilog lives in `design/`, organized by block: `dbg`, `dec`, `dmi`, `exu`, `ifu`, `include`, `lib`, and `lsu`. Top-level simulation support is in `testbench/`, with example assembly/C tests in `testbench/asm`, focused tests in `testbench/tests`, AXI mux RTL in `testbench/axi4_mux`, and DPI/OpenOCD helpers in subdirectories. Python cocotb/PyUVM verification lives under `verification/block` and `verification/top`. Configuration generation is in `configs/`; reusable scripts and simulator Makefiles are in `tools/`; Sphinx documentation is in `docs/`; OpenSpec artifacts are in `openspec/`.

## Build, Test, and Development Commands

Set `RV_ROOT` before most commands:

```bash
export RV_ROOT=$(pwd)
pip install -r requirements.txt
```

Generate or update a core configuration:

```bash
$RV_ROOT/configs/veer.config -target=default
```

Build and run the default Verilator hello-world simulation:

```bash
make -f $RV_ROOT/tools/Makefile
```

Run a specific test or build only its program image:

```bash
make -f $RV_ROOT/tools/Makefile verilator TEST=cmark
make -f $RV_ROOT/tools/Makefile program.hex TEST=hello_world
```

Build docs with Sphinx:

```bash
make -C docs html
```

Run top-level PyUVM tests:

```bash
cd verification/top/test_pyuvm
python -m pytest -sv test_pyuvm.py
```

## Coding Style & Naming Conventions

Use existing SystemVerilog style in nearby RTL: block-oriented module names, lowercase signal names with underscores, and active-low reset suffixes such as `rst_l`. Avoid hand-editing generated snapshots; change `configs/veer.config` inputs instead. Python verification uses Black with `line-length = 100` and isort `profile = "black"` from `verification/block/pyproject.toml`; lint sessions use isort, Black, and flake8 via `verification/block/noxfile.py`.

## Testing Guidelines

Prefer the smallest test level that covers the change: assembly/C tests under `testbench/asm` or `testbench/tests`, block PyUVM tests under `verification/block/<block>`, and top tests under `verification/top`. Name Python tests `test_*.py` and PyUVM modules after the behavior, for example `test_irq.py` or `test_gateway`. Include simulator, target, `TEST`, and relevant `CONF_PARAMS` in failure reports.

## Commit & Pull Request Guidelines

Recent history uses concise subjects, often scoped: `docs: Fix typo`, `ci: Update RISC-V toolchain...`, `riscof: Fix RISCOF configuration...`. Follow `<area>: <imperative summary>` when possible. Pull requests should describe RTL, verification, or documentation impact; list commands run; link related issues or OpenSpec changes; and call out required tools, licenses, or generated artifacts.

## Agent-Specific Instructions

Do not overwrite generated configuration snapshots unless the task requires regeneration. Preserve third-party contents under `third_party/` unless explicitly updating dependencies. For OpenSpec-driven work, read `openspec/changes/<name>/proposal.md`, `design.md`, and `tasks.md` before editing implementation files.
