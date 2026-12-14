// =============================================================================
// 实验 11    单周期 MIPS CPU 与 MUL 指令    SW_STEP1 版    中文源码讲解
// =============================================================================
// 配套烧录文件  11single_cycle_mul_display.bit        仓库提交  3d98c9c
// 来源  zheng-2526/vivado-artix7-labs，实验 11 与 common/board_lcd_clock.v
// 基础参考设计  LOONGSON（2016-04-14）。本文件按讲解顺序合并 8 个模块，注释为讲解补充。
// 编码  UTF-8。中文 Windows 下使用 Vivado 2019.2 时，可下载同目录的 GBK 压缩包。
//
// 开场  我们在单周期 CPU 里增加了 MUL 指令。程序把 2 到 6 依次乘进 REG08，得到 6!。
//       单周期指一条指令在一个有效的 CPU 时钟周期内完成。每次按下再松开，CPU 推进一步。
//       取指、译码、执行、访存和写回描述的是不同功能，执行一条指令只需要一次单步。
//
// 现场操作                         屏幕上应看到的现象（PC、INST 与数据为十六进制）
// SW18 向上，按 FPGA_RST            PC=00，MODE=0，INST=240B0006
// 第 3 步                          PC=0C，REG08=1，REG10=1，REG11=6
// 第 5 步，先停在这里讲指令          PC=14，INST=71484002，REG10=2，REG08=1
// 第 6 步，松开 SW_STEP1            PC=18，REG08=2，刚才的乘法已经写回
// 第 24 步                         PC=1C，DONE=1，REG08=000002D0（十进制 720）
// SW18 向下，重新复位后第 25 步       PC=20，INST=71284802，REG09=FFFFFFFF（-1）
// 第 26 步                         PC=24，DONE=1，REG09=FFFFFD30（十进制 -720）
//
// 目录  左边是本文件行号。也可按 Ctrl+F 输入双斜杠、空格和方括号编号来定位各段讲解。
//  L46    01   指令存储器 inst_rom.v  |  先讲老师给的程序
//  L92    02   取指 single_cycle_cpu.v  |  PC 决定读哪条指令
//  L148   03   译码  |  如何从 71484002 认出 MUL
//  L211   04   跳转和结束  |  为什么能循环，为什么最后 PC 保持不动
//  L240   05   读寄存器与选择操作数  |  数据从哪里来
//  L312   06   执行  |  单周期有符号乘法与普通 ALU 的连接
//  L331   07   访存  |  数据 RAM 什么时候参与
//  L356   08   写回  |  算完后写到哪里，什么时候能在屏幕看到
//  L373   09   寄存器堆 regfile.v  |  为什么能同时读两个数并写回一个数
//  L523   10   基本运算单元 alu.v  |  计数器加一与其他基本运算
//  L675   11   加法器 adder.v  |  ALU 内的 32 位加法怎样实现
//  L694   12   数据存储器 data_ram.v  |  指令 ROM 和数据 RAM 的分工
//  L823   13   板级顶层 single_cycle_cpu_display.v  |  复位与 SW18 模式选择
//  L868   14   单步消抖  |  为什么按住 SW_STEP1 不会连走
//  L916   15   CPU 和屏幕的连接  |  PC、INST、REG08、MODE、DONE 从哪里来
//  L1052  16   时钟与复位 board_lcd_clock.v  |  工作时钟怎样产生
//  L1082  17   引脚和构建说明  |  为什么上方的按键能控制 CPU

// 只看代码时，直接打开本文件即可。若用它替代原先分开的 .v 文件，请勿重复加入同名模块。
// 单独仿真 CPU 可选 single_cycle_cpu。完整上板的顶层是 single_cycle_cpu_display，
// 还要使用原有 board.xdc、common/lcd_module.dcp 和 Vivado 器件库。

// ========================================================================
// [01] 指令存储器 inst_rom.v  |  先讲老师给的程序
// ========================================================================
// 这段程序计算 6!，每轮先把计数器加 1，再乘进累积结果。乘数依次为 2、3、4、5、6。
// $t0 = REG08 保存乘积，$t2 = REG10 是计数器，$t3 = REG11 是目标 6。
// $t1 = REG09 只在负数模式里用来保存 -1 和最后的 -720。

`timescale 1ns / 1ps

module inst_rom(
    input      [4:0] addr,
    input            negative_test,
    output reg [31:0] inst
);

    // PC 按字节计数，每条指令占 4 字节。ROM 按 32 位的字编号。
    // 例如 PC = 0x14，换算为十进制是 20，20 / 4 = 5，所以取下面 5'd5 那一行。
    // always @* 表示地址或模式改变后，输出就跟着更新，不必多等一个时钟。
    always @* begin
        case (addr)

        // 第 1 至 3 步分别把目标、乘积、计数器置为 6、1、1。$zero 始终读出 0。
            5'd0: inst = 32'h240B0006; // 00: addiu $t3, $zero, 6
            5'd1: inst = 32'h24080001; // 04: addiu $t0, $zero, 1
            5'd2: inst = 32'h240A0001; // 08: addiu $t2, $zero, 1

        // 循环入口。计数器等于 6 时跳到 0x1C，否则执行加一、乘法、跳回入口。
        // 这里采用课程的简化 CPU，跳转后直接执行目标指令，没有分支延迟槽。
            5'd3: inst = 32'h114B0003; // 0C: beq   $t2, $t3, ending
            5'd4: inst = 32'h254A0001; // 10: addiu $t2, $t2, 1

        // 现场停在这里。第 5 步后屏幕已经取出 71484002，第 6 次松开按键才写回乘积。
        // mul 先写目的寄存器名，接着写两个源寄存器名。
            5'd5: inst = 32'h71484002; // 14: mul   $t0, $t2, $t0
            5'd6: inst = 32'h08000003; // 18: j     loop (0C)

        // SW18 向上时，0x1C 的 j 指令跳回自己，保留 720。共 3 次初始化 + 5 轮各 4 步 + 1 次 BEQ = 24 步。
        // SW18 向下时，0x1C 先写入 -1，0x20 计算 -1 × 720，0x24 再跳回自己。
            5'd7: inst = negative_test ? 32'h2409FFFF : 32'h08000007;
            5'd8: inst = negative_test ? 32'h71284802 : 32'd0; // 20: mul $t1, $t1, $t0
            5'd9: inst = negative_test ? 32'h08000009 : 32'd0; // 24: j ending1
            default: inst = 32'd0;
        endcase
    end
endmodule

// ========================================================================
// [02] 取指 single_cycle_cpu.v  |  PC 决定读哪条指令
// ========================================================================
// CPU 接收单步时钟和模式信号，输出 PC、指令、结束标志以及供屏幕观察的数据。
// 每次有效上升沿同时更新 PC 和允许写入的寄存器。下面几段逻辑在同一个周期内完成计算。

`timescale 1ns / 1ps
`define STARTADDR 32'd0  // 程序起始地址
module single_cycle_cpu(
    input clk,    // 时钟
    input resetn,  // 复位信号，低电平有效
    input negative_test,  // 1 时在阶乘结果上继续执行负数测试

    // 这组端口只用于观察 CPU。屏幕依次读取各寄存器，用户可指定内存观察地址。
    input  [ 4:0] rf_addr,
    input  [31:0] mem_addr,
    output [31:0] rf_data,
    output [31:0] mem_data,
    output [31:0] cpu_pc,
    output [31:0] cpu_inst,
    output        cpu_done
    );

    reg  [31:0] pc;
    wire [31:0] next_pc;
    wire [31:0] seq_pc;
    wire [31:0] jbr_target;
    wire jbr_taken;

    // 正常顺序执行时 PC 加 4。代码给高 30 位加 1，低两位不变，相当于加 4 个字节。
    // 遇到跳转或成立的条件分支，next_pc 改选目标地址。复位时 PC 回到 0。
    assign seq_pc[31:2]    = pc[31:2] + 1'b1;
    assign seq_pc[1:0]     = pc[1:0];
    assign next_pc = jbr_taken ? jbr_target : seq_pc;
    always @ (posedge clk)    // PC程序计数器
    begin
        if (!resetn) begin
            pc <= `STARTADDR;  // 复位后从地址 0 开始
        end
        else begin
            pc <= next_pc;    // 不复位，取新指令
        end
    end

    // 将 PC 的第 6 至 2 位送给 ROM。屏幕显示当前取出的指令，尚未提交它的结果。
    wire [31:0] inst_addr;
    wire [31:0] inst;
    assign inst_addr = pc;  // 指令地址：指令长度32位
    inst_rom inst_rom_module(         // 指令存储器
        .addr          (inst_addr[6:2]),  // 每条指令占 4 字节
        .negative_test (negative_test ),
        .inst          (inst          )
    );
    assign cpu_pc = pc;       //display pc
    assign cpu_inst = inst;

