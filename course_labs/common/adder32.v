`timescale 1ns/1ps

// 实现一：让综合工具从 Verilog 的加法表达式生成电路。
// S 是低 32 位的和，C 是最高位进位，Z 表示结果全为 0，V 表示有符号溢出。
module adder32_plus (
    input  wire [31:0] A,
    input  wire [31:0] B,
    input  wire        Cin,
    output wire [31:0] S,
    output wire        C,
    output wire        Z,
    output wire        V
);
    wire [32:0] full_sum;
    // 先把 A、B 扩成 33 位，给最高位进位留出一位。
    assign full_sum = {1'b0, A} + {1'b0, B} + Cin;
    assign {C, S} = full_sum;
    assign Z = ~|S;
    // 以有符号补码解释时，两个操作数同号且结果变号，V 置 1。
    assign V = (A[31] == B[31]) && (S[31] != A[31]);
endmodule

// 实现二：把 32 级一位全加器串起来，和与进位都用门逻辑计算。
module adder32_ripple (
    input  wire [31:0] A,
    input  wire [31:0] B,
    input  wire        Cin,
    output wire [31:0] S,
    output wire        C,
    output wire        Z,
    output wire        V
);
    wire [31:0] propagate;
    wire [31:0] generate_carry;
    // carry[i] 是第 i 位的输入进位，carry[i+1] 是它的输出进位。
    wire [32:0] carry;

    assign carry[0] = Cin;
    assign C = carry[32];
    // carry[31] 进入符号位，carry[32] 从符号位出来；不同表示有符号溢出。
    assign V = carry[31] ^ carry[32];
    // ~|S 是归约或非：只有 S 的所有位都为 0，Z 才为 1。
    assign Z = ~|S;

    // generate 在综合时展开 32 份全加器。循环里的 + 1 用来推进索引。
    genvar bit_index;
    generate
        for (bit_index = 0; bit_index < 32; bit_index = bit_index + 1) begin : gen_ripple
            // 恰有一个操作数位为 1 时传递输入进位，两位都为 1 时产生进位。
            assign propagate[bit_index] = A[bit_index] ^ B[bit_index];
            assign generate_carry[bit_index] = A[bit_index] & B[bit_index];
            // 这一位的和，以及送往下一位的进位。
            assign S[bit_index] = propagate[bit_index] ^ carry[bit_index];
            assign carry[bit_index + 1] = generate_carry[bit_index]
                                         | (propagate[bit_index] & carry[bit_index]);
        end
    endgenerate
endmodule
