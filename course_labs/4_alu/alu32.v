`timescale 1ns/1ps

// 32 位 ALU 核心。板级顶层把触摸屏控制字译码成 4 位 ALUOp。
module alu32 (
    input  wire [31:0] A,
    input  wire [31:0] B,
    input  wire [3:0]  ALUOp,
    input  wire        Cin,
    output reg  [31:0] Result,
    output reg         C,
    output wire        Z
);
    localparam [3:0] OP_ADD  = 4'd0;
    localparam [3:0] OP_SUB  = 4'd1;
    localparam [3:0] OP_SLT  = 4'd2;
    localparam [3:0] OP_SLTU = 4'd3;
    localparam [3:0] OP_AND  = 4'd4;
    localparam [3:0] OP_OR   = 4'd5;
    localparam [3:0] OP_NOR  = 4'd6;
    localparam [3:0] OP_XOR  = 4'd7;
    localparam [3:0] OP_SLL  = 4'd8;
    localparam [3:0] OP_SRL  = 4'd9;
    localparam [3:0] OP_SRA  = 4'd10;
    localparam [3:0] OP_LUI  = 4'd11;
    localparam [3:0] OP_ROR  = 4'd12;

    wire [31:0] add_result;
    wire [31:0] sub_result;
    wire        add_carry;
    wire        sub_no_borrow;
    wire        unused_add_zero;
    wire        unused_sub_zero;

    // 两个实例使用同一种加法器模块，分别计算加法和减法。
    adder32_plus u_add (
        .A(A), .B(B), .Cin(Cin), .S(add_result), .C(add_carry), .Z(unused_add_zero)
    );
    // B 逐位取反并把 Cin 接成 1，即 A + (~B) + 1。
    // 对无符号减法，最高位进位为 1 表示没有借位。
    adder32_plus u_sub (
        .A(A), .B(~B), .Cin(1'b1), .S(sub_result), .C(sub_no_borrow), .Z(unused_sub_zero)
    );

    // 组合逻辑：由 ALUOp 选择结果，C 在加法和减法以外默认为 0。
    always @* begin
        Result = 32'b0;
        C = 1'b0;
        case (ALUOp)
            OP_ADD: begin Result = add_result; C = add_carry; end
            OP_SUB: begin Result = sub_result; C = sub_no_borrow; end
            // 比较结果只有 1 位，把高 31 位补零后输出。
            // $signed 按补码解释操作数，普通 < 则按无符号数比较。
            OP_SLT: begin Result = {31'b0, ($signed(A) < $signed(B))}; end
            OP_SLTU: begin Result = {31'b0, (A < B)}; end
            // 按位运算：A、B 对应的 32 对比特分别计算。
            OP_AND: begin Result = A & B; end
            OP_OR:  begin Result = A | B; end
            OP_NOR: begin Result = ~(A | B); end
            OP_XOR: begin Result = A ^ B; end
            // B 是移位数据，A 的低 5 位给出 0 到 31 的移位量。
            // 逻辑移位补零，$signed(B) >>> 用 B 的符号位补高位。
            OP_SLL: begin Result = B << A[4:0]; end
            OP_SRL: begin Result = B >> A[4:0]; end
            OP_SRA: begin Result = $signed(B) >>> A[4:0]; end
            // LUI：B 的低 16 位放到结果高 16 位，结果低 16 位补零。
            OP_LUI: begin Result = {B[15:0], 16'b0}; end
            // ROR：拼接两份 B，右移后赋给 32 位 Result，只保留低 32 位。
            // 左边那份 B 的低位会移入结果高位，实现循环回绕。
            OP_ROR: begin Result = {B, B} >> A[4:0]; end
            default: begin Result = 32'b0; C = 1'b0; end
        endcase
    end

    assign Z = ~|Result;  // 统一根据最终选中的结果产生零标志。
endmodule
