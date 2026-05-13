#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV_DIR="${VENV_DIR:-${ROOT_DIR}/.venv}"

COLOR_CLEAR=$'\033[0m'
COLOR_RED=$'\033[0;31m'
COLOR_GREEN=$'\033[1;32m'
COLOR_YELLOW=$'\033[1;33m'
COLOR_WHITE=$'\033[1;37m'

usage() {
  cat <<'EOF'
Usage: ./build.sh <command> [args]

Commands:
  env                  Create .venv and install repository Python requirements
  sim [test]           Run a Verilator smoke simulation (default: hello_world)
  lint                 Run Python verification lint and SystemVerilog lint
  clean                Remove local build, simulation, and report artifacts
  help                 Show this help

Environment overrides:
  BUS=axi|ahb          Simulation bus selection (default: axi)
  COVERAGE=all|branch|toggle|functional
                       Enable Verilator coverage for sim (default: disabled)
  DEBUG=1              Enable waveform/debug build options for sim
  USER_MODE=1          Enable user-mode configuration for sim
  ICACHE_WAYPACK=0|1   Set icache_waypack for sim (default: 0)
  DCLS_ENABLE=1        Enable lockstep configuration for sim
  TB_EXTRA_ARGS=...    Extra runtime arguments for the Verilator testbench
  USE_CCACHE=1         Keep Verilator C++ compilation behind ccache
  VENV_DIR=path        Python virtualenv directory (default: .venv)

Examples:
  ./build.sh env
  ./build.sh sim
  DEBUG=1 ./build.sh sim cmark
  COVERAGE=branch BUS=ahb ./build.sh sim hello_world
  ./build.sh lint
  ./build.sh clean
EOF
}

log() {
  echo "${COLOR_WHITE}==>${COLOR_CLEAR} $*"
}

die() {
  echo "${COLOR_RED}error:${COLOR_CLEAR} $*" >&2
  exit 1
}

have_cmd() {
  command -v "$1" >/dev/null 2>&1
}

setup_modules() {
  if have_cmd module; then
    module load riscv-toolchain/master-v20251230 || true
    module load openEDA/sv2v || true
    module load openEDA/yosys/v0.64 || true
    module load openEDA/openSTA/master || true
    module load openEDA/verilator/v5.010 || true
  fi
}

ensure_env() {
  export RV_ROOT="${RV_ROOT:-${ROOT_DIR}}"
  export PYTHONUNBUFFERED="${PYTHONUNBUFFERED:-1}"
  setup_modules
}

ensure_venv() {
  ensure_env
  if [[ ! -d "${VENV_DIR}" ]]; then
    log "creating Python virtualenv at ${VENV_DIR}"
    python3 -m venv "${VENV_DIR}"
  fi
  # shellcheck disable=SC1091
  source "${VENV_DIR}/bin/activate"
  python -m pip install --upgrade pip
  pip install -r "${ROOT_DIR}/requirements.txt"
}

check_toolchain_for_sim() {
  have_cmd verilator || die "verilator not found; load the Verilator module or update PATH"
  if ! have_cmd riscv64-unknown-elf-gcc && ! have_cmd riscv32-unknown-elf-gcc; then
    die "RISC-V GCC toolchain not found; load riscv-toolchain/master-v20251230 or update PATH"
  fi
  have_cmd meson || die "meson not found; run './build.sh env' or install meson"
  perl -MBit::Vector -e 1 >/dev/null 2>&1 || die "Perl module Bit::Vector not found; install it before running configs/veer.config"
  [[ -f "${ROOT_DIR}/third_party/picolibc/meson.build" ]] || die "third_party/picolibc is not initialized; run 'git submodule update --init --recursive'"
}

common_conf_params() {
  local params="-set bitmanip_zba -set bitmanip_zbb -set bitmanip_zbc -set bitmanip_zbe -set bitmanip_zbf -set bitmanip_zbp -set bitmanip_zbr -set bitmanip_zbs -set=fpga_optimize=0"

  if [[ "${USER_MODE:-0}" == "1" ]]; then
    params="-set=user_mode=1 -set=smepmp=1 ${params}"
  fi

  if [[ "${DCLS_ENABLE:-0}" == "1" ]]; then
    params="-set lockstep_enable=1 -set lockstep_regfile_enable=1 ${params}"
  fi

  params="-set=icache_waypack=${ICACHE_WAYPACK:-0} ${params}"

  case "${BUS:-axi}" in
    axi) echo "-set build_axi4 ${params}" ;;
    ahb) echo "-set build_ahb_lite ${params}" ;;
    *) die "unknown BUS='${BUS}'; expected axi or ahb" ;;
  esac
}

verilator_warning_flags() {
  local no_implicit="-Wno-IMPLICITSTATIC"
  local version_raw version_num

  version_raw="$(verilator --version 2>/dev/null | awk '{print $2}')"
  version_num="${version_raw//./}"

  if [[ -n "${version_num}" && "${version_num}" =~ ^[0-9]+$ && "${version_num}" -lt 5006 ]]; then
    no_implicit="-Wno-IMPLICIT"
  fi

  echo "${no_implicit} -Wno-TIMESCALEMOD -Wno-ASCRANGE -Wno-CASEINCOMPLETE -Wno-INITIALDLY -Wno-WIDTH -Wno-UNOPTFLAT -Wno-LATCH"
}

