# 11 带 MUL 指令的单周期 CPU

[下载 11single_cycle_mul_display.bit](bitstream/11single_cycle_mul_display.bit)

这版单周期 CPU 增加了 MIPS `MUL rd, rs, rt`，并把课程通知的阶乘及负数测试写入了 [inst_rom.v](inst_rom.v)。复位后从 `PC=00000000` 开始，每次按下再松开 **SW_STEP1** 执行一条指令。

## 单文件中文讲解版

验收时可以直接[在 GitHub 上查看完整代码](walkthrough/11single_cycle_mul_SW_STEP1.v)，或[下载适用于 Vivado 2019.2 的 GBK 源码包](walkthrough/11single_cycle_mul_SW_STEP1-GBK.zip?raw=true)。压缩包中只有一个 `.v` 文件，解压后用 **File → Open File** 打开即可。

文件合并了本版的 8 个 Verilog 模块，开头列出 17 段讲解的行号。第 5 步停在 `PC=14` 时，可以依次展示 [程序里的 MUL](walkthrough/11single_cycle_mul_SW_STEP1.v#L76-L79)、[机器码拆解](walkthrough/11single_cycle_mul_SW_STEP1.v#L148-L156)、[乘法计算](walkthrough/11single_cycle_mul_SW_STEP1.v#L312-L321) 和 [寄存器写回](walkthrough/11single_cycle_mul_SW_STEP1.v#L356-L370)，再按一次 **SW_STEP1** 看 `REG08` 从 1 变成 2。

单文件版与本页的 `.bit` 配套，现有构建脚本仍使用分开的源码。若用单文件版重新构建，请保留 `board.xdc` 和 `common/lcd_module.dcp`，避免重复加入同名模块。

## 上板验收

1. 用 Vivado **Program Device** 下载本页的比特流。
2. 先拨好 **SW18**，再按一次 **FPGA_RST**。屏幕的 `MODE` 显示所选模式。
3. 用拨码开关和矩阵键盘之间**上方的 SW_STEP1** 单步。按住时 PC 不变，松开后执行一步。下方的 SW_STEP0 已断开单步功能。
4. 前三次松开后，`PC` 应依次显示 `00000004`、`00000008`、`0000000C`。第 5 步后，`PC=00000014`，`INST=71484002`，即将执行 `mul $t0,$t2,$t0`。第 6 步后，`REG08` 从 1 变为 2。

| SW18 | 模式 | 完成步数 | `PC`（十六进制） | `REG08`（`$t0`） | `REG09`（`$t1`） |
|---|---|---:|---|---|---|
| 向上 | `MODE=0`，6! | 24 | `0000001C` | `000002D0`（720） | — |
| 向下 | `MODE=1`，6! 后乘以 −1 | 26 | `00000024` | `000002D0`（720） | `FFFFFD30`（−720） |

完成时 `DONE=00000001`，`REG10`（`$t2`）和 `REG11`（`$t3`）都是 `00000006`。循环中 `REG08` 的十进制值依次为 1、2、6、24、120、720。LCD 的数值按十六进制显示。`MADDR` 和 `MDATA` 是原工程的内存观察项，本次验收结果在通用寄存器里。

## 代码说明

- [single_cycle_cpu.v](single_cycle_cpu.v) 在译码中识别 `opcode=011100`、`funct=000010`、`sa=0`。执行级把 `rs` 和 `rt` 的值按有符号数相乘，写回级把乘积低 32 位写入 `rd`。
- [inst_rom.v](inst_rom.v) 保留课程给的机器码。`BEQ` 用 `PC+4+(offset<<2)` 算分支目标，`114B0003` 在 `PC=0C` 比较相等时跳到 `1C`。实验采用无延迟槽的简化单周期数据通路。
- [board.xdc](board.xdc) 将 `btn_clk` 连接到 SW_STEP1（V6，按下为低电平）。[single_cycle_cpu_display.v](single_cycle_cpu_display.v) 将按键同步到 25 MHz 时钟域。复位后先等按键松开，之后按下和松开均须连续稳定 20 ms（500000 周期），每次完整操作只发出一个单步脉冲。
- [tb_step1.v](tests/tb_step1.v) 使用时钟和 LCD 仿真模型检查按键抖动、长按、复位和两种程序的执行步数。仅用于独立仿真，不能加入综合。
- [tb_factorial.v](tests/tb_factorial.v) 检查每一步取指、两种模式的寄存器写回与结束地址。

[Vivado 下载步骤](../../docs/board-guide.md) · [GBK 中文注释兼容包](../../downloads/Vivado2019.2-GBK-comments.zip)
