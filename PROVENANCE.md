# 来源说明

本仓库以龙芯 Artix-7 本地实验箱培训资料中的《CPU 设计与体系结构实验指导手册》及其参考设计为基础。课程参考设计提供了寄存器堆、存储器、CPU、板上 LCD 接口以及部分乘法器结构。保留了原源码中的作者与出处标注。

此整理版增加了加法器实现切换、循环右移、基础串行与 Booth 乘法器、单周期 CPU 的 MUL 演示、BCD 和计数器。同步 CPU 存储器改用 RTL，板级顶层为 V1.3 实验箱适配并使用 25 MHz LCD 时钟。

实验 14 沿用实验 7 的译码、ALU、加法器和数据 RAM，增加无符号乘法、HI 和 LO、MFLO 写回、单步控制与屏幕换数。求整数平方根的 [21 条机器码](course_labs/14_multi_cycle_sqrt/inst_multicycle.coe#L3-L23) 来自课程通知。

[lcd_module.dcp](course_labs/common/lcd_module.dcp) 是配套资料提供的龙芯 LCD 检查点。它在构建中用于连接原板的触摸与显示接口。原材料的权利归相应权利人，本仓库未为第三方材料另行声明授权。
