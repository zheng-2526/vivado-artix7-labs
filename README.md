# Vivado Artix-7 实验合集

本仓库包含 14 个可独立构建和下载的 FPGA 实验，目标板卡为 **FPGA-A7-PRJ-UDB-V1.3**，目标器件为 **XC7A200T-FBG676-2**。实验按目录分开，每个目录都有 Verilog、引脚约束、下载说明和对应的比特流。

## 实验目录

| 编号 | 实验 |
|---:|---|
| 01 | [32 位加法器](course_labs/1_adder/) |
| 02 | [基础有符号乘法器](course_labs/2_multiply/) |
| 03 | [32 × 32 位寄存器堆](course_labs/3_regfile/) |
| 04 | [32 位 ALU 和循环右移](course_labs/4_alu/) |
| 05 | [指令 ROM](course_labs/5_inst_rom/) |
| 06 | [单周期 CPU](course_labs/6_single_cycle_cpu/) |
| 07 | [多周期 CPU](course_labs/7_multi_cycle_cpu/) |
| 08 | [五级流水线 CPU](course_labs/8_pipeline_cpu/) |
| 09 | [基 4 Booth 乘法器](course_labs/9_booth/) |
| 10 | [Wallace 树乘法器](course_labs/10_wallace/) |
| 11 | [带 MUL 指令的单周期 CPU](course_labs/11_single_cycle_mul/) · [单文件中文讲解版](course_labs/11_single_cycle_mul/walkthrough/11single_cycle_mul_SW_STEP1.v) |
| 12 | [数据 RAM](course_labs/12_data_ram/) |
| 13 | [BCD、计数器与引脚演示](course_labs/13_digital_logic/) |
| 14 | [多周期 CPU 求整数平方根（MULTU、MFLO）· 源码位置与验收步骤](course_labs/14_multi_cycle_sqrt/) · [单文件源码](course_labs/14_multi_cycle_sqrt/multi_cycle_sqrt.v) · [完整实验包](downloads/14multi_cycle_sqrt_SW_STEP1.zip?raw=true) |

## 下载到板上

进入实验目录，可以在 `bitstream` 下下载对应的 `.bit`。板卡通电并通过 USB 下载线连接电脑后，在 Vivado 2019.2 的 **Hardware Manager → Open Target → Auto Connect** 连接设备，再选 **Program Device** 和当前实验的文件。每次下载一个实验。参见 [上板操作与验收用例](docs/board-guide.md)。

## 从源码构建

**实验 14** 有独立的构建脚本。解压[完整实验包](downloads/14multi_cycle_sqrt_SW_STEP1.zip?raw=true)后双击 `build.bat`，或在 [14_multi_cycle_sqrt](course_labs/14_multi_cycle_sqrt/) 目录运行 `vivado -mode batch -source build.tcl`。新生成的比特流在该目录的 `build/` 下。实验包内的中文源码采用 GBK 编码，适合在中文版 Windows 上用 Vivado 2019.2 打开。

**实验 01～13** 使用以下脚本。把仓库克隆到短英文路径，并在 Vivado 2019.2 的命令行环境下运行以下命令。构建产物写入 `course_output/bit/`，报告写入 `course_output/reports/`。

~~~powershell
vivado -mode batch -source .\scripts\build_course_labs.tcl
~~~

也可用 `-tclargs` 指定一个或多个实验目录名，例如 `-tclargs 4_alu 11_single_cycle_mul`。

如果 Vivado 2019.2 显示中文注释乱码，可以下载 [GBK 编码的主要实验源码](downloads/Vivado2019.2-GBK-comments.zip)，其中包括加法器、ALU 和单周期 CPU 的 MUL 阶乘实验。代码内容与对应的 UTF-8 源码一致。

课程示例来源、调整范围和检查点信息见 [来源说明](PROVENANCE.md)。Vivado 构建与实物上板验证分别记录，实验箱的触摸、按键和显示需要现场确认。
