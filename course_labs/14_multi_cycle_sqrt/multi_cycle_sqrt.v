// 多周期 MIPS CPU 指令设计    MULTU / MFLO    Artix-7 V1.3    Vivado 2019.2
// 验收用单文件源码。基于 LOONGSON 2016-04-14 实验 7，复用译码、ALU 及 RAM 等模块。
// 顶层 multi_cycle_cpu_display。配套 board.xdc 和 lcd_module.dcp。
// SW18 向上、SW19 向上时，松开上方 SW_STEP1 执行一条指令。
// SW18 向下运行到结束。仅 SW19 向下时，一次按键只推进一个 CPU 周期。
// FPGA_RST 恢复 COE 默认数。屏幕输入十进制 0 到 32767，或完整第一条指令 2409xxxx。
// 默认 31。第 4 步 LO=9，第 5 步 REG10=9。结束时 REG08=5，REG10 和 LO 均为 0x24。
// 讲解顺序见各段标题。PC 和指令、寄存器值均为十六进制，N_DEC 和 R_DEC 为十进制。
`timescale 1ns/1ps

// [01] 老师给的 21 条机器码。build.tcl 会从 inst_multicycle.coe 装入表中各项。
// 地址 PC 每次加 4，故 ROM 用 PC[9:2] 选字。直接仿真本文件时使用表中默认内容。
// N=31 时 p 从 3 到 4、5、6，最后一次比较发现 36 大于 31，退 1 得到 5。
module inst_rom(
    input [7:0] addr, input use_input, input [14:0] input_n,
    output [31:0] first, output [31:0] inst
);
    reg [31:0] words [0:20];
    initial begin
        words[ 0] = 32'h2409001F;  // 00  addiu $t1,$zero,31    # N，现场换数只改这个立即数
        words[ 1] = 32'h240D0001;  // 04  addiu $t5,$zero,1     # 步长
        words[ 2] = 32'h000940C3;  // 08  sra   $t0,$t1,3       # 初值 p = N >> 3
        words[ 3] = 32'h01080019;  // 0C  multu $t0,$t0         # HI:LO = p*p
        words[ 4] = 32'h00005012;  // 10  mflo  $t2             # 读出低 32 位
        words[ 5] = 32'h112A000E;  // 14  beq   $t1,$t2,ending  # 完全平方数直接结束
        words[ 6] = 32'h0149602B;  // 18  sltu  $t4,$t2,$t1     # 上一次 p*p < N 吗
        words[ 7] = 32'h1D800002;  // 1C  bgtz  $t4,inc_p       # loop，偏小时加 1
        words[ 8] = 32'h010D4023;  // 20  subu  $t0,$t0,$t5     # 否则减 1
        words[ 9] = 32'h0800000B;  // 24  j     p_times_p
        words[10] = 32'h010D4021;  // 28  addu  $t0,$t0,$t5     # inc_p
        words[11] = 32'h01080019;  // 2C  multu $t0,$t0         # p_times_p
        words[12] = 32'h00005012;  // 30  mflo  $t2
        words[13] = 32'h112A0006;  // 34  beq   $t1,$t2,ending
        words[14] = 32'h0149702B;  // 38  sltu  $t6,$t2,$t1     # 本次 p*p < N 吗
        words[15] = 32'h15CC0002;  // 3C  bne   $t6,$t4,rectify # 两次比较不同，说明越过了根
        words[16] = 32'h01C06021;  // 40  addu  $t4,$t6,$zero   # 记录本次方向
        words[17] = 32'h08000007;  // 44  j     loop
        words[18] = 32'h15C00001;  // 48  bne   $t6,$zero,ending # rectify，当前偏小则保留 p
        words[19] = 32'h010D4023;  // 4C  subu  $t0,$t0,$t5     # 当前偏大则退 1
        words[20] = 32'h08000014;  // 50  j     ending          # 结束自循环，REG08 为向下取整的平方根
    end
    // ADDIU 对立即数做符号扩展。限制 N 为非负，避免 0x8000 被解释为负数。
    assign first = use_input ? {words[0][31:16],1'b0,input_n} : words[0];
    assign inst = (addr == 0) ? first : (addr <= 20 ? words[addr[4:0]] : 32'd0);
endmodule

// [02] 取指、译码、执行、访存和写回共用一个时钟，ce=0 时暂停。
// 与原实验 7 一样，非链接跳转在译码结束。使用组合 ROM，取指一拍，数据 RAM 仍同步读。
// 本实验无分支延迟槽。屏幕上的 PC、INST 始终对应同一条指令。
module multi_cycle_cpu(
    input clk, input resetn, input ce,
    input use_input, input [14:0] input_n, input [4:0] rf_addr,
    output [31:0] rf_data, output [31:0] first, output [31:0] inst,
    output reg [31:0] pc, output reg [2:0] state,
    output [31:0] hi, output [31:0] lo, output [31:0] root,
    output reg [31:0] count, output done, output retire
);
    localparam FETCH=3'd1, DECODE=3'd2, EXE=3'd3, MEM=3'd4, WB=3'd5;
    inst_rom rom(.addr(pc[9:2]),.use_input(use_input),.input_n(input_n),
                 .first(first),.inst(inst));
    // 终点是一条跳回自身的 J。进入该地址后冻结现场，保留最后的乘积。
    assign done = resetn && state==FETCH && inst[31:26]==6'b000010 && inst[25:0]==pc[27:2];
    wire advance = resetn && ce && !done;
    reg [63:0] if_id;
    wire [4:0] rs, rt;
    wire [31:0] a, b;
    wire [32:0] branch;
    wire branch_only, is_multu, is_mflo;
    wire [149:0] id_bus;
    decode id(.ID_valid(state==DECODE),.IF_ID_bus_r(if_id),.rs_value(a),.rt_value(b),
        .rs(rs),.rt(rt),.jbr_bus(branch),.jbr_not_link(branch_only),
        .ID_over(),.ID_EXE_bus(id_bus),.ID_pc(),.inst_MULTU(is_multu),.inst_MFLO(is_mflo));

    // [03] 译码结束时锁存操作数和控制位，直到本指令完成。下面的寄存器是各阶段的分界。
    reg [31:0] next_pc, x_a, x_b, store_data, result, wb_data;
    reg [11:0] alu_ctl;
    reg [3:0] mem_ctl;
    reg write_reg, x_multu, x_mflo, read_pending;
    reg [4:0] dest;
    wire [31:0] alu_y;
    alu basic(.alu_control(alu_ctl),.alu_src1(x_a),.alu_src2(x_b),.alu_result(alu_y));
    hilo_unit product(.clk(clk),.resetn(resetn),.write(advance && state==EXE && x_multu),
        .a(x_a),.b(x_b),.hi(hi),.lo(lo));

    // 同步写、异步读。$zero 恒为 0。复位或输入新题后清空通用寄存器和 HI、LO。
    reg [31:0] rf[0:31];
    assign a = rs==0 ? 32'd0 : rf[rs];
    assign b = rt==0 ? 32'd0 : rf[rt];
    assign rf_data = rf_addr==0 ? 32'd0 : rf[rf_addr];
    assign root = rf[8]; // 仅接到显示端，根的计算由程序完成
    integer k;
    always @(posedge clk) begin
        if (!resetn) begin
            for (k=0;k<32;k=k+1) rf[k] <= 0;
        end else if (advance && state==WB && write_reg && dest!=0) begin
            rf[dest] <= wb_data;
        end
    end

    // 数据存储器沿用实验 7 的字和字节访问。求根程序只用寄存器。
    wire load_op = mem_ctl[3], store_op = mem_ctl[2], word_op = mem_ctl[1];
    wire [3:0] wen = advance && state==MEM && store_op ?
                     (word_op ? 4'hf : (4'b0001 << result[1:0])) : 4'd0;
    wire [31:0] rdata;
    wire [7:0] byte_data = rdata[8*result[1:0] +: 8];
    wire [31:0] load_value = word_op ? rdata : {{24{mem_ctl[0] && byte_data[7]}},byte_data};
    data_ram ram(.clka(clk),.wea(wen),.addra(result[9:2]),
        .dina(word_op ? store_data : {4{store_data[7:0]}}),.douta(rdata),
        .clkb(clk),.web(4'd0),.addrb(8'd0),.dinb(32'd0),.doutb());

    // [04] 状态机。每次有效时钟走一拍。retire 表示这拍结束时完成了一整条指令。
    assign retire = advance && ((state==DECODE && branch_only) || state==WB);
    always @(posedge clk) begin
        if (!resetn) begin
            state <= FETCH; pc <= 0; count <= 0; if_id <= 0; read_pending <= 0;
            next_pc <= 0; x_multu <= 0; x_mflo <= 0; write_reg <= 0;
            dest <= 0; alu_ctl <= 0; x_a <= 0; x_b <= 0; mem_ctl <= 0;
            store_data <= 0; result <= 0; wb_data <= 0;
        end else if (advance) begin
            if (retire) count <= count + 1'b1;
            case (state)
                FETCH: begin
                    if_id <= {pc,inst};
                    state <= DECODE;
                end
                DECODE: begin
                    if (branch_only) begin
                        pc <= branch[32] ? branch[31:0] : pc+4;
                        state <= FETCH;
                    end else begin
                        next_pc <= branch[32] ? branch[31:0] : pc+4;
                        {alu_ctl,x_a,x_b,mem_ctl,store_data,write_reg,dest} <= id_bus[149:32];
                        x_multu <= is_multu;
                        x_mflo <= is_mflo;
                        state <= EXE;
                    end
                end
                EXE: begin
                    // MFLO 选择上一条 MULTU 存下来的 LO，经 MEM 传递，在 WB 写入 rd。
                    result <= x_mflo ? lo : alu_y;
                    read_pending <= 0;
                    state <= MEM;
                end
                MEM: begin
                    if (load_op && !read_pending) read_pending <= 1;
                    else begin
                        wb_data <= load_op ? load_value : result;
                        state <= WB;
                    end
                end
                WB: begin
                    pc <= next_pc;
                    state <= FETCH;
                end
                default: state <= FETCH;
            endcase
        end
    end
endmodule

// [05] MULTU 的两个源都是无符号的 32 位数。使用完整 64 位乘积。
// 例如 FFFFFFFF × 2 得到 00000001_FFFFFFFE，可用高 32 位区分有符号乘法。
// MULTU 只写 HI、LO。MFLO 不改变它们，只读取 LO 并写到指定的通用寄存器。
module hilo_unit(input clk,input resetn,input write,input [31:0] a,b,
                 output reg [31:0] hi,lo);
    wire [63:0] unsigned_product = a * b;
    always @(posedge clk) begin
        if (!resetn) {hi,lo} <= 64'd0;
        else if (write) {hi,lo} <= unsigned_product;
    end
endmodule


`timescale 1ns / 1ps
//*************************************************************************
//   > 文件名: decode.v
//   > 描述  :多周期CPU的译码模块
//   > 作者  : LOONGSON
//   > 日期  : 2016-04-14
//*************************************************************************
// [06] 指令译码。保留实验 7 的 ALU、访存和跳转译码，增加 MULTU、MFLO。
module decode(                      // 译码级
    input              ID_valid,    // 译码级有效信号
    input      [ 63:0] IF_ID_bus_r, // IF->ID总线
    input      [ 31:0] rs_value,    // 第一源操作数值
    input      [ 31:0] rt_value,    // 第二源操作数值
    output     [  4:0] rs,          // 第一源操作数地址
    output     [  4:0] rt,          // 第二源操作数地址
    output     [ 32:0] jbr_bus,     // 跳转总线
    output             jbr_not_link,// 指令为跳转分支指令,且非link类指令
    output             ID_over,     // ID模块执行完成
    output    [149:0]  ID_EXE_bus,  // ID->EXE总线

    //展示PC
    output inst_MULTU, output inst_MFLO,
    output     [ 31:0] ID_pc
);
//-----{IF->ID总线}begin
    wire [31:0] pc;
    wire [31:0] inst;
    assign {pc, inst} = IF_ID_bus_r;  // IF->ID总线传PC和指令
