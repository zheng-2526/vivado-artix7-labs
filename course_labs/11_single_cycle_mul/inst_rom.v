`timescale 1ns / 1ps

// 异步指令 ROM，按课程通知中的机器码运行 6! 与负数测试。
// addr 是字地址，CPU 把字节地址 PC 除以 4 后接入。
module inst_rom(
    input      [4:0] addr,
    input            negative_test,
    output reg [31:0] inst
);
    always @* begin
        case (addr)
            5'd0: inst = 32'h240B0006; // 00: addiu $t3, $zero, 6
            5'd1: inst = 32'h24080001; // 04: addiu $t0, $zero, 1
            5'd2: inst = 32'h240A0001; // 08: addiu $t2, $zero, 1
            5'd3: inst = 32'h114B0003; // 0C: beq   $t2, $t3, ending
            5'd4: inst = 32'h254A0001; // 10: addiu $t2, $t2, 1
            5'd5: inst = 32'h71484002; // 14: mul   $t0, $t2, $t0
            5'd6: inst = 32'h08000003; // 18: j     loop (0C)
            // 1C: 阶乘模式在此自循环。负数模式先执行 addiu $t1, $zero, -1。
            5'd7: inst = negative_test ? 32'h2409FFFF : 32'h08000007;
            5'd8: inst = negative_test ? 32'h71284802 : 32'd0; // 20: mul $t1, $t1, $t0
            5'd9: inst = negative_test ? 32'h08000009 : 32'd0; // 24: j ending1
            default: inst = 32'd0;
        endcase
    end
endmodule
