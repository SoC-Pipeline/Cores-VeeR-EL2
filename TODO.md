# TODO

1. 理解仓库，理解文档
1. 梳理流程

## 需求： 整理脚本

1. 仿真冒烟测试
  - 将 verilator 仿真执行起来，debug它
  - pip 使用 venv 创建 .venv 目录来维护环境
  - 注意调试通过
  - 命令整理到 build.sh 中，默认输出help，build.sh sim 执行冒烟测试

1. 其他流程相关的冒烟测试
  ./build.sh lint
  ./build.sh synth -> vivado
  ./build.sh clean -> 清理临时文件

## 环境

1. 加载环境工具

module load riscv-toolchain/master-v20251230
module load openEDA/sv2v
module load openEDA/yosys/v0.64
module load openEDA/openSTA/master
module load openEDA/verilator/v5.010
module load xilinx/v2021.1

1. pip 包相关使用 venv:

```
python3 -m venv .venv
source .venv/bin/activate
```