//-----{IF->ID总线}end

//-----{指令译码}begin
    wire [5:0] op;
    wire [4:0] rd;
    wire [4:0] sa;
    wire [5:0] funct;
    wire [15:0] imm;
    wire [15:0] offset;
    wire [25:0] target;

    assign op     = inst[31:26];  // 操作码
    assign rs     = inst[25:21];  // 源操作数1
    assign rt     = inst[20:16];  // 源操作数2
    assign rd     = inst[15:11];  // 目标操作数
    assign sa     = inst[10:6];   // 特殊域，可能存放偏移量
    assign funct  = inst[5:0];    // 功能码
    assign imm    = inst[15:0];   // 立即数
    assign offset = inst[15:0];   // 地址偏移量
    assign target = inst[25:0];   // 目标地址

    // 实现指令列表
    wire inst_ADDU, inst_SUBU , inst_SLT , inst_AND;
    wire inst_NOR , inst_OR   , inst_XOR , inst_SLL;
    wire inst_SRL , inst_ADDIU, inst_BEQ , inst_BNE;
    wire inst_LW  , inst_SW   , inst_LUI , inst_J;
    wire inst_SLTU, inst_JALR , inst_JR  , inst_SLLV;
    wire inst_SRA , inst_SRAV , inst_SRLV, inst_SLTIU;
    wire inst_SLTI, inst_BGEZ , inst_BGTZ, inst_BLEZ;
    wire inst_BLTZ, inst_LB   , inst_LBU , inst_SB;
    wire inst_ANDI, inst_ORI  , inst_XORI, inst_JAL;
    wire op_zero;  // 操作码全0
    wire sa_zero;  // sa域全0
    assign op_zero = ~(|op);
    assign sa_zero = ~(|sa);
    assign inst_ADDU  = op_zero & sa_zero    & (funct == 6'b100001);//无符号加法
    assign inst_SUBU  = op_zero & sa_zero    & (funct == 6'b100011);//无符号减法
    assign inst_SLT   = op_zero & sa_zero    & (funct == 6'b101010);//小于则置位
    assign inst_SLTU  = op_zero & sa_zero    & (funct == 6'b101011);//无符号小则置
    assign inst_JALR  = op_zero & (rt==5'd0) & (rd==5'd31)
                      & sa_zero & (funct == 6'b001001);          //跳转寄存器并链接
    assign inst_JR    = op_zero & (rt==5'd0) & (rd==5'd0 )
                      & sa_zero & (funct == 6'b001000);             //跳转寄存器
    assign inst_AND   = op_zero & sa_zero    & (funct == 6'b100100);//与运算
    assign inst_NOR   = op_zero & sa_zero    & (funct == 6'b100111);//或非运算
    assign inst_OR    = op_zero & sa_zero    & (funct == 6'b100101);//或运算
    assign inst_XOR   = op_zero & sa_zero    & (funct == 6'b100110);//异或运算
    assign inst_SLL   = op_zero & (rs==5'd0) & (funct == 6'b000000);//逻辑左移
    assign inst_SLLV  = op_zero & sa_zero    & (funct == 6'b000100);//变量逻辑左移
    assign inst_SRA   = op_zero & (rs==5'd0) & (funct == 6'b000011);//算术右移
    assign inst_SRAV  = op_zero & sa_zero    & (funct == 6'b000111);//变量算术右移
    assign inst_SRL   = op_zero & (rs==5'd0) & (funct == 6'b000010);//逻辑右移
    assign inst_SRLV  = op_zero & sa_zero    & (funct == 6'b000110);//变量逻辑右移
    assign inst_ADDIU = (op == 6'b001001);              //立即数无符号加法
    assign inst_SLTI  = (op == 6'b001010);              //小于立即数则置位
    assign inst_SLTIU = (op == 6'b001011);              //无符号小于立即数则置位
    assign inst_BEQ   = (op == 6'b000100);              //判断相等跳转
    assign inst_BGEZ  = (op == 6'b000001) & (rt==5'd1); //大于等于0跳转
    assign inst_BGTZ  = (op == 6'b000111) & (rt==5'd0); //大于0跳转
    assign inst_BLEZ  = (op == 6'b000110) & (rt==5'd0); //小于等于0跳转
    assign inst_BLTZ  = (op == 6'b000001) & (rt==5'd0); //小于0跳转
    assign inst_BNE   = (op == 6'b000101);              //判断不等跳转
    assign inst_LW    = (op == 6'b100011);              //从内存装载字
    assign inst_SW    = (op == 6'b101011);              //向内存存储字
    assign inst_LB    = (op == 6'b100000);              //load字节（符号扩展）
    assign inst_LBU   = (op == 6'b100100);              //load字节（无符号扩展）
    assign inst_SB    = (op == 6'b101000);              //向内存存储字节
    assign inst_ANDI  = (op == 6'b001100);              //立即数与
    assign inst_LUI   = (op == 6'b001111) & (rs==5'd0); //立即数装载高半字节
    assign inst_ORI   = (op == 6'b001101);              //立即数或
    assign inst_XORI  = (op == 6'b001110);              //立即数异或
    assign inst_J     = (op == 6'b000010);              //跳转
    assign inst_JAL   = (op == 6'b000011);              //跳转和链接

    // 01080019 = multu $t0,$t0。仅使用 rs、rt，rd 和 sa 必须是 0。
    assign inst_MULTU = op_zero && rd==0 && sa_zero && funct==6'h19;
    // 00005012 = mflo $t2。rs、rt、sa 都为 0，rd 是 10。
    assign inst_MFLO  = op_zero && rs==0 && rt==0 && sa_zero && funct==6'h12;

    //跳转分支指令
    wire inst_jr;    //寄存器跳转指令
    wire inst_j_link;//链接跳转指令
    assign inst_jr     = inst_JALR | inst_JR;
    assign inst_j_link = inst_JAL  | inst_JALR;
    assign jbr_not_link= inst_J    | inst_JR      //全部非link类跳转指令
                       | inst_BEQ  | inst_BNE  | inst_BGEZ
                       | inst_BGTZ | inst_BLEZ | inst_BLTZ;

    //load store
    wire inst_load;
    wire inst_store;
    assign inst_load  = inst_LW | inst_LB | inst_LBU;  // load指令
    assign inst_store = inst_SW | inst_SB;             // store指令

    //alu操作分类
    wire inst_add, inst_sub, inst_slt,inst_sltu;
    wire inst_and, inst_nor, inst_or, inst_xor;
    wire inst_sll, inst_srl, inst_sra,inst_lui;
    assign inst_add = inst_ADDU  | inst_ADDIU | inst_load
                     | inst_store | inst_j_link;            // 做加法
    assign inst_sub = inst_SUBU;                            // 减法
    assign inst_slt = inst_SLT | inst_SLTI;                 // 有符号小于置位
    assign inst_sltu= inst_SLTIU | inst_SLTU;               // 无符号小于置位
    assign inst_and = inst_AND | inst_ANDI;                 // 逻辑与
    assign inst_nor = inst_NOR;                             // 逻辑或非
    assign inst_or  = inst_OR  | inst_ORI;                  // 逻辑或
    assign inst_xor = inst_XOR | inst_XORI;                 // 逻辑异或
    assign inst_sll = inst_SLL | inst_SLLV;                 // 逻辑左移
    assign inst_srl = inst_SRL | inst_SRLV;                 // 逻辑右移
    assign inst_sra = inst_SRA | inst_SRAV;                 // 算术右移
    assign inst_lui = inst_LUI;                             // 立即数装载高位

    //使用sa域作为偏移量的移位指令
    wire inst_shf_sa;
    assign inst_shf_sa =  inst_SLL | inst_SRL | inst_SRA;

    //依据立即数扩展方式分类
    wire inst_imm_zero; //立即数0扩展
    wire inst_imm_sign; //立即数符号扩展
    assign inst_imm_zero = inst_ANDI  | inst_LUI  | inst_ORI | inst_XORI;
    assign inst_imm_sign = inst_ADDIU | inst_SLTI | inst_SLTIU
                         | inst_load  | inst_store;

    //依据目的寄存器号分类
    wire inst_wdest_rt;  // 寄存器堆写入地址为rt的指令
    wire inst_wdest_31;  // 寄存器堆写入地址为31的指令
    wire inst_wdest_rd;  // 寄存器堆写入地址为rd的指令
    assign inst_wdest_rt = inst_imm_zero | inst_ADDIU | inst_SLTI
                         | inst_SLTIU    | inst_load;
    assign inst_wdest_31 = inst_JAL;
    assign inst_wdest_rd = inst_ADDU | inst_SUBU | inst_SLT  | inst_SLTU
                         | inst_JALR | inst_AND  | inst_NOR  | inst_OR
                         | inst_XOR  | inst_SLL  | inst_SLLV | inst_SRA
                         | inst_SRAV | inst_SRL  | inst_SRLV | inst_MFLO; // MULTU 不写 GPR
//-----{指令译码}end

//-----{分支指令执行}begin
    //无条件跳转
    wire        j_taken;
    wire [31:0] j_target;
    assign j_taken = inst_J | inst_JAL | inst_jr;
    wire [31:0] pc_plus4 = pc + 32'd4;
    // 直接跳转使用 PC+4 的高四位。
    assign j_target = inst_jr ? rs_value : {pc_plus4[31:28],target,2'b00};

    //branch指令
    wire rs_equql_rt;
    wire rs_ez;
    wire rs_ltz;
    assign rs_equql_rt = (rs_value == rt_value);   // GPR[rs]==GPR[rt]
    assign rs_ez       = ~(|rs_value);             // rs寄存器值为0
    assign rs_ltz      = rs_value[31];             // rs寄存器值小于0
    wire br_taken;
    wire [31:0] br_target;
    assign br_taken = inst_BEQ  & rs_equql_rt      // 相等跳转
                    | inst_BNE  & ~rs_equql_rt     // 不等跳转
                    | inst_BGEZ & ~rs_ltz          // 大于等于0跳转
                    | inst_BGTZ & ~rs_ltz & ~rs_ez // 大于0跳转
                    | inst_BLEZ & (rs_ltz | rs_ez) // 小于等于0跳转
                    | inst_BLTZ & rs_ltz;          // 小于0跳转
    // 以 PC+4 为基准。PC=0x14 的 112A000E 在相等时跳到 0x50。
    assign br_target = pc_plus4 + {{14{offset[15]}},offset,2'b00};

    //jump and branch指令
    wire jbr_taken;
    wire [31:0] jbr_target;
    assign jbr_taken  = j_taken | br_taken;
    assign jbr_target = j_taken ? j_target : br_target;

    //ID到IF的跳转总线
    assign jbr_bus = {jbr_taken, jbr_target};
//-----{分支指令执行}end

//-----{ID执行完成}begin
    //由于是多周期的，不存在数据相关
    //故ID模块一拍就能完成所有操作
    //故ID_valid即是ID_over信号
    assign ID_over = ID_valid;
//-----{ID执行完成}end

//-----{ID->EXE总线}begin
    //EXE需要用到的信息
    //ALU两个源操作数和控制信号
    wire [11:0] alu_control;
    wire [31:0] alu_operand1;
    wire [31:0] alu_operand2;

    //所谓链接跳转是将跳转返回的PC值存放到31号寄存器里
    //在多周期CPU里，不考虑延迟槽，故链接跳转需要计算PC+4，存放到31号寄存器里
    assign alu_operand1 = inst_j_link ? pc :
                          inst_shf_sa ? {27'd0,sa} : rs_value;
    assign alu_operand2 = inst_j_link ? 32'd4 :
                          inst_imm_zero ? {16'd0, imm} :
                          inst_imm_sign ?  {{16{imm[15]}}, imm} : rt_value;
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
    //访存需要用到的load/store信息
    wire lb_sign;  //load一字节为有符号load
    wire ls_word;  //load/store为字节还是字,0:byte;1:word
    wire [3:0] mem_control;  //MEM需要使用的控制信号
    wire [31:0] store_data;  //store操作的存的数据
    assign lb_sign = inst_LB;
    assign ls_word = inst_LW | inst_SW;
    assign mem_control = {inst_load,
                          inst_store,
                          ls_word,
                          lb_sign };

    //写回需要用到的信息
    wire       rf_wen;    //写回的寄存器写使能
    wire [4:0] rf_wdest;  //写回的目的寄存器
    assign rf_wen   = inst_wdest_rt | inst_wdest_31 | inst_wdest_rd;
    assign rf_wdest = inst_wdest_rt ? rt :      //在不写寄存器堆时，设置为0
                      inst_wdest_31 ? 5'd31 :
                      inst_wdest_rd ? rd : 5'd0;
    assign store_data = rt_value;
   assign ID_EXE_bus = {alu_control,alu_operand1, alu_operand2, //EXE需要使用的信息
                        mem_control,store_data,                 //MEM需要使用的信号
                        rf_wen, rf_wdest,                       //WB需要使用的信号
                        pc};                                    //PC值
//-----{ID->EXE总线}end

//-----{展示ID模块的PC值}begin
    assign ID_pc = pc;
//-----{展示ID模块的PC值}end
endmodule


// [07] 板级顶层。LCD 始终刷新，CPU 用时钟使能暂停，无需把机械按键当时钟。
module multi_cycle_cpu_display #(parameter integer DEBOUNCE_CYCLES=500000)(
    input clk,input resetn,input btn_clk,input sw_auto,input sw_cycle,
    output lcd_rst, lcd_cs, lcd_rs, lcd_wr, lcd_rd, lcd_bl_ctr,
    inout [15:0] lcd_data_io, inout ct_int,ct_sda, output ct_scl,ct_rstn
);
    wire lab_clk,lab_resetn;
    board_lcd_clock clock_gen(.clk(clk),.resetn(resetn),.lab_clk(lab_clk),
                              .lab_resetn(lab_resetn),.raw_lcd_clk());
    (* ASYNC_REG = "TRUE" *) reg [1:0] sw_meta=0, sw_sync=0;
    always @(posedge lab_clk) begin
        sw_meta <= {sw_cycle,sw_auto};
        sw_sync <= sw_meta;
    end
    wire auto_run = sw_sync[0];
    wire cycle_mode = sw_sync[1] && !auto_run;

    // [08] 触摸屏原始数据是每个按键一位十六进制。普通输入按逐位十进制解析。
    // 输入 31 时得到十进制 31，即 0x1F。也可直接输入完整指令 2409001F。
    wire input_valid;
    wire [31:0] input_value;
    wire [5:0] display_number;
    reg display_valid;
    reg [39:0] display_name;
    reg [31:0] display_value;
    lcd_module u_lcd(
        .clk(lab_clk),.resetn(lab_resetn),.display_valid(display_valid),
        .display_name(display_name),.display_value(display_value),.display_number(display_number),
        .input_valid(input_valid),.input_value(input_value),
        .lcd_rst(lcd_rst),.lcd_cs(lcd_cs),.lcd_rs(lcd_rs),.lcd_wr(lcd_wr),.lcd_rd(lcd_rd),
        .lcd_data_io(lcd_data_io),.lcd_bl_ctr(lcd_bl_ctr),.ct_int(ct_int),.ct_sda(ct_sda),
        .ct_scl(ct_scl),.ct_rstn(ct_rstn)
    );

    reg [16:0] decimal_value;
    reg digits_ok;
    integer digit;
    always @* begin
        digits_ok = input_value[31:20] == 0;
        decimal_value = 0;
        for (digit=4;digit>=0;digit=digit-1) begin
            if (input_value[4*digit +: 4]>9) digits_ok = 0;
            decimal_value = decimal_value * 17'd10 + input_value[4*digit +: 4];
        end
    end
    wire full_word = input_value[31:15] == {16'h2409,1'b0};
    wire valid_n = full_word || (digits_ok && decimal_value<=32767);
    reg valid_d, use_input, bad_input;
    reg [14:0] input_n;
    wire submit = input_valid && !valid_d;
    wire reload = submit && valid_n;
    always @(posedge lab_clk) begin
        if (!lab_resetn) begin
            valid_d <= 0; use_input <= 0; input_n <= 0; bad_input <= 0;
        end else begin
            valid_d <= input_valid;
            if (submit) begin
                bad_input <= !valid_n;
                if (valid_n) begin
                    input_n <= full_word ? input_value[14:0] : decimal_value[14:0];
                    use_input <= 1;
                end
            end
        end
    end

    // [09] SW_STEP1 防抖。上电或换数后等按键稳定松开，再识别按下、松开各 20 ms。
    wire cpu_resetn = lab_resetn && !reload;
    wire step;
    step_filter #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) button(
        .clk(lab_clk),.resetn(cpu_resetn),.key_n(btn_clk),.pulse(step));
    wire done,retire;
    wire [31:0] pc, inst, first, hi, lo, root, count, rf_data;
    wire [2:0] state;
    reg finish_instruction;
    // 指令单步从一次松开开始，持续到该指令提交。微步只给一个周期。
    wire ce = auto_run || finish_instruction || step;
    always @(posedge lab_clk) begin
        if (!cpu_resetn || done || retire || auto_run) finish_instruction <= 0;
        else if (step && !cycle_mode) finish_instruction <= 1;
    end
    wire [4:0] rf_addr = display_number - 6'd13;
    multi_cycle_cpu cpu(
        .clk(lab_clk),.resetn(cpu_resetn),.ce(ce),.use_input(use_input),.input_n(input_n),
        .rf_addr(rf_addr),.rf_data(rf_data),.first(first),.inst(inst),.pc(pc),.state(state),
        .hi(hi),.lo(lo),.root(root),.count(count),.done(done),.retire(retire)
    );

    // [10] 屏幕。N_DEC、R_DEC 按十进制显示，REG08 为原始十六进制结果。
    // 其余数据为十六进制。REG 编号使用十进制，REG10 对应 $t2。
    wire [19:0] decimal_n, decimal_root;
    to_bcd show_n(.value(first[14:0]),.bcd(decimal_n));
    to_bcd show_p(.value(root[14:0]),.bcd(decimal_root));
    wire [7:0] tens = 8'd48 + (rf_addr / 5'd10);
    wire [7:0] ones = 8'd48 + (rf_addr % 5'd10);
    always @(posedge lab_clk) begin
        display_valid <= 1;
        case (display_number)
            1:  begin display_name <= "N_DEC"; display_value <= {12'd0,decimal_n}; end
            2:  begin display_name <= "R_DEC"; display_value <= {12'd0,decimal_root}; end
            3:  begin display_name <= " DONE"; display_value <= {31'd0,done}; end
            4:  begin display_name <= "   PC"; display_value <= pc; end
            5:  begin display_name <= " INST"; display_value <= inst; end
            6:  begin display_name <= "STATE"; display_value <= {29'd0,state}; end
            7:  begin display_name <= "   HI"; display_value <= hi; end
            8:  begin display_name <= "   LO"; display_value <= lo; end
            9:  begin display_name <= "FIRST"; display_value <= first; end
            10: begin display_name <= " MODE"; display_value <= auto_run ? 1 : cycle_mode ? 2 : 0; end
            11: begin display_name <= "  ERR"; display_value <= {31'd0,bad_input}; end
            12: begin display_name <= "COUNT"; display_value <= count; end
            default: begin
                display_valid <= display_number>=13 && display_number<=44;
                display_name <= {"REG",tens,ones};
                display_value <= rf_data;
            end
        endcase
    end
endmodule

// [11] 显示用的二进制转十进制。每次移入一位前将大于等于 5 的十进制位加 3。
// 这段电路只转换数字的显示格式，完全不参与平方根计算。
module to_bcd(input [14:0] value,output reg [19:0] bcd);
    integer i,j;
    always @* begin
        bcd = 0;
        for (i=14;i>=0;i=i-1) begin
            for (j=0;j<5;j=j+1)
                if (bcd[4*j +: 4]>=5) bcd[4*j +: 4]=bcd[4*j +: 4]+4'd3;
            bcd = {bcd[18:0],value[i]};
        end
    end
endmodule

module step_filter #(parameter integer DEBOUNCE_CYCLES=500000)(
    input clk,input resetn,input key_n,output reg pulse
);
    (* ASYNC_REG = "TRUE" *) reg [1:0] sync_key=0;
    always @(posedge clk) sync_key <= {sync_key[0],key_n};
    localparam WAIT_IDLE=0, WAIT_PRESS=1, WAIT_RELEASE=2;
    localparam W=(DEBOUNCE_CYCLES>1) ? $clog2(DEBOUNCE_CYCLES) : 1;
    reg [W-1:0] stable;
    reg [1:0] phase;
    always @(posedge clk) begin
        pulse <= 0;
        if (!resetn) begin phase<=WAIT_IDLE; stable<=0; end
        else if (sync_key[1] != (phase!=WAIT_PRESS)) stable<=0;
        else if (stable==DEBOUNCE_CYCLES-1) begin
            stable <= 0;
            case (phase)
                WAIT_IDLE: phase <= WAIT_PRESS;
                WAIT_PRESS: phase <= WAIT_RELEASE;
                WAIT_RELEASE: begin pulse<=1; phase<=WAIT_PRESS; end
                default: phase <= WAIT_IDLE;
            endcase
        end else stable<=stable+1'b1;
    end
endmodule


// [12] 实验箱时钟、基本 ALU、加法器和同步数据 RAM。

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


`timescale 1ns / 1ps
//*************************************************************************
//   > 文件名: alu.v
//   > 描述  ：ALU模块，可做12种操作
//   > 作者  : LOONGSON
//   > 日期  : 2016-04-14
//*************************************************************************
module alu(
    input  [11:0] alu_control,  // ALU控制信号
    input  [31:0] alu_src1,     // ALU操作数1,为补码
    input  [31:0] alu_src2,     // ALU操作数2，为补码
    output [31:0] alu_result    // ALU结果
    );

    // ALU控制信号，独热码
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

    assign and_result = alu_src1 & alu_src2;      // 与结果为两数按位与
    assign or_result  = alu_src1 | alu_src2;      // 或结果为两数按位或
    assign nor_result = ~or_result;               // 或非结果为或结果按位取反
    assign xor_result = alu_src1 ^ alu_src2;      // 异或结果为两数按位异或
    assign lui_result = {alu_src2[15:0], 16'd0};  // 立即数装载结果为立即数移位至高16位

//-----{加法器}begin
//add,sub,slt,sltu均使用该模块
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

    //加减结果
    assign add_sub_result = adder_result;

    //slt结果
    //adder_src1[31] adder_src2[31] adder_result[31]
    //       0             1           X(0或1)       "正-负"，显然小于不成立
    //       0             0             1           相减为负，说明小于
    //       0             0             0           相减为正，说明不小于
    //       1             1             1           相减为负，说明小于
    //       1             1             0           相减为正，说明不小于
    //       1             0           X(0或1)       "负-正"，显然小于成立
    assign slt_result[31:1] = 31'd0;
    assign slt_result[0]    = (alu_src1[31] & ~alu_src2[31]) | (~(alu_src1[31]^alu_src2[31]) & adder_result[31]);

    //sltu结果
    //对于32位无符号数比较，相当于33位有符号数（{1'b0,src1}和{1'b0,src2}）的比较，最高位0为符号位
    //故，可以用33位加法器来比较大小，需要对{1'b0,src2}取反,即需要{1'b0,src1}+{1'b1,~src2}+cin
    //但此处用的为32位加法器，只做了运算:                             src1   +    ~src2   +cin
    //32位加法的结果为{adder_cout,adder_result},则33位加法结果应该为{adder_cout+1'b1,adder_result}
    //对比slt结果注释，知道，此时判断大小属于第二三种情况，即源操作数1符号位为0，源操作数2符号位为0
    //结果的符号位为1，说明小于，即adder_cout+1'b1为2'b01，即adder_cout为0
    assign sltu_result = {31'd0, ~adder_cout};
//-----{加法器}end

//-----{移位器}begin
    // 移位分三步进行，
    // 第一步根据移位量低2位即[1:0]位做第一次移位，
    // 第二步在第一次移位基础上根据移位量[3:2]位做第二次移位，
    // 第三步在第二次移位基础上根据移位量[4]位做第三次移位。
    wire [4:0] shf;
    assign shf = alu_src1[4:0];
    wire [1:0] shf_1_0;
    wire [1:0] shf_3_2;
    assign shf_1_0 = shf[1:0];
    assign shf_3_2 = shf[3:2];

     // 逻辑左移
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
    assign sll_result = shf[4] ? {sll_step2[15:0], 16'd0} : sll_step2;     // 若shf[4]="1",第二次移位结果再移16位

    // 逻辑右移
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
    assign srl_result = shf[4] ? {16'd0, srl_step2[31:16]} : srl_step2;    // 若shf[4]="1",第二次移位结果右移16位,高位补0

    // 算术右移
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
    assign sra_result = shf[4] ? {{16{sra_step2[31]}}, sra_step2[31:16]} : sra_step2;    // 若shf[4]="1",第二次移位结果右移16位,高位补符号位
//-----{移位器}end

    // 选择相应结果输出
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


`timescale 1ns / 1ps
//*************************************************************************
//   > 文件名: adder.v
//   > 描述  ：加法器，直接使用"+"，会自动调用库里的加法器
//   > 作者  : LOONGSON
//   > 日期  : 2016-04-14
//*************************************************************************
module adder(
    input  [31:0] operand1,
    input  [31:0] operand2,
    input         cin,
    output [31:0] result,
    output        cout
    );
    assign {cout,result} = operand1 + operand2 + cin;

endmodule


`timescale 1ns/1ps

// Shared CPU data port and LCD inspection port; same 256-word interface
// and one-cycle registered outputs as the course Block Memory Generator.
module data_ram(
    input clka, input [3:0] wea, input [7:0] addra,
    input [31:0] dina, output reg [31:0] douta,
    input clkb, input [3:0] web, input [7:0] addrb,
    input [31:0] dinb, output reg [31:0] doutb
);
    (* ram_style = "block" *) reg [31:0] words[0:255];
    integer i;
    initial begin
        for (i = 0; i < 256; i = i + 1)
            words[i] = 32'd0;
    end
    genvar lane;
    generate for (lane = 0; lane < 4; lane = lane + 1) begin : byte_lane
        always @(posedge clka) begin
            if (wea[lane]) begin
                words[addra][lane * 8 +: 8] <= dina[lane * 8 +: 8];
                douta[lane * 8 +: 8] <= dina[lane * 8 +: 8];
            end else
                douta[lane * 8 +: 8] <= words[addra][lane * 8 +: 8];
        end
        always @(posedge clkb) begin
            if (web[lane]) begin
                words[addrb][lane * 8 +: 8] <= dinb[lane * 8 +: 8];
                doutb[lane * 8 +: 8] <= dinb[lane * 8 +: 8];
            end else
                doutb[lane * 8 +: 8] <= words[addrb][lane * 8 +: 8];
        end
    end endgenerate
endmodule
