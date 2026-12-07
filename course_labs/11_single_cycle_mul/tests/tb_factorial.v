`timescale 1ns / 1ps

// 用课程通知的机器码检查取指、分支、乘法写回与结束位置。
module tb_factorial;
    reg clk = 1'b0;
    reg resetn = 1'b0;
    reg negative_test = 1'b0;
    reg [4:0] rf_addr = 5'd0;
    wire [31:0] rf_data;
    wire [31:0] cpu_pc, cpu_inst;
    wire cpu_done;
    integer n, factorial, steps;

    single_cycle_cpu dut (
        .clk(clk), .resetn(resetn), .negative_test(negative_test),
        .rf_addr(rf_addr), .mem_addr(32'd0), .rf_data(rf_data), .mem_data(),
        .cpu_pc(cpu_pc), .cpu_inst(cpu_inst), .cpu_done(cpu_done)
    );

    task tick;
        begin
            #5 clk = 1'b1;
            #5 clk = 1'b0;
        end
    endtask

    task execute;
        input [31:0] pc;
        input [31:0] inst;
        begin
            if (cpu_pc !== pc || cpu_inst !== inst)
                $fatal(1, "step %0d got PC=%h INST=%h, expected PC=%h INST=%h",
                       steps + 1, cpu_pc, cpu_inst, pc, inst);
            tick();
            steps = steps + 1;
        end
    endtask

    task check_reg;
        input [4:0] address;
        input [31:0] value;
        begin
            rf_addr = address;
            #1;
            if (rf_data !== value)
                $fatal(1, "REG%0d=%h, expected %h", address, rf_data, value);
        end
    endtask

    task run_program;
        input mode;
        begin
            resetn = 1'b0;
            negative_test = mode;
            tick();
            resetn = 1'b1;
            #1;
            steps = 0;
            execute(32'h00, 32'h240B0006);
            execute(32'h04, 32'h24080001);
            execute(32'h08, 32'h240A0001);
            check_reg(5'd8, 32'd1);
            check_reg(5'd10, 32'd1);
            check_reg(5'd11, 32'd6);
            factorial = 1;
            for (n = 2; n <= 6; n = n + 1) begin
                execute(32'h0C, 32'h114B0003);
                execute(32'h10, 32'h254A0001);
                check_reg(5'd10, n);
                execute(32'h14, 32'h71484002);
                factorial = factorial * n;
                check_reg(5'd8, factorial);
                execute(32'h18, 32'h08000003);
            end
            execute(32'h0C, 32'h114B0003);
            check_reg(5'd8, 32'h000002D0);
            check_reg(5'd10, 32'd6);

            if (mode) begin
                if (cpu_done !== 1'b0)
                    $fatal(1, "Negative test stopped at the factorial branch");
                execute(32'h1C, 32'h2409FFFF);
                check_reg(5'd9, 32'hFFFFFFFF);
                execute(32'h20, 32'h71284802);
                check_reg(5'd9, 32'hFFFFFD30);
                if (cpu_done !== 1'b1 || steps != 26)
                    $fatal(1, "Negative mode should finish in 26 steps");
                execute(32'h24, 32'h08000009);
                if (cpu_pc !== 32'h24)
                    $fatal(1, "Negative test did not stay in its ending loop");
            end else begin
                if (cpu_done !== 1'b1 || steps != 24)
                    $fatal(1, "Factorial mode should finish in 24 steps");
                execute(32'h1C, 32'h08000007);
                if (cpu_pc !== 32'h1C)
                    $fatal(1, "Factorial did not stay in its ending loop");
            end
            check_reg(5'd8, 32'h000002D0);
        end
    endtask

    initial begin
        run_program(1'b0);
        run_program(1'b1);
        $display("PASS: factorial 6! = 000002D0, signed MUL -720 = FFFFFD30");
        $finish;
    end
endmodule