picolibc_multilib() {
  local multilibs
  multilibs="$(riscv64-unknown-elf-gcc --print-multi-lib 2>/dev/null || true)"

  if grep -q '^rv32imc/ilp32;' <<<"${multilibs}"; then
    echo "rv32imc/ilp32"
  elif grep -q '^rv32imac/ilp32;' <<<"${multilibs}"; then
    echo "rv32imac/ilp32"
  else
    die "RISC-V GCC does not provide rv32imc/ilp32 or rv32imac/ilp32 multilib"
  fi
}

run_env() {
  ensure_venv
  log "environment ready"
  echo "RV_ROOT=${RV_ROOT}"
  echo "VENV_DIR=${VENV_DIR}"
}

run_sim() {
  ensure_env
  check_toolchain_for_sim

  local test_name="${1:-hello_world}"
  local coverage_arg=()
  local debug_arg=()
  local run_dir_suffix=""
  local run_dir
  local conf_params
  local verilator_warnings
  local picolibc_lib

  conf_params="$(common_conf_params)"
  verilator_warnings="$(verilator_warning_flags)"
  picolibc_lib="$(picolibc_multilib)"

  if [[ "${DEBUG:-0}" == "1" ]]; then
    run_dir_suffix="${run_dir_suffix}_debug"
  fi

  if [[ -n "${COVERAGE:-}" ]]; then
    coverage_arg=("COVERAGE=${COVERAGE}")
    run_dir_suffix="${run_dir_suffix}_${COVERAGE}"
  fi

  if [[ "${DEBUG:-0}" == "1" ]]; then
    debug_arg=("debug=1")
  fi

  run_dir="${SIM_DIR:-${ROOT_DIR}/run_${test_name}_${BUS:-axi}${run_dir_suffix}}"

  mkdir -p "${run_dir}"
  log "running Verilator smoke test '${test_name}' in ${run_dir}"
  log "CONF_PARAMS=${conf_params}"
  log "PICOLIBC_MULTILIB=${picolibc_lib}"

  if [[ "${USE_CCACHE:-0}" != "1" ]]; then
    export OBJCACHE=""
  else
    export CCACHE_DIR="${CCACHE_DIR:-${ROOT_DIR}/.ccache}"
    export CCACHE_TEMPDIR="${CCACHE_TEMPDIR:-${ROOT_DIR}/.ccache/tmp}"
    mkdir -p "${CCACHE_DIR}" "${CCACHE_TEMPDIR}"
  fi

  make -j"$(nproc)" -C "${run_dir}" -f "${RV_ROOT}/tools/Makefile" verilator \
    CONF_PARAMS="${conf_params}" \
    TEST="${test_name}" \
    PICOLIBC_MULTILIB="${picolibc_lib}" \
    VERILATOR_SKIP_WARNINGS="${verilator_warnings}" \
    "${coverage_arg[@]}" \
    "${debug_arg[@]}"

  echo "${COLOR_GREEN}simulation passed:${COLOR_CLEAR} ${test_name}"
}

run_lint() {
  ensure_env

  if [[ ! -d "${VENV_DIR}" ]]; then
    log "virtualenv not found; creating it before Python lint"
    ensure_venv
  else
    # shellcheck disable=SC1091
    source "${VENV_DIR}/bin/activate"
  fi

  have_cmd nox || pip install nox

  log "running Python verification lint"
  (
    cd "${ROOT_DIR}/verification/block"
    nox -s test_lint
  )

  log "running SystemVerilog lint with Verible"
  have_cmd verible-verilog-lint || die "verible-verilog-lint not found; load/install Verible"

  mapfile -t sv_files < <(find "${ROOT_DIR}/design" -type f \( -name '*.sv' -o -name '*.v' -o -name '*.vh' \) | sort)
  if [[ "${#sv_files[@]}" -eq 0 ]]; then
    die "no SystemVerilog files found under design/"
  fi

  verible-verilog-lint --waiver_files="${ROOT_DIR}/violations.waiver" "${sv_files[@]}"
  echo "${COLOR_GREEN}lint passed${COLOR_CLEAR}"
}

run_clean() {
  ensure_env
  log "cleaning Makefile-managed artifacts"
  make -f "${RV_ROOT}/tools/Makefile" clean >/dev/null || true

  log "cleaning local workflow artifacts"
  find "${ROOT_DIR}" -maxdepth 1 -type d \
    \( -name 'run_*' -o -name 'test_results' -o -name 'results' -o -name 'webpage_*' \) \
    -prune -exec rm -rf {} +

  find "${ROOT_DIR}" -maxdepth 2 -type f \
    \( -name '*.log' -o -name '*.vcd' -o -name '*.csv' -o -name '*.dat' -o -name '*.info' -o -name 'results.xml' \) \
    -delete

  echo "${COLOR_GREEN}clean complete${COLOR_CLEAR}"
}

main() {
  local cmd="${1:-help}"
  if [[ $# -gt 0 ]]; then
    shift
  fi

  case "${cmd}" in
    help|-h|--help) usage ;;
    env) run_env "$@" ;;
    sim) run_sim "$@" ;;
    lint) run_lint "$@" ;;
    clean) run_clean "$@" ;;
    *) usage; die "unknown command '${cmd}'" ;;
  esac
}

main "$@"
