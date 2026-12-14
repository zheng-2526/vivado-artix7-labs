`timescale 1ns/1ps
// Simulation only. Use a 25 MHz source and a selectable LCD probe instead of vendor IP.
module MMCME2_BASE #(parameter CLKIN1_PERIOD=10.0, CLKFBOUT_MULT_F=10.0, CLKOUT0_DIVIDE_F=40.0)
    (input CLKIN1, CLKFBIN, PWRDWN, RST, output CLKFBOUT, CLKOUT0, LOCKED);
    assign CLKFBOUT=CLKIN1;
    assign CLKOUT0=CLKIN1;
    assign LOCKED=1'b1;
endmodule
module BUFG(input I,output O);
    assign O=I;
endmodule
module lcd_module(input clk,resetn,display_valid,input [39:0] display_name,input [31:0] display_value,
    output reg [5:0] display_number=1,output reg input_valid=0,output reg [31:0] input_value=0,
    output lcd_rst,lcd_cs,lcd_rs,lcd_wr,lcd_rd,lcd_bl_ctr,inout [15:0] lcd_data_io,
    inout ct_int,ct_sda,output ct_scl,ct_rstn);
endmodule

module tb_board;
    parameter integer N=10;
    reg clk=0, resetn=0, key_n=0, auto_run=0, cycle_mode=0;
    always #20 clk=~clk;
    multi_cycle_cpu_display #(.DEBOUNCE_CYCLES(N)) dut(
        .clk(clk),.resetn(resetn),.btn_clk(key_n),.sw_auto(auto_run),.sw_cycle(cycle_mode));
    task hold;
        input level; input integer cycles;
        begin key_n=level; repeat(cycles) @(negedge clk); end
    endtask
    task show;
        input [5:0] slot; input [39:0] label; input [31:0] expected;
        begin
            dut.u_lcd.display_number=slot;
            repeat(2) @(negedge clk);
            if (dut.display_valid!==1 || dut.display_name!==label || dut.display_value!==expected)
                $fatal(1,"LCD slot %d got %s=%h; expected %s=%h",slot,dut.display_name,dut.display_value,label,expected);
        end
    endtask
    task click;
        integer old_steps;
        begin
            old_steps=dut.count;
            hold(0,N-1); hold(1,4); hold(0,2*N);
            hold(1,N-1); hold(0,4);
            if (dut.count!==old_steps) $fatal(1,"step while held/bouncing");
            hold(1,N+15);
            if (!cycle_mode && dut.count!==old_steps+1) $fatal(1,"wrong step count");
        end
    endtask
    task enter;
        input [31:0] value;
        begin
            dut.u_lcd.input_value=value;
            dut.u_lcd.input_valid=1;
            repeat(8) @(negedge clk);
            dut.u_lcd.input_valid=0;
            repeat(N+7) @(negedge clk);
        end
    endtask
    task finish_run;
        input [31:0] expected;
        integer t;
        begin
            t=0;
            while (dut.done!==1 && t<200000) begin @(negedge clk); t=t+1; end
            if(dut.root!==expected || dut.done!==1 || dut.pc!==32'h50) $fatal(1,"auto run failed");
            show(3," DONE",1); show(4,"   PC",32'h50); show(5," INST",32'h08000014);
            show(21,"REG08",expected);
        end
    endtask
    initial begin
        hold(0,10); resetn=1; hold(0,N+10); hold(1,N+10);
        hold(0,N-1); hold(1,N+10);
        show(1,"N_DEC",32'h31); show(4,"   PC",0); show(5," INST",32'h2409001f);
        show(6,"STATE",1); show(10," MODE",0); show(12,"COUNT",0);
        click();
        show(22,"REG09",31); show(4,"   PC",4);
        if ($test$plusargs("key_only")) begin
            $display("PASS: one SW_STEP1 release at %d stable samples",N); $finish;
        end
        click(); click();
        show(21,"REG08",3); show(5," INST",32'h01080019); show(7,"   HI",0);
        click(); show(8,"   LO",9); show(23,"REG10",0); show(5," INST",32'h00005012);
        click(); show(23,"REG10",9);
        repeat(29) click();
        finish_run(5); show(2,"R_DEC",5); show(8,"   LO",36); show(23,"REG10",36); show(12,"COUNT",34);
        hold(0,N+4); hold(1,N+10); show(12,"COUNT",34);
        enter(32'h64);
        show(1,"N_DEC",32'h64); show(9,"FIRST",32'h24090040);
        show(22,"REG09",0); show(21,"REG08",0); show(23,"REG10",0); show(8,"   LO",0);
        cycle_mode=1; hold(1,5); show(10," MODE",2);
        click(); show(6,"STATE",2); show(12,"COUNT",0);
        click(); show(6,"STATE",3); click(); show(6,"STATE",4); click(); show(6,"STATE",5);
        click(); show(6,"STATE",1); show(12,"COUNT",1); show(22,"REG09",64);
        auto_run=1; finish_run(8); show(10," MODE",1); show(12,"COUNT",6);
        enter(32'h24090064); finish_run(10);
        show(1,"N_DEC",32'h100); show(2,"R_DEC",32'h10); show(9,"FIRST",32'h24090064);
        enter(32'h32768); show(11,"  ERR",1); show(9,"FIRST",32'h24090064);
        enter(32'h24098000); show(11,"  ERR",1); show(9,"FIRST",32'h24090064);
        enter(32'hff); show(11,"  ERR",1); show(9,"FIRST",32'h24090064);
        enter(32'h0); finish_run(0); show(11,"  ERR",0); show(1,"N_DEC",0);
        enter(32'h32767); finish_run(181);
        show(1,"N_DEC",32'h32767); show(2,"R_DEC",32'h181); show(22,"REG09",32767);
        auto_run=0; cycle_mode=0; resetn=0; hold(1,6); resetn=1; hold(1,N+10);
        show(1,"N_DEC",32'h31); show(2,"R_DEC",0); show(3," DONE",0); show(12,"COUNT",0);
        click(); click(); click(); click(); click(); auto_run=1; finish_run(5);
        $display("PASS: board controls, debounce, all 34 steps, auto, pause, microsteps, LCD, input/clear/reject");
        $finish;
    end
endmodule
