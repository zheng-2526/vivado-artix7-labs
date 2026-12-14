# 多周期 CPU 求整数平方根

板卡为 FPGA-A7-PRJ-UDB V1.3，器件为 XC7A200T-FBG676-2。使用 Vivado 2019.2。这个实验沿用龙芯实验 7 的译码器、ALU、加法器及数据 RAM，新增 MULTU、MFLO、HI 和 LO。测试程序按课程通知的 21 条机器码执行，最终结果为向下取整的平方根。

**只上板**可以直接下载 [14multi_cycle_sqrt_SW_STEP1.bit](bitstream/14multi_cycle_sqrt_SW_STEP1.bit?raw=true)。**还要讲解或改程序**建议下载[完整实验包](../../downloads/14multi_cycle_sqrt_SW_STEP1.zip?raw=true)，解压后用 Vivado 的 **File → Open File** 打开 `multi_cycle_sqrt.v`。压缩包内的 Verilog 使用 GBK 编码，GitHub 上使用 UTF-8，两个版本的代码和行号一致。

[上板](#上板) · [演示 31](#演示-31) · [现场换数](#老师现场指定另一个数) · [源码位置](#源码位置) · [仿真记录](tests/simulation_31.txt)

## 上板

1. 实验箱通电并连接 USB 下载线，SW18、SW19 都拨到上方。在 Vivado 中选 **Hardware Manager → Open Target → Auto Connect**，右键 **xc7a200t_0 → Program Device**，选择 `14multi_cycle_sqrt_SW_STEP1.bit` 并点 **Program**。
2. 按一下 FPGA_RST。屏幕应显示 `N_DEC=00000031`、`FIRST=2409001F`、`MODE=0`、`PC=0`。按键使用拨码区与矩阵键盘之间上方的 SW_STEP1。
3. 按下再松开 SW_STEP1。每次执行一条完整指令。先手动走 5 步，再把 SW18 向下拨，等 DONE=1 后演示结果。原有 SW_STEP0 不参与本设计。

| SW18 | SW19 | MODE | 行为 |
|---|---|---:|---|
| 上 | 上 | 0 | SW_STEP1 单步执行一条指令 |
| 下 | 任意 | 1 | 自动运行到结束，保留结果。可中途拨回上方暂停 |
| 上 | 下 | 2 | SW_STEP1 只推进一个 CPU 周期，可观察状态机 |

## 演示 31

下表的步数为复位后在 MODE=0 下的累计按键次数。PC、INST、寄存器、HI、LO、COUNT 均用十六进制显示。PC 和 INST 指向接下来取出的指令。R_DEC 是 REG08 的十进制显示，DONE 为 1 时读取最终根。

| 步数 | PC | INST | 屏幕变化 |
|---:|---|---|---|
| 0 | 00 | 2409001F | 复位清空通用寄存器及 HI、LO |
| 1 | 04 | 240D0001 | REG09=1F，输入 31 |
| 2 | 08 | 000940C3 | REG13=1，设定每次增减的步长 |
| 3 | 0C | 01080019 | REG08=3，31 右移 3 位，下一条是 MULTU |
| 4 | 10 | 00005012 | HI=0，LO=9，REG10 仍是 0，下一条是 MFLO |
| 5 | 14 | 112A000E | REG10=9，验证 MFLO 把 LO 写入 $t2 |
| 11 | 34 | 112A0006 | REG08=4，REG10=10，即十进制 16 |
| 20 | 34 | 112A0006 | REG08=5，REG10=19，即十进制 25 |
| 29 | 34 | 112A0006 | REG08=6，REG10=24，即十进制 36 |
| 34 | 50 | 08000014 | DONE=1，REG08=5，R_DEC=5，COUNT=22 即十进制 34 |

因 25 ≤ 31 < 36，程序将 6 减回 5。最后没有再做乘法，所以 REG10 与 LO 仍为 00000024（十进制 36），答案在 $t0 即 REG08。34 条指令共 131 个有效 CPU 周期。寄存器名的编号使用十进制。

对照[逐条仿真记录](tests/simulation_31.txt)时，记录里的 `PC` 是刚执行的指令地址，`next` 对应这一步松开按键、执行完成后屏幕上的 PC。记录里的 p、LO 和 t2 使用十进制。

## 老师现场指定另一个数

### 直接在屏幕上换数

将 SW18 向下拨，点击 START INPUTING，按十进制输入数字，再点 OK。输入 100 就按 1、0、0。N_DEC 应显示 100，FIRST 变成 24090064，DONE=1 后 R_DEC 显示 10，REG08 显示 0000000A。也可以在 MODE=0 下输入，手动执行新题。

输入确认时，电路替换地址 0 的 ADDIU 立即数并从 PC=0 重新运行，其他 20 条指令不变。也可直接输入完整的 8 位机器码，例如 24090040。普通输入只接受十进制数字，求 31 应输入 31 或 2409001F。输入错误时 ERR=1，保留前一题，输入正常值后 ERR 清零。按 FPGA_RST 会恢复烧录时 COE 中的默认值。

| 题目 N | 直接输入 | 第一条指令 | R_DEC | REG08 |
|---:|---|---|---:|---|
| 0 | 0 | 24090000 | 0 | 00000000 |
| 31 | 31 | 2409001F | 5 | 00000005 |
| 49 | 49 | 24090031 | 7 | 00000007 |
| 64 | 64 | 24090040 | 8 | 00000008 |
| 100 | 100 | 24090064 | 10 | 0000000A |
| 32767 | 32767 | 24097FFF | 181 | 000000B5 |

只改第一条 ADDIU 指令时，非负数范围是 0 到 32767。立即数按 16 位有符号扩展，8000 到 FFFF 会被解释为负数。

### 老师要求当场改 COE 源码

1. 解压到简短的英文路径。打开 `inst_multicycle.coe`，将第 3 行的 `2409001F,` 改成新机器码并保留逗号。举例求 64 改为 `24090040,`。
2. 运行 `build.bat`。若安装目录不同，修改文件中的 Vivado 路径，或在 Vivado 2019.2 命令行中运行 `vivado -mode batch -source build.tcl`。也可以用 `vivado -mode batch -source build.tcl -tclargs build64 64` 临时将默认数改为十进制 64，生成在 build64 目录。
3. 确认日志出现 SQRT PASS 和修改后的机器码。烧录新生成的 `build/14multi_cycle_sqrt_SW_STEP1.bit`，然后复位核对 FIRST。仅修改 COE 不会改变已经烧录的文件。
4. 构建脚本把 COE 中的 21 条指令写入生成的 `build/rom_bound.v` 再综合。直接阅读和仿真 `multi_cycle_sqrt.v` 时默认是 31，也可以在其中将 words[0] 改为对应机器码。不要同时加入这两个 .v 文件。

## 源码位置

答辩时打开 [multi_cycle_sqrt.v](multi_cycle_sqrt.v) 就可以从程序讲到屏幕。下表每个行号都能直接点开。建议先展示第 23、24 行的两条指令，再讲译码、乘法和写回，最后对照板上的第 4、5 步。

| 讲解内容 | 位置 | 重点 |
|---|---|---|
| 老师的 21 条机器码 | [COE 第 3～23 行](inst_multicycle.coe#L3-L23) · [ROM 第 11～45 行](multi_cycle_sqrt.v#L11-L45) | COE 第 3 行设定默认 N。源码第 20～40 行逐条标有汇编。第 43 行选择输入的新数。 |
| 求根过程 | [初值与首次平方](multi_cycle_sqrt.v#L20-L26) · [增减、循环和修正](multi_cycle_sqrt.v#L27-L40) | `$t1` 存 N，`$t0` 存试值 p，`$t2` 存平方。`$t4` 和 `$t6` 记录前后两次比较的方向。 |
| 取指和结束 | [47～73 行](multi_cycle_sqrt.v#L47-L73) | PC 按字节寻址，ROM 按字读。取到跳回自己的指令时 DONE 置 1，冻结现场。 |
| 通用寄存器 | [74～98 行](multi_cycle_sqrt.v#L74-L98) | 读 rs 和 rt，在 WB 写入目标寄存器。第 90 行把 REG08 接到结果显示。 |
| 多周期状态机 | [111～159 行](multi_cycle_sqrt.v#L111-L159) | FETCH 取指、DECODE 译码、EXE 执行、MEM 访存、WB 写回。完成一条指令后 COUNT 加 1。 |
| 指令译码 | [译码器入口](multi_cycle_sqrt.v#L181-L205) · [276～279 行](multi_cycle_sqrt.v#L276-L279) · [325～335 行](multi_cycle_sqrt.v#L325-L335) | 主操作码都是 0，功能码 0x19 对应 MULTU，0x12 对应 MFLO。两者中只有 MFLO 写通用寄存器。 |
| **MULTU** | [使能条件](multi_cycle_sqrt.v#L81-L83) · [161～171 行](multi_cycle_sqrt.v#L161-L171) | EXE 拍执行无符号 32 × 32 位乘法。第 169 行将乘积高 32 位写 HI，低 32 位写 LO。 |
| **MFLO** | [138～149 行](multi_cycle_sqrt.v#L138-L149) · [95～96 行](multi_cycle_sqrt.v#L95-L96) | 第 140 行选 LO，经过 MEM 传给 wb_data，在 WB 写入 rd。课程程序指定 rd 为 REG10。 |
| 分支和操作数 | [338～371 行](multi_cycle_sqrt.v#L338-L371) · [381～433 行](multi_cycle_sqrt.v#L381-L433) | 决定是否跳转，选择两个操作数、ALU 功能和写回地址。 |
| 算术和访存 | [ALU](multi_cycle_sqrt.v#L632-L791) · [加法器](multi_cycle_sqrt.v#L801-L810) · [访存接口](multi_cycle_sqrt.v#L100-L109) · [数据 RAM](multi_cycle_sqrt.v#L817-L846) | 求根用到移位、比较、加减。程序的中间值保存在寄存器，未读写数据 RAM。 |
| 开关、单步和消抖 | [440～455 行](multi_cycle_sqrt.v#L440-L455) · [506～526 行](multi_cycle_sqrt.v#L506-L526) · [573～596 行](multi_cycle_sqrt.v#L573-L596) | SW18 选自动，SW19 选微步。SW_STEP1 松开后生成一次脉冲。 |
| 触屏输入和显示 | [457～504 行](multi_cycle_sqrt.v#L457-L504) · [528～571 行](multi_cycle_sqrt.v#L528-L571) | 校验十进制输入，重新启动 CPU，把寄存器值和状态送到 LCD。 |
| 时钟、引脚与 LCD | [599～622 行](multi_cycle_sqrt.v#L599-L622) · [board.xdc](board.xdc#L1-L14) · [LCD 检查点](../common/lcd_module.dcp) | 时钟和复位在 Verilog 中，物理引脚在 XDC 中。LCD 底层驱动使用板卡配套的 DCP。 |
| 重新构建 | [build.bat](build.bat) · [build.tcl 第 21～46 行](build.tcl#L21-L46) | 从 COE 读取指令，生成用于综合的 rom_bound.v，然后实现并生成新 .bit。 |
| 测试 | [CPU 测试](tests/tb_sqrt.v#L27-L82) · [板级测试](tests/tb_board.v#L37-L107) | 检查平方根、无符号乘积高位、MFLO 目标寄存器、输入和单步控制。 |

## 答辩时怎么讲

本实验把 CPU 的执行分成取指、译码、执行、访存和写回。STATE 为 1、2、3、4、5 分别表示这五个阶段。普通算术指令走五拍，课程的非链接分支在译码结束，只用两拍。把 SW18 向上、SW19 向下后，复位并按五次 SW_STEP1，观察 STATE 从 1 依次变成 2、3、4、5、1，PC 才从 0 变成 4。

- `multi_cycle_sqrt.v` 第 11 行起是老师的 ROM。程序用 N 右移 3 位作为试值，试值平方偏小就加 1，偏大就减 1。遇到完全平方数直接结束，越过目标后选择较小的整数。
- 第 47、111 行起为 CPU 数据通路与状态机。第 277、279 行按功能码 19 和 12（十六进制）识别 MULTU 与 MFLO。分支按 PC+4 加上有符号偏移乘 4 计算，无延迟槽。
- 第 161 行起为 32 位无符号乘法器。MULTU 在执行拍将 64 位乘积分成 HI 和 LO，不写通用寄存器。第 140 行 MFLO 选择 LO，第 86 行附近的写口在 WB 把它写入 rd。求根只需低 32 位，单独的仿真还验证了高位非零的情况。
- 第 440 行起是板级控制、现场换数、消抖和显示。按下、松开各连续稳定 20 ms 才确认一次操作。结果由 CPU 执行指令得到，显示电路只做格式转换。

## 仿真与材料

`tests` 只用于仿真，不要作为设计源码加入综合。可在安装 Icarus Verilog 的命令行中分别执行以下命令。

```text
iverilog -g2012 -s tb_sqrt -o sqrt.out multi_cycle_sqrt.v tests/tb_sqrt.v
vvp sqrt.out
iverilog -g2012 -s tb_board -o board.out multi_cycle_sqrt.v tests/tb_board.v
vvp board.out
```

LCD 检查点 lcd_module.dcp 来自龙芯配套资料。板级测试用简化的时钟和 LCD 接口模型，仍需在实物上确认按键和触摸屏。
