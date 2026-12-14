`timescale 1ns / 1ps
// 独立板级仿真。只编译本目录的 tb_step1.v 和实验 11 顶层目录的 *.v。
// 用 25 MHz 时钟和下列模型替代板级时钟、门控缓冲器及 LCD 检查点。
module board_lcd_clock(input clk, resetn, output lab_clk, lab_resetn, raw_lcd_clk);
    assign lab_clk = clk;
    assign raw_lcd_clk = clk;
    // 与板上的 board_lcd_clock 一致，在上升沿同步释放复位。
    reg [2:0] rst_pipe = 0;
    always @(posedge clk or negedge resetn)
        if (!resetn) rst_pipe <= 0;
        else rst_pipe <= {rst_pipe[1:0], 1'b1};
    assign lab_resetn = rst_pipe[2];
endmodule

module BUFGCE(input I, CE, output O);
    reg enabled = 0;
    always @(negedge I) enabled <= CE;
    assign O = I & enabled;
endmodule

module lcd_module(
    input clk, resetn, display_valid, input [39:0] display_name,
    input [31:0] display_value, output [5:0] display_number,
    output input_valid, output [31:0] input_value,
    output lcd_rst, lcd_cs, lcd_rs, lcd_wr, lcd_rd, lcd_bl_ctr,
    inout [15:0] lcd_data_io, inout ct_int, ct_sda, output ct_scl, ct_rstn
);
    assign input_valid = 0;
    assign input_value = 0;
    assign display_number = 6'd13;  // REG08
endmodule

module tb_step1;
    parameter integer N = 10; // 缩短消抖窗口，加速完整程序仿真
    reg clk = 0, resetn = 0, btn = 0, mode = 0;
    always #20 clk = ~clk;
    single_cycle_cpu_display #(.DEBOUNCE_CYCLES(N)) dut (
        .clk(clk), .resetn(resetn), .btn_clk(btn), .sw_neg(mode)
    );
    integer steps = 0;
    integer i;
    always @(posedge dut.cpu_clk)
        if (dut.lab_resetn) steps = steps + 1;
        else steps = 0;

    task hold_key;
        input level;
        input integer cycles;
        begin
            btn = level;
            repeat (cycles) @(negedge clk);
        end
    endtask

    task expect_steps;
        input integer count;
        begin
            if (steps !== count)
                $fatal(1, "Expected %0d steps, got %0d at PC=%h", count, steps, dut.cpu_pc);
        end
    endtask

    task click;
        input integer before_click;
        begin
            hold_key(0, N-1); hold_key(1, 3);  // 按下抖动
            hold_key(0, N*3);                 // 长按
            hold_key(1, N-1); hold_key(0, 4);  // 松开抖动
            expect_steps(before_click);
            hold_key(1, N+6);
            expect_steps(before_click+1);
        end
    endtask

    initial begin
        hold_key(0, 8);
        resetn = 1;
        hold_key(0, N+4); hold_key(1, N+4);  // 复位时按住，之后松开
        hold_key(0, N-1); hold_key(1, N+4);  // 短于门限的按下应被忽略
        expect_steps(0);
        if (dut.cpu_pc !== 0) $fatal(1, "Unexpected step at reset");
        click(0);
        if (dut.cpu_pc !== 4) $fatal(1, "First PC should be 04");
        hold_key(0, N+4);
        resetn = 0; hold_key(0, 8);         // 按下后、松开前复位，取消本次操作
        resetn = 1; hold_key(1, N+5);
        expect_steps(0);
        if ($test$plusargs("key_only")) begin
            $display("PASS: SW_STEP1 at %0d cycles, short pulses ignored, first PC=04, reset PC=00", N);
            $finish;
        end
        for (i=0; i<24; i=i+1) begin
            click(i);
            if (i==4 && (dut.cpu_pc !== 'h14 || dut.cpu_inst !== 32'h71484002))
                $fatal(1, "Missing MUL at step 5");
            if (i==5 && dut.display_value !== 2) $fatal(1, "First product wrong");
        end
        if (dut.cpu_pc !== 'h1c || dut.cpu_done !== 1 || dut.display_value !== 720)
            $fatal(1, "Factorial mode failed");
        mode = 1; resetn = 0; hold_key(1, 8);
        resetn = 1; hold_key(1, N+5);
        for (i=0; i<26; i=i+1) click(i);
        if (dut.cpu_pc !== 'h24 || dut.cpu_done !== 1 ||
            dut.display_value !== 720 || dut.cpu.rf_module.rf[9] !== 32'hfffffd30)
            $fatal(1, "Negative mode failed");
        $display("PASS: SW_STEP1 bounce, hold, reset, one step per release, 24/26 steps");
        $finish;
    end
endmodule