// ========================================================================
// [03] 译码  |  如何从 71484002 认出 MUL
// ========================================================================
// CPU 在同一条 32 位指令上划分字段，不同类型的指令使用不同字段。
// 把 71484002 按位拆开，得到下面的 6 段。
// 字段    op       rs      rt      rd      sa      funct
// 位宽     6        5       5       5       5        6
// 取值   011100   01010   01000   01000   00000   000010
// 意思   SPECIAL2  读10    读8     写8     为0     MUL
// 所以 REG08 的新值等于 REG10 乘以 REG08 的旧值。

    wire [5:0] op;
    wire [4:0] rs;
    wire [4:0] rt;
    wire [4:0] rd;
    wire [4:0] sa;
    wire [5:0] funct;
    wire [15:0] imm;
    wire [15:0] offset;
    wire [25:0] target;

    assign op     = inst[31:26];  // 操作码
    assign rs     = inst[25:21];  // 源寄存器编号
    assign rt     = inst[20:16];  // 第二个源寄存器编号，部分指令用作目的编号
    assign rd     = inst[15:11];  // MUL 的目的寄存器编号
    assign sa     = inst[10:6];   // 特殊域，可能存放偏移量
    assign funct  = inst[5:0];    // 功能码
    assign imm    = inst[15:0];   // 立即数
    assign offset = inst[15:0];   // 地址偏移量
    assign target = inst[25:0];   // 目标地址

    wire op_zero;  // 操作码全0
    wire sa_zero;  // sa域全0
    assign op_zero = ~(|op);
    assign sa_zero = ~(|sa);

    // 每个 inst_ 信号表示是否识别出该指令。阶乘只用 ADDIU、BEQ、MUL 和 J 四种。
    // ADDIU 做立即数加法，16 位立即数要符号扩展，计算时不触发有符号溢出异常。
    wire inst_ADDU, inst_SUBU , inst_SLT, inst_AND;
    wire inst_NOR , inst_OR   , inst_XOR, inst_SLL;
    wire inst_SRL , inst_ADDIU, inst_BEQ, inst_BNE;
    wire inst_LW  , inst_SW   , inst_LUI, inst_J;

    assign inst_ADDU  = op_zero & sa_zero    & (funct == 6'b100001);// 无符号加法
    assign inst_SUBU  = op_zero & sa_zero    & (funct == 6'b100011);// 无符号减法
    assign inst_SLT   = op_zero & sa_zero    & (funct == 6'b101010);// 小于则置位
    assign inst_AND   = op_zero & sa_zero    & (funct == 6'b100100);// 逻辑与运算
    assign inst_NOR   = op_zero & sa_zero    & (funct == 6'b100111);// 逻辑或非运算
    assign inst_OR    = op_zero & sa_zero    & (funct == 6'b100101);// 逻辑或运算
    assign inst_XOR   = op_zero & sa_zero    & (funct == 6'b100110);// 逻辑异或运算
    assign inst_SLL   = op_zero & (rs==5'd0) & (funct == 6'b000000);// 逻辑左移
    assign inst_SRL   = op_zero & (rs==5'd0) & (funct == 6'b000010);// 逻辑右移
    assign inst_ADDIU = (op == 6'b001001);                  // 立即数无符号加法
    assign inst_BEQ   = (op == 6'b000100);                  // 判断相等跳转
    assign inst_BNE   = (op == 6'b000101);                  // 判断不等跳转
    assign inst_LW    = (op == 6'b100011);                  // 从内存装载
    assign inst_SW    = (op == 6'b101011);                  // 向内存存储
    assign inst_LUI   = (op == 6'b001111);  // 把立即数装入高 16 位
    assign inst_J     = (op == 6'b000010);                  // 直接跳转

    // 新增的 MUL 需要同时满足主操作码、sa 为零、功能码三个条件。
    wire inst_MUL = (op == 6'b011100) && sa_zero && (funct == 6'b000010);

// ========================================================================
// [04] 跳转和结束  |  为什么能循环，为什么最后 PC 保持不动
// ========================================================================
// J 把指令中的 26 位地址左移两位，再拼上 PC+4 的高四位。
// 例如 08000003 跳到 0x0C。08000007 在 0x1C 跳回自己，cpu_done 就变为 1。
// DONE 表示检测到了自循环。CPU 仍能接收时钟，只是反复执行同一条 J。

    wire        j_taken;
    wire [31:0] j_target;
    assign j_taken  = inst_J;
    assign j_target = {seq_pc[31:28], target, 2'b00};
    assign cpu_done = resetn && inst_J && (j_target == pc);

    // BEQ 判断相等，BNE 判断不等。分支地址 = PC + 4 + 符号扩展后的偏移量 × 4。
    // 0x0C 处的 114B0003 比较 REG10 和 REG11。相等时跳到 0x10 + 3 × 4 = 0x1C。
    wire        beq_taken;
    wire        bne_taken;
    wire [31:0] br_target;
    assign beq_taken = (rs_value == rt_value);       // BEQ跳转条件：GPR[rs]=GPR[rt]
    assign bne_taken = ~beq_taken;                   // BNE跳转条件：GPR[rs]≠GPR[rt]
    assign br_target[31:2] = seq_pc[31:2] + {{14{offset[15]}}, offset};
    assign br_target[1:0]  = seq_pc[1:0];

    // jbr_taken 决定是否跳转，jbr_target 决定跳到哪里，两者送回取指部分。
    assign jbr_taken = j_taken              // 指令跳转：无条件跳转 或 满足分支跳转条件
                     | inst_BEQ & beq_taken
                     | inst_BNE & bne_taken;
    assign jbr_target = j_taken ? j_target : br_target;

// ========================================================================
// [05] 读寄存器与选择操作数  |  数据从哪里来
// ========================================================================
// rs、rt 是寄存器编号，rs_value、rt_value 才是从寄存器里读出的数。
// 乘法第一次执行前 rs = 10、rt = 8，读出的两个数分别是 2 和 1。

    wire rf_wen;
    wire [4:0] rf_waddr;
    wire [31:0] rf_wdata;
    wire [31:0] rs_value, rt_value;

    regfile rf_module(
        .clk    (clk      ),  // I, 1
        .wen    (rf_wen   ),  // I, 1
        .raddr1 (rs       ),  // I, 5
        .raddr2 (rt       ),  // I, 5
        .waddr  (rf_waddr ),  // I, 5
        .wdata  (rf_wdata ),  // I, 32
        .rdata1 (rs_value ),  // O, 32
        .rdata2 (rt_value ),   // O, 32

        .test_addr(rf_addr),
        .test_data(rf_data)
    );

    // CPU 产生 ALU 控制信号。ADDIU 用加法，LW 和 SW 也需要加法来算内存地址。
    // 本版 CPU 没有接通 SLTU 和 SRA 的译码。ALU 内部提供了这两种运算电路。
    wire inst_add, inst_sub, inst_slt,inst_sltu;
    wire inst_and, inst_nor, inst_or, inst_xor;
    wire inst_sll, inst_srl, inst_sra,inst_lui;
    assign inst_add = inst_ADDU | inst_ADDIU | inst_LW | inst_SW;  // 加法或访存地址计算
    assign inst_sub = inst_SUBU; // 减法
    assign inst_slt = inst_SLT;  // 小于置位
    assign inst_sltu= 1'b0;      // 暂未实现
    assign inst_and = inst_AND;  // 逻辑与
    assign inst_nor = inst_NOR;  // 逻辑或非
    assign inst_or  = inst_OR;   // 逻辑或
    assign inst_xor = inst_XOR;  // 逻辑异或
    assign inst_sll = inst_SLL;  // 逻辑左移
    assign inst_srl = inst_SRL;  // 逻辑右移
    assign inst_sra = 1'b0;      // 暂未实现
    assign inst_lui = inst_LUI;  // 立即数装载高位

    // 把 16 位立即数的符号位复制到高 16 位。负数测试的 FFFF 因此变成 FFFFFFFF。
    // 对移位指令选 sa 作移位量，对立即数指令选扩展后的立即数作为第二个输入。
    wire [31:0] sext_imm;
    wire   inst_shf_sa;    //使用sa域作为偏移量的指令
    wire   inst_imm_sign;  //对立即数作符号扩展的指令
    assign sext_imm      = {{16{imm[15]}}, imm};  // 将 16 位立即数符号扩展为 32 位
    assign inst_shf_sa   = inst_SLL | inst_SRL;
    assign inst_imm_sign = inst_ADDIU | inst_LUI | inst_LW | inst_SW;

    wire [31:0] alu_operand1;
    wire [31:0] alu_operand2;
    wire [11:0] alu_control;
    assign alu_operand1 = inst_shf_sa ? {27'd0,sa} : rs_value;
    assign alu_operand2 = inst_imm_sign ? sext_imm : rt_value;

    // 12 位控制字各位对应一种基本运算。MUL 使用下方单独的乘法结果选择逻辑。
    assign alu_control = {inst_add,        // ALU操作码，独热编码
                          inst_sub,
                          inst_slt,
                          inst_sltu,
                          inst_and,
                          inst_nor,
                          inst_or,
                          inst_xor,
                          inst_sll,
                          inst_srl,
                          inst_sra,
                          inst_lui};

// ========================================================================
// [06] 执行  |  单周期有符号乘法与普通 ALU 的连接
// ========================================================================
// 两个 32 位输入按有符号数解释，乘积用 64 位表示。MUL 按规定只把低 32 位送去写回。
// 乘法器和基本 ALU 并行计算。inst_MUL 为 1 时选乘积，否则选基本 ALU 的结果。
// 例如 2 × 1 得到 2。负数模式下 -1 × 720 得到低 32 位 0xFFFFFD30。
// 这里直接使用 Verilog 的乘法运算符，由 Vivado 综合成硬件。

    wire signed [63:0] mul_product = $signed(rs_value) * $signed(rt_value);
    wire [31:0] base_alu_result;
    wire [31:0] alu_result = inst_MUL ? mul_product[31:0] : base_alu_result;

    alu alu_module(
        .alu_control  (alu_control ),  // I, 12, ALU控制信号
        .alu_src1     (alu_operand1),  // I, 32, ALU操作数1
        .alu_src2     (alu_operand2),  // I, 32, ALU操作数2
        .alu_result   (base_alu_result)   // O, 32, ALU结果
    );

// ========================================================================
// [07] 访存  |  数据 RAM 什么时候参与
// ========================================================================
// LW 或 SW 使用 ALU 算出的地址。SW 时四个写使能同时有效，LW 的读数送往写回。
// 本次阶乘只在寄存器之间运算，不执行 LW、SW。MADDR、MDATA 用来观察内存。
// 综合时，固定程序没有用到的通路可能被优化。

    wire [3 :0] dm_wen;
    wire [31:0] dm_addr;
    wire [31:0] dm_wdata;
    wire [31:0] dm_rdata;
    assign dm_wen   = {4{inst_SW & resetn}};  // 仅在非复位且执行 SW 时写入
    assign dm_addr  = alu_result;               // 内存写地址，为ALU结果
    assign dm_wdata = rt_value;                 // 内存写数据，为rt寄存器值
    data_ram data_ram_module(
        .clk   (clk         ),  // I, 1,  时钟
        .wen   (dm_wen      ),  // I, 1,  写使能
        .addr  (dm_addr[6:2]),  // 取字地址的低 5 位
        .wdata (dm_wdata    ),  // I, 32, 写数据
        .rdata (dm_rdata    ),  // O, 32, 读数据

        .test_addr(mem_addr[6:2]),
        .test_data(mem_data     )
    );

// ========================================================================
// [08] 写回  |  算完后写到哪里，什么时候能在屏幕看到
// ========================================================================
// 看三个信号。rf_wen 决定是否写，rf_waddr 决定写哪个寄存器，rf_wdata 决定写什么。
// ADDIU 写 rt，MUL 写 rd。LW 选择 RAM 数据，其余写回指令选择运算结果。
// 第 6 步时 rf_wen=1，rf_waddr=8，rf_wdata=2。上升沿后 REG08 变成 2，PC 变为 0x18。

    wire inst_wdest_rt;   // 寄存器堆写入地址为rt的指令
    wire inst_wdest_rd;   // 寄存器堆写入地址为rd的指令
    assign inst_wdest_rt = inst_ADDIU | inst_LW | inst_LUI;
    assign inst_wdest_rd = inst_MUL | inst_ADDU | inst_SUBU | inst_SLT | inst_AND | inst_NOR
                          | inst_OR   | inst_XOR  | inst_SLL | inst_SRL;
    assign rf_wen   = (inst_wdest_rt | inst_wdest_rd) & resetn;
    assign rf_waddr = inst_wdest_rd ? rd : rt;        // 寄存器堆写地址rd或rt
    assign rf_wdata = inst_LW ? dm_rdata : alu_result;// 写回结果，为load结果或ALU结果
endmodule

// ========================================================================
// [09] 寄存器堆 regfile.v  |  为什么能同时读两个数并写回一个数
// ========================================================================
// 这里定义 32 个 32 位寄存器。两个读端口给 CPU，一个额外的调试读端口给 LCD。
// 读地址变化后，组合逻辑给出读数。写操作只在时钟上升沿且 wen 为 1 时生效。
// 对于编号 0，所有读端口都通过 default 返回 0，因此 $zero 始终读作 0。

`timescale 1ns / 1ps
module regfile(
    input             clk,
    input             wen,
    input      [4 :0] raddr1,
    input      [4 :0] raddr2,
    input      [4 :0] waddr,
    input      [31:0] wdata,
    output reg [31:0] rdata1,
    output reg [31:0] rdata2,
    input      [4 :0] test_addr,
    output reg [31:0] test_data
    );
    reg [31:0] rf[31:0];

    // 所有写回指令共用这个写端口。写入前先读取旧值，所以允许 REG08 同时作为源和目的。
    // 这里没有把所有寄存器清零的复位电路。程序的前三条指令负责初始化本次计算用的寄存器。
    always @(posedge clk)
    begin
        if (wen)
        begin
            rf[waddr] <= wdata;
        end
    end

    // 读端口 1 由 rs 选择。第一次乘法时选择 10 号寄存器，读出 2。
    always @(*)
    begin
        case (raddr1)
            5'd1 : rdata1 <= rf[1 ];
            5'd2 : rdata1 <= rf[2 ];
            5'd3 : rdata1 <= rf[3 ];
            5'd4 : rdata1 <= rf[4 ];
            5'd5 : rdata1 <= rf[5 ];
            5'd6 : rdata1 <= rf[6 ];
            5'd7 : rdata1 <= rf[7 ];
            5'd8 : rdata1 <= rf[8 ];
            5'd9 : rdata1 <= rf[9 ];
            5'd10: rdata1 <= rf[10];
            5'd11: rdata1 <= rf[11];
            5'd12: rdata1 <= rf[12];
            5'd13: rdata1 <= rf[13];
            5'd14: rdata1 <= rf[14];
            5'd15: rdata1 <= rf[15];
            5'd16: rdata1 <= rf[16];
            5'd17: rdata1 <= rf[17];
            5'd18: rdata1 <= rf[18];
            5'd19: rdata1 <= rf[19];
            5'd20: rdata1 <= rf[20];
            5'd21: rdata1 <= rf[21];
            5'd22: rdata1 <= rf[22];
            5'd23: rdata1 <= rf[23];
            5'd24: rdata1 <= rf[24];
            5'd25: rdata1 <= rf[25];
            5'd26: rdata1 <= rf[26];
            5'd27: rdata1 <= rf[27];
            5'd28: rdata1 <= rf[28];
            5'd29: rdata1 <= rf[29];
            5'd30: rdata1 <= rf[30];
            5'd31: rdata1 <= rf[31];
            default : rdata1 <= 32'd0;
        endcase
    end

    // 读端口 2 由 rt 选择。第一次乘法时选择 8 号寄存器，读出 1。
    always @(*)
    begin
        case (raddr2)
            5'd1 : rdata2 <= rf[1 ];
            5'd2 : rdata2 <= rf[2 ];
            5'd3 : rdata2 <= rf[3 ];
            5'd4 : rdata2 <= rf[4 ];
            5'd5 : rdata2 <= rf[5 ];
            5'd6 : rdata2 <= rf[6 ];
            5'd7 : rdata2 <= rf[7 ];
            5'd8 : rdata2 <= rf[8 ];
            5'd9 : rdata2 <= rf[9 ];
            5'd10: rdata2 <= rf[10];
            5'd11: rdata2 <= rf[11];
            5'd12: rdata2 <= rf[12];
            5'd13: rdata2 <= rf[13];
            5'd14: rdata2 <= rf[14];
            5'd15: rdata2 <= rf[15];
            5'd16: rdata2 <= rf[16];
            5'd17: rdata2 <= rf[17];
            5'd18: rdata2 <= rf[18];
            5'd19: rdata2 <= rf[19];
            5'd20: rdata2 <= rf[20];
            5'd21: rdata2 <= rf[21];
            5'd22: rdata2 <= rf[22];
            5'd23: rdata2 <= rf[23];
            5'd24: rdata2 <= rf[24];
            5'd25: rdata2 <= rf[25];
            5'd26: rdata2 <= rf[26];
            5'd27: rdata2 <= rf[27];
            5'd28: rdata2 <= rf[28];
            5'd29: rdata2 <= rf[29];
            5'd30: rdata2 <= rf[30];
            5'd31: rdata2 <= rf[31];
            default : rdata2 <= 32'd0;
        endcase
    end

    // 调试端口由屏幕的显示编号选择，读出 REG00 到 REG31，不占用 CPU 的两个读端口。
    always @(*)
    begin
        case (test_addr)
            5'd1 : test_data <= rf[1 ];
            5'd2 : test_data <= rf[2 ];
            5'd3 : test_data <= rf[3 ];
            5'd4 : test_data <= rf[4 ];
            5'd5 : test_data <= rf[5 ];
            5'd6 : test_data <= rf[6 ];
            5'd7 : test_data <= rf[7 ];
            5'd8 : test_data <= rf[8 ];
            5'd9 : test_data <= rf[9 ];
            5'd10: test_data <= rf[10];
            5'd11: test_data <= rf[11];
            5'd12: test_data <= rf[12];
            5'd13: test_data <= rf[13];
            5'd14: test_data <= rf[14];
            5'd15: test_data <= rf[15];
            5'd16: test_data <= rf[16];
            5'd17: test_data <= rf[17];
            5'd18: test_data <= rf[18];
            5'd19: test_data <= rf[19];
            5'd20: test_data <= rf[20];
            5'd21: test_data <= rf[21];
            5'd22: test_data <= rf[22];
            5'd23: test_data <= rf[23];
            5'd24: test_data <= rf[24];
            5'd25: test_data <= rf[25];
            5'd26: test_data <= rf[26];
            5'd27: test_data <= rf[27];
            5'd28: test_data <= rf[28];
            5'd29: test_data <= rf[29];
            5'd30: test_data <= rf[30];
            5'd31: test_data <= rf[31];
            default : test_data <= 32'd0;
        endcase
    end
endmodule

// ========================================================================
// [10] 基本运算单元 alu.v  |  计数器加一与其他基本运算
// ========================================================================
// 输入是两个 32 位操作数和 12 位控制信号，输出一个 32 位结果。
// 本程序的 254A0001 指令在这里计算 REG10 + 1。MUL 的选择器在 CPU 中。
// 下面展示基本 ALU 支持的电路。哪些指令能被当前 CPU 使用，由前面的译码信号决定。

`timescale 1ns / 1ps
module alu(
    input  [11:0] alu_control,  // ALU控制信号
    input  [31:0] alu_src1,     // ALU操作数1,为补码
    input  [31:0] alu_src2,     // ALU操作数2，为补码
    output [31:0] alu_result    // ALU结果
    );

    // 每个控制位控制一种操作。以第 11 位为例，它为 1 时选加法。
    wire alu_add;   //加法操作
    wire alu_sub;   //减法操作
    wire alu_slt;   //有符号比较，小于置位，复用加法器做减法
    wire alu_sltu;  //无符号比较，小于置位，复用加法器做减法
    wire alu_and;   //按位与
    wire alu_nor;   //按位或非
    wire alu_or;    //按位或
    wire alu_xor;   //按位异或
    wire alu_sll;   //逻辑左移
    wire alu_srl;   //逻辑右移
    wire alu_sra;   //算术右移
    wire alu_lui;   //高位加载

    assign alu_add  = alu_control[11];
    assign alu_sub  = alu_control[10];
    assign alu_slt  = alu_control[ 9];
    assign alu_sltu = alu_control[ 8];
    assign alu_and  = alu_control[ 7];
    assign alu_nor  = alu_control[ 6];
    assign alu_or   = alu_control[ 5];
    assign alu_xor  = alu_control[ 4];
    assign alu_sll  = alu_control[ 3];
    assign alu_srl  = alu_control[ 2];
    assign alu_sra  = alu_control[ 1];
    assign alu_lui  = alu_control[ 0];

    wire [31:0] add_sub_result;
    wire [31:0] slt_result;
    wire [31:0] sltu_result;
    wire [31:0] and_result;
    wire [31:0] nor_result;
    wire [31:0] or_result;
    wire [31:0] xor_result;
    wire [31:0] sll_result;
    wire [31:0] srl_result;
    wire [31:0] sra_result;
    wire [31:0] lui_result;

    // 逻辑运算按位执行。LUI 把操作数的低 16 位放到结果的高 16 位，低 16 位补零。
    assign and_result = alu_src1 & alu_src2;      // 与结果为两数按位与
    assign or_result  = alu_src1 | alu_src2;      // 或结果为两数按位或
    assign nor_result = ~or_result;               // 或非结果为或结果按位取反
    assign xor_result = alu_src1 ^ alu_src2;      // 异或结果为两数按位异或
    assign lui_result = {alu_src2[15:0], 16'd0};  // LUI 装入高 16 位

    // 加法时送入 A、B 和 0。减法或比较时送入 A、~B 和 1。
    // 由于补码满足 A - B = A + ~B + 1，同一个加法器可以完成加法和减法。
    wire [31:0] adder_operand1;
    wire [31:0] adder_operand2;
    wire        adder_cin     ;
    wire [31:0] adder_result  ;
    wire        adder_cout    ;
    assign adder_operand1 = alu_src1;
    assign adder_operand2 = alu_add ? alu_src2 : ~alu_src2;
    assign adder_cin      = ~alu_add; //减法需要cin
    adder adder_module(
    .operand1(adder_operand1),
    .operand2(adder_operand2),
    .cin     (adder_cin     ),
    .result  (adder_result  ),
    .cout    (adder_cout    )
    );

    assign add_sub_result = adder_result;

    // 有符号比较 SLT。如果符号不同，负数更小。如果符号相同，看 A-B 的符号位。
    // 比较成立时结果最低位为 1，其余位清零。
    assign slt_result[31:1] = 31'd0;
    assign slt_result[0]    = (alu_src1[31] & ~alu_src2[31]) | (~(alu_src1[31]^alu_src2[31]) & adder_result[31]);

    // 无符号比较 SLTU。用补码做减法时，最高位没有进位表示发生借位，此时 A < B。
    assign sltu_result = {31'd0, ~adder_cout};

    // 移位量使用低 5 位。三组组合电路依次可移 0 至 3 位、0 或 4 或 8 或 12 位、0 或 16 位。
    // 例如移位 21 位可拆成 1 + 4 + 16。这三组电路在同一周期内工作。
    wire [4:0] shf;
    assign shf = alu_src1[4:0];
    wire [1:0] shf_1_0;
    wire [1:0] shf_3_2;
    assign shf_1_0 = shf[1:0];
    assign shf_3_2 = shf[3:2];

    // 逻辑左移 SLL，右侧补零。
    wire [31:0] sll_step1;
    wire [31:0] sll_step2;
    assign sll_step1 = {32{shf_1_0 == 2'b00}} & alu_src2                   // 若shf[1:0]="00",不移位
                     | {32{shf_1_0 == 2'b01}} & {alu_src2[30:0], 1'd0}     // 若shf[1:0]="01",左移1位
                     | {32{shf_1_0 == 2'b10}} & {alu_src2[29:0], 2'd0}     // 若shf[1:0]="10",左移2位
                     | {32{shf_1_0 == 2'b11}} & {alu_src2[28:0], 3'd0};    // 若shf[1:0]="11",左移3位
    assign sll_step2 = {32{shf_3_2 == 2'b00}} & sll_step1                  // 若shf[3:2]="00",不移位
                     | {32{shf_3_2 == 2'b01}} & {sll_step1[27:0], 4'd0}    // 若shf[3:2]="01",第一次移位结果左移4位
                     | {32{shf_3_2 == 2'b10}} & {sll_step1[23:0], 8'd0}    // 若shf[3:2]="10",第一次移位结果左移8位
                     | {32{shf_3_2 == 2'b11}} & {sll_step1[19:0], 12'd0};  // 若shf[3:2]="11",第一次移位结果左移12位
    assign sll_result = shf[4] ? {sll_step2[15:0], 16'd0} : sll_step2;  // 移位量最高位为 1 时再左移 16 位

    // 逻辑右移 SRL，左侧补零。
    wire [31:0] srl_step1;
    wire [31:0] srl_step2;
    assign srl_step1 = {32{shf_1_0 == 2'b00}} & alu_src2                   // 若shf[1:0]="00",不移位
                     | {32{shf_1_0 == 2'b01}} & {1'd0, alu_src2[31:1]}     // 若shf[1:0]="01",右移1位,高位补0
                     | {32{shf_1_0 == 2'b10}} & {2'd0, alu_src2[31:2]}     // 若shf[1:0]="10",右移2位,高位补0
                     | {32{shf_1_0 == 2'b11}} & {3'd0, alu_src2[31:3]};    // 若shf[1:0]="11",右移3位,高位补0
    assign srl_step2 = {32{shf_3_2 == 2'b00}} & srl_step1                  // 若shf[3:2]="00",不移位
                     | {32{shf_3_2 == 2'b01}} & {4'd0, srl_step1[31:4]}    // 若shf[3:2]="01",第一次移位结果右移4位,高位补0
                     | {32{shf_3_2 == 2'b10}} & {8'd0, srl_step1[31:8]}    // 若shf[3:2]="10",第一次移位结果右移8位,高位补0
                     | {32{shf_3_2 == 2'b11}} & {12'd0, srl_step1[31:12]}; // 若shf[3:2]="11",第一次移位结果右移12位,高位补0
    assign srl_result = shf[4] ? {16'd0, srl_step2[31:16]} : srl_step2;  // 移位量最高位为 1 时再右移 16 位

    // 算术右移 SRA，左侧复制原来的符号位。
    wire [31:0] sra_step1;
    wire [31:0] sra_step2;
    assign sra_step1 = {32{shf_1_0 == 2'b00}} & alu_src2                                 // 若shf[1:0]="00",不移位
                     | {32{shf_1_0 == 2'b01}} & {alu_src2[31], alu_src2[31:1]}           // 若shf[1:0]="01",右移1位,高位补符号位
                     | {32{shf_1_0 == 2'b10}} & {{2{alu_src2[31]}}, alu_src2[31:2]}      // 若shf[1:0]="10",右移2位,高位补符号位
                     | {32{shf_1_0 == 2'b11}} & {{3{alu_src2[31]}}, alu_src2[31:3]};     // 若shf[1:0]="11",右移3位,高位补符号位
    assign sra_step2 = {32{shf_3_2 == 2'b00}} & sra_step1                                // 若shf[3:2]="00",不移位
                     | {32{shf_3_2 == 2'b01}} & {{4{sra_step1[31]}}, sra_step1[31:4]}    // 若shf[3:2]="01",第一次移位结果右移4位,高位补符号位
                     | {32{shf_3_2 == 2'b10}} & {{8{sra_step1[31]}}, sra_step1[31:8]}    // 若shf[3:2]="10",第一次移位结果右移8位,高位补符号位
                     | {32{shf_3_2 == 2'b11}} & {{12{sra_step1[31]}}, sra_step1[31:12]}; // 若shf[3:2]="11",第一次移位结果右移12位,高位补符号位
    assign sra_result = shf[4] ? {{16{sra_step2[31]}}, sra_step2[31:16]} : sra_step2;  // 再右移 16 位时补符号位

    // 根据控制信号从各路候选值中选出最终结果。没有选中运算时输出 0。
    assign alu_result = (alu_add|alu_sub) ? add_sub_result[31:0] :
                        alu_slt           ? slt_result :
                        alu_sltu          ? sltu_result :
                        alu_and           ? and_result :
                        alu_nor           ? nor_result :
                        alu_or            ? or_result  :
                        alu_xor           ? xor_result :
                        alu_sll           ? sll_result :
                        alu_srl           ? srl_result :
                        alu_sra           ? sra_result :
                        alu_lui           ? lui_result :
                        32'd0;
endmodule

// ========================================================================
// [11] 加法器 adder.v  |  ALU 内的 32 位加法怎样实现
// ========================================================================
// 输入两个 32 位数和 1 位进位 cin。拼接 {cout,result} 一共 33 位。
// result 是低 32 位，cout 是最高位进位。这里直接使用 +，由 Vivado 推断加法电路。
// 本实验的 adder.v 供 ALU 复用。PC 加 4 和分支地址的加法另外写在 CPU 中。

`timescale 1ns / 1ps
module adder(
    input  [31:0] operand1,
    input  [31:0] operand2,
    input         cin,
    output [31:0] result,
    output        cout
    );
    assign {cout,result} = operand1 + operand2 + cin;

endmodule

// ========================================================================
// [12] 数据存储器 data_ram.v  |  指令 ROM 和数据 RAM 的分工
// ========================================================================
// ROM 按 PC 给出程序指令，数据 RAM 供 LW 读取、SW 写入。
// 这个模块有 32 个 32 位存储单元，共 128 字节。地址输入选择其中的一个字。
// 屏幕输入的地址只改变观察位置。验收阶乘时看 REG08，负数测试再看 REG09。

`timescale 1ns / 1ps
module data_ram(
    input         clk,         // 时钟
    input  [3:0]  wen,         // 字节写使能
    input  [4:0] addr,        // 地址
    input  [31:0] wdata,       // 写数据
    output reg [31:0] rdata,       // 读数据

    input  [4 :0] test_addr,
    output reg [31:0] test_data
);
    reg [31:0] DM[31:0];  //数据存储器，字节地址7'b000_0000~7'b111_1111

    // 每个写使能对应一个字节。CPU 执行 SW 时四路同时写入一个完整的 32 位字。
    always @(posedge clk)    // 当写控制信号为1，数据写入内存
    begin
        if (wen[3])
        begin
            DM[addr][31:24] <= wdata[31:24];
        end
    end
    always @(posedge clk)
    begin
        if (wen[2])
        begin
            DM[addr][23:16] <= wdata[23:16];
        end
    end
    always @(posedge clk)
    begin
        if (wen[1])
        begin
            DM[addr][15: 8] <= wdata[15: 8];
        end
    end
    always @(posedge clk)
    begin
        if (wen[0])
        begin
            DM[addr][7 : 0] <= wdata[7 : 0];
        end
    end

    // CPU 读端口是组合逻辑，地址选定后就能读出整个字。
    always @(*)
    begin
        case (addr)
            5'd0 : rdata <= DM[0 ];
            5'd1 : rdata <= DM[1 ];
            5'd2 : rdata <= DM[2 ];
            5'd3 : rdata <= DM[3 ];
            5'd4 : rdata <= DM[4 ];
            5'd5 : rdata <= DM[5 ];
            5'd6 : rdata <= DM[6 ];
            5'd7 : rdata <= DM[7 ];
            5'd8 : rdata <= DM[8 ];
            5'd9 : rdata <= DM[9 ];
            5'd10: rdata <= DM[10];
            5'd11: rdata <= DM[11];
            5'd12: rdata <= DM[12];
            5'd13: rdata <= DM[13];
            5'd14: rdata <= DM[14];
            5'd15: rdata <= DM[15];
            5'd16: rdata <= DM[16];
            5'd17: rdata <= DM[17];
            5'd18: rdata <= DM[18];
            5'd19: rdata <= DM[19];
            5'd20: rdata <= DM[20];
            5'd21: rdata <= DM[21];
            5'd22: rdata <= DM[22];
            5'd23: rdata <= DM[23];
            5'd24: rdata <= DM[24];
            5'd25: rdata <= DM[25];
            5'd26: rdata <= DM[26];
            5'd27: rdata <= DM[27];
            5'd28: rdata <= DM[28];
            5'd29: rdata <= DM[29];
            5'd30: rdata <= DM[30];
            5'd31: rdata <= DM[31];
        endcase
    end

    // 独立的调试端口读取 MADDR 指定的字，结果显示在 MDATA。
    always @(*)
    begin
        case (test_addr)
            5'd0 : test_data <= DM[0 ];
            5'd1 : test_data <= DM[1 ];
            5'd2 : test_data <= DM[2 ];
            5'd3 : test_data <= DM[3 ];
            5'd4 : test_data <= DM[4 ];
            5'd5 : test_data <= DM[5 ];
            5'd6 : test_data <= DM[6 ];
            5'd7 : test_data <= DM[7 ];
            5'd8 : test_data <= DM[8 ];
            5'd9 : test_data <= DM[9 ];
            5'd10: test_data <= DM[10];
            5'd11: test_data <= DM[11];
            5'd12: test_data <= DM[12];
            5'd13: test_data <= DM[13];
            5'd14: test_data <= DM[14];
            5'd15: test_data <= DM[15];
            5'd16: test_data <= DM[16];
            5'd17: test_data <= DM[17];
            5'd18: test_data <= DM[18];
            5'd19: test_data <= DM[19];
            5'd20: test_data <= DM[20];
            5'd21: test_data <= DM[21];
            5'd22: test_data <= DM[22];
            5'd23: test_data <= DM[23];
            5'd24: test_data <= DM[24];
            5'd25: test_data <= DM[25];
            5'd26: test_data <= DM[26];
            5'd27: test_data <= DM[27];
            5'd28: test_data <= DM[28];
            5'd29: test_data <= DM[29];
            5'd30: test_data <= DM[30];
            5'd31: test_data <= DM[31];
        endcase
    end
endmodule

// ========================================================================
// [13] 板级顶层 single_cycle_cpu_display.v  |  复位与 SW18 模式选择
// ========================================================================
// 这是烧录版的顶层模块。它连接按键、CPU、板载时钟和课程提供的触摸屏模块。
// 板上复位输入为低有效。先拨 SW18，再按 FPGA_RST。向上选阶乘，向下选阶乘加负数测试。

`timescale 1ns / 1ps
module single_cycle_cpu_display #(
    parameter integer DEBOUNCE_CYCLES = 500000  // 25 MHz 下为 20 ms
)(
    input clk,
    input resetn,    //后缀"n"代表低电平有效

    input btn_clk,
    input sw_neg,    // SW18，复位时选择是否在 6! 后运行负数测试

    output lcd_rst,
    output lcd_cs,
    output lcd_rs,
    output lcd_wr,
    output lcd_rd,
    inout[15:0] lcd_data_io,
    output lcd_bl_ctr,
    inout ct_int,
    inout ct_sda,
    output ct_scl,
    output ct_rstn
    );

    // 板载时钟为 100 MHz。下方的 board_lcd_clock 提供 25 MHz 工作时钟和同步释放的复位。
    wire lab_clk, lab_resetn, raw_lcd_clk;
    board_lcd_clock board_clock (
        .clk(clk), .resetn(resetn),
        .lab_clk(lab_clk), .lab_resetn(lab_resetn), .raw_lcd_clk(raw_lcd_clk)
    );

    // 两级触发器同步 SW18。只在复位期间锁存模式，运行中拨动开关不会临时换程序。
    (* ASYNC_REG = "TRUE" *) reg [1:0] neg_switch_sync = 2'b00;
    reg negative_test = 1'b0;
    always @(posedge lab_clk) begin
        neg_switch_sync <= {neg_switch_sync[0], sw_neg};
        if (!lab_resetn)
            negative_test <= neg_switch_sync[1];
    end

// ========================================================================
// [14] 单步消抖  |  为什么按住 SW_STEP1 不会连走
// ========================================================================
// 上方的 SW_STEP1 接 V6，按下为 0，松开为 1。先使用两级触发器同步按键信号。
// WAIT_IDLE 等待复位后稳定松开，WAIT_PRESS 等待稳定按下，WAIT_RELEASE 等待稳定松开。
// 25 MHz × 0.020 秒 = 500000 个周期。电平中途反复就重新计时。
// 只有确认一次完整的按下和松开后才发一个周期的 step_pulse。

    (* ASYNC_REG = "TRUE" *) reg [1:0] step_sync = 2'b00;
    always @(posedge lab_clk)
        step_sync <= {step_sync[0], btn_clk};

    localparam WAIT_IDLE = 2'd0, WAIT_PRESS = 2'd1, WAIT_RELEASE = 2'd2;
    localparam COUNT_BITS = (DEBOUNCE_CYCLES > 1) ? $clog2(DEBOUNCE_CYCLES) : 1;
    reg [1:0] step_state;
    reg [COUNT_BITS-1:0] stable_count;
    reg step_pulse;
    wire expected_level = (step_state != WAIT_PRESS);

    always @(posedge lab_clk) begin
        step_pulse <= 1'b0;
        if (!lab_resetn) begin
            step_state <= WAIT_IDLE;
            stable_count <= 0;
        end else if (step_sync[1] != expected_level) begin
            stable_count <= 0;  // 触点抖动，重新计算连续稳定的时间
        end else if (stable_count == DEBOUNCE_CYCLES - 1) begin
            stable_count <= 0;
            case (step_state)
                WAIT_IDLE:  step_state <= WAIT_PRESS;
                WAIT_PRESS: step_state <= WAIT_RELEASE;
                WAIT_RELEASE: begin
                    step_state <= WAIT_PRESS;
                    step_pulse <= 1'b1;  // 松开后只产生一个时钟周期的使能
                end
                default: step_state <= WAIT_IDLE;
            endcase
        end else begin
            stable_count <= stable_count + 1'b1;
        end
    end

    // BUFGCE 是带使能的专用时钟缓冲器。正常时仅放行一次单步脉冲。
    // 复位期间要保持时钟有效，因为 CPU 在时钟上升沿将 PC 置为 0。
    wire cpu_clk;
    wire clk_en = !lab_resetn || step_pulse;
    BUFGCE cpu_clk_cg(.I(raw_lcd_clk),.CE(clk_en),.O(cpu_clk));

// ========================================================================
// [15] CPU 和屏幕的连接  |  PC、INST、REG08、MODE、DONE 从哪里来
// ========================================================================
// cpu 是前面 single_cycle_cpu 的实例。如 .clk(cpu_clk)，子模块的 clk 接到顶层的 cpu_clk。
// CPU 使用单步时钟，LCD 模块用 25 MHz 时钟持续工作，所以停在一条指令时也能观察所有寄存器。

    wire [31:0] cpu_pc;    //CPU的PC
    wire [31:0] cpu_inst;  //该PC取出的指令
    wire        cpu_done;  //程序已进入结束自循环
    wire [ 4:0] rf_addr;   //扫描寄存器堆的地址
    wire [31:0] rf_data;   //寄存器堆从调试端口读出的数据
    reg  [31:0] mem_addr;  //要观察的内存地址
    wire [31:0] mem_data;  //内存地址对应的数据
    single_cycle_cpu cpu(
        .clk     (cpu_clk   ),
        .resetn  (lab_resetn    ),
        .negative_test(negative_test),

        .rf_addr (rf_addr ),
        .mem_addr(mem_addr),
        .rf_data (rf_data ),
        .mem_data(mem_data),
        .cpu_pc  (cpu_pc  ),
        .cpu_inst(cpu_inst),
        .cpu_done(cpu_done)
    );

    // lcd_module 是实验箱配套的 LCD 模块。实现由 common/lcd_module.dcp 提供。
    // 屏幕给出区域号 display_number，本模块返回显示名称、32 位数值和有效标志。
    reg         display_valid;
    reg  [39:0] display_name;
    reg  [31:0] display_value;
    wire [5 :0] display_number;
    wire        input_valid;
    wire [31:0] input_value;

    lcd_module u_lcd(
        .clk            (lab_clk           ),   // 25 MHz
        .resetn         (lab_resetn        ),

        .display_valid  (display_valid ),
        .display_name   (display_name  ),
        .display_value  (display_value ),
        .display_number (display_number),
        .input_valid    (input_valid   ),
        .input_value    (input_value   ),

        .lcd_rst        (lcd_rst       ),
        .lcd_cs         (lcd_cs        ),
        .lcd_rs         (lcd_rs        ),
        .lcd_wr         (lcd_wr        ),
        .lcd_rd         (lcd_rd        ),
        .lcd_data_io    (lcd_data_io   ),
        .lcd_bl_ctr     (lcd_bl_ctr    ),
        .ct_int         (ct_int        ),
        .ct_sda         (ct_sda        ),
        .ct_scl         (ct_scl        ),
        .ct_rstn        (ct_rstn       )
    );

    // 触摸输入确认后只更新内存观察地址。阶乘参数已经写在 ROM 中，演示时无需触摸输入。
    always @(posedge lab_clk)
    begin
        if (!lab_resetn)
        begin
            mem_addr <= 32'd0;
        end
        else if (input_valid)
        begin
            mem_addr <= input_value;
        end
    end

    // 第 5 到 36 区显示 32 个寄存器。第 13 区对应 13 - 5 = 8 号寄存器，即 REG08。
    assign rf_addr = display_number-6'd5;
    wire [7:0] reg_tens = 8'd48 + (rf_addr / 5'd10);
    wire [7:0] reg_ones = 8'd48 + (rf_addr % 5'd10);

    // 寄存器编号使用十进制，寄存器值使用十六进制。第 1 和 2 区显示 PC 和 INST，
    // 第 3 和 4 区显示内存地址和数据，第 37 和 38 区显示模式和结束标志。
    always @(posedge lab_clk)
    begin
        if (display_number >6'd4 && display_number <6'd37 )
        begin  //块号5~36显示32个通用寄存器的值
            display_valid <= 1'b1;
            display_name        <= {"REG", reg_tens, reg_ones};
            display_value       <= rf_data;
          end
        else
        begin
            case(display_number)
                6'd1 : //显示PC值
                begin
                    display_valid <= 1'b1;
                    display_name  <= "   PC";
                    display_value <= cpu_pc;
                end
                6'd2 : //显示PC取出的指令
                begin
                    display_valid <= 1'b1;
                    display_name  <= " INST";
                    display_value <= cpu_inst;
                end
                6'd3 : //显示要观察的内存地址
                begin
                    display_valid <= 1'b1;
                    display_name  <= "MADDR";
                    display_value <= mem_addr;
                end
                6'd4 : //显示该内存地址对应的数据
                begin
                    display_valid <= 1'b1;
                    display_name  <= "MDATA";
                    display_value <= mem_data;
                end
                6'd37 :
                begin
                    display_valid <= 1'b1;
                    display_name  <= "MODE ";
                    display_value <= {31'd0, negative_test};
                end
                6'd38 :
                begin
                    display_valid <= 1'b1;
                    display_name  <= "DONE ";
                    display_value <= {31'd0, cpu_done};
                end
                default :
                begin
                    display_valid <= 1'b0;
                end
            endcase
        end
    end
endmodule

// ========================================================================
// [16] 时钟与复位 board_lcd_clock.v  |  工作时钟怎样产生
// ========================================================================
// 板载输入周期 10 ns，也就是 100 MHz。MMCM 将频率乘 10 再除以 40，得到 25 MHz。
// BUFG 用于分配工作时钟。复位键按下或 MMCM 未锁定时，系统保持复位。
// 释放复位且时钟锁定后，连续三个上升沿将 1 移入复位寄存器，最后解除复位。

`timescale 1ns/1ps

module board_lcd_clock(input clk, input resetn,
                       output lab_clk, output lab_resetn, output raw_lcd_clk);
    wire feedback, locked;
    MMCME2_BASE #(.CLKIN1_PERIOD(10.0), .CLKFBOUT_MULT_F(10.0),
                  .CLKOUT0_DIVIDE_F(40.0)) clock_mmcm (
        .CLKIN1(clk), .CLKFBIN(feedback), .CLKFBOUT(feedback),
        .CLKOUT0(raw_lcd_clk), .LOCKED(locked), .PWRDWN(1'b0), .RST(1'b0)
    );
    BUFG lcd_buffer (.I(raw_lcd_clk), .O(lab_clk));

    wire release_request = resetn & locked;
    (* ASYNC_REG = "TRUE" *) reg [2:0] reset_pipe = 3'b000;
    always @(posedge lab_clk or negedge release_request) begin
        if (!release_request)
            reset_pipe <= 3'b000;
        else
            reset_pipe <= {reset_pipe[1:0], 1'b1};
    end
    assign lab_resetn = reset_pipe[2];
endmodule

// ========================================================================
// [17] 引脚和构建说明  |  为什么上方的按键能控制 CPU
// ========================================================================
// 下面摘录板上连接。XDC 是 Vivado 约束，放在此处只作讲解注释。
// clk       AC19   板载时钟输入，周期 10 ns
// resetn    Y3     FPGA_RST，按下为 0
// btn_clk   V6     SW_STEP1，上方按键。原来的 SW_STEP0 接 Y5，本版不使用
// sw_neg    AC21   SW18，选择普通阶乘或附加负数测试
// LCD 和触摸屏的完整引脚分配见同版 board.xdc。触摸屏内部实现由 lcd_module.dcp 提供。
// tb_factorial.v 与 tb_step1.v 是仿真测试，分别验证程序和单步键，不进入板上电路。
