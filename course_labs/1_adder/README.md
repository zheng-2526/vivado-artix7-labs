# 01 32 位加法器

[下载 1adder_display.bit](bitstream/1adder_display.bit)

SW18 向上时在触摸屏输入 A，向下时输入 B。SW19 设置 `Cin`。SW20 向上选择直接加法，向下选择串行进位。LCD 的 `STYLE` 显示当前选择。

`C_Z` 的 bit 1 是最高位进位 `C`，bit 0 是零标志 `Z`。`OVFL` 显示有符号溢出 `V`。把 SW19 向上拨到 `Cin=0`，可以用下面两组输入比较 `C` 和 `V`。

| A | B | RESUL | C_Z | OVFL |
|---|---|---|---|---|
| FFFFFFFF | 00000001 | 00000000 | 00000003 | 00000000 |
| 7FFFFFFF | 00000001 | 80000000 | 00000000 | 00000001 |

直接加法根据 A、B、结果的符号位计算 `V`。串行进位加法把进入符号位的 `carry[31]` 与从符号位输出的 `carry[32]` 异或得到 `V`。两种写法在 [adder32.v](../common/adder32.v) 中。

当前目录包含本实验的 Verilog 和 `board.xdc`，共享组件在 [common](../common/)。
Vivado 下载方法、拨码开关和完整验收步骤见 [上板说明](../../docs/board-guide.md)。
