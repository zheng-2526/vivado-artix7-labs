`timescale 1ns/1ps
// Run from this lab: iverilog -g2012 -s tb_sqrt -o sqrt.out multi_cycle_sqrt.v tests/tb_sqrt.v
module tb_sqrt;
    reg clk=0, resetn=0, ce=1, use_input=0;
    reg [14:0] n=0;
    reg [4:0] addr=10;
    wire [31:0] rf,first,inst,pc,hi,lo,root,count;
    wire [2:0] state;
    wire done,retire;
    multi_cycle_cpu dut(.clk(clk),.resetn(resetn),.ce(ce),.use_input(use_input),.input_n(n),
        .rf_addr(addr),.rf_data(rf),.first(first),.inst(inst),.pc(pc),.state(state),
        .hi(hi),.lo(lo),.root(root),.count(count),.done(done),.retire(retire));
    always #5 clk=~clk;
    integer i,cycles,cases=0;
    reg [31:0] old_pc,old_inst,old_count;
    reg [63:0] prod;
    task restart;
        begin
            resetn=0;
            repeat(2) @(negedge clk);
            if (pc!==0 || state!==1 || count!==0 || root!==0 || hi!==0 || lo!==0 ||
                dut.rf[9]!==0 || dut.rf[10]!==0 || dut.rf[14]!==0) $fatal(1,"stale data after reset");
            resetn=1;
            #1;
        end
    endtask
    task run_case;
        input integer number;
        input use_override;
        begin
            n=number;
            use_input=use_override;
            restart();
            if (first!==(32'h24090000+number) || inst!==first) $fatal(1,"bad first instruction");
            cycles=0;
            while (!done && cycles<200000) begin
                old_pc=pc; old_inst=inst; old_count=count;
                if (inst===32'h01080019) prod={32'd0,root}*root;
                @(negedge clk);
                cycles=cycles+1;
                if(count!=old_count) begin
                    if(old_inst==32'h01080019 && {hi,lo}!==prod)
                        $fatal(1,"bad MULTU result at %h",old_pc);
                    if(old_inst==32'h00005012 && rf!==lo)
                        $fatal(1,"bad MFLO result at %h",old_pc);
                    if(!use_override) $display("step=%0d clocks=%0d PC=%h inst=%h next=%h p=%0d LO=%0d t2=%0d",
                                                count,cycles,old_pc,old_inst,pc,root,lo,rf);
                end
            end
            if (done!==1 || pc!==32'h50 || inst!==32'h08000014 || dut.rf[9]!==number ||
                root>181 || (root*root>number) || ((root+1)*(root+1)<=number) ||
                (^root)===1'bx || hi!==0 || lo!==rf)
                $fatal(1,"failed N=%0d pc=%h inst=%h root=%h t2=%h",number,pc,inst,root,rf);
            if(number==31 && (root!==5 || rf!==36 || count!==34)) $fatal(1,"trace for 31");
            old_count=count;
            repeat(7) @(negedge clk);
            if(!done || pc!==32'h50 || count!==old_count) $fatal(1,"failed to hold");
            if(!use_override || number==64 || number==100 || number==32767)
                $display("N=%0d root=%0d last square=%0d instructions=%0d cycles=%0d",number,root,rf,count,cycles);
            cases=cases+1;
        end
    endtask
    initial begin
        run_case(31,0);
        for(i=0;i<=128;i=i+1) run_case(i,1);
        run_case(169,1); run_case(256,1); run_case(400,1); run_case(999,1);
        run_case(1024,1); run_case(32760,1); run_case(32761,1); run_case(32767,1);

        // Force a different ROM in simulation only: $16=-1, $17=2, multu $16,$17, mflo $18.
        // Unsigned multiplication must produce HI=1, LO=FFFFFFFE. $t0 and $t2 are not special.
        use_input=0;
        dut.rom.words[0]=32'h2410ffff; dut.rom.words[1]=32'h24110002;
        dut.rom.words[2]=32'h02110019; dut.rom.words[3]=32'h00009012;
        dut.rom.words[4]=32'h08000004;
        restart();
        repeat(30) @(negedge clk);
        if (done!==1 || count!==4 || {hi,lo}!==64'h00000001fffffffe ||
            dut.rf[18]!==32'hfffffffe || dut.rf[16]!==32'hffffffff || dut.rf[17]!==2 ||
            root!==0 || dut.rf[10]!==0) $fatal(1,"unsigned operands and MFLO rd");
        $display("PASS %0d square roots, full unsigned multiply and arbitrary MFLO rd", cases);
        $finish;
    end
endmodule
