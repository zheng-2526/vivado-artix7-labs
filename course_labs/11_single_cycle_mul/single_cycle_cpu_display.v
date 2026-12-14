`timescale 1ns / 1ps
//*************************************************************************
//   > 文件名: single_cycle_cpu_display.v
//   > 描述  ：单周期CPU显示模块，调用FPGA板上的IO接口和触摸屏
//   > 作者  : LOONGSON
//   > 日期  : 2016-04-14
//*************************************************************************
module single_cycle_cpu_display #(
    parameter integer DEBOUNCE_CYCLES = 500000  // 25 MHz 下为 20 ms
)(
    //时钟与复位信号
    input clk,
    input resetn,    //后缀"n"代表低电平有效

    // SW_STEP1 低电平有效。按下再松开，执行一条指令。
    input btn_clk,
    input sw_neg,    // SW18，复位时选择是否在 6! 后运行负数测试

    //触摸屏相关接口，不需要更改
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
    wire lab_clk, lab_resetn, raw_lcd_clk;
    board_lcd_clock board_clock (
        .clk(clk), .resetn(resetn),
        .lab_clk(lab_clk), .lab_resetn(lab_resetn), .raw_lcd_clk(raw_lcd_clk)
    );

    (* ASYNC_REG = "TRUE" *) reg [1:0] neg_switch_sync = 2'b00;
    reg negative_test = 1'b0;
    always @(posedge lab_clk) begin
        neg_switch_sync <= {neg_switch_sync[0], sw_neg};
        // 复位期间采样拨码开关，运行期间保持当前程序。
        if (!lab_resetn)
            negative_test <= neg_switch_sync[1];
    end

//-----{单步按键同步和消抖}begin
    // 将异步按键信号同步到 25 MHz 时钟域，只使用第二级的输出。
    (* ASYNC_REG = "TRUE" *) reg [1:0] step_sync = 2'b00;
    always @(posedge lab_clk)
        step_sync <= {step_sync[0], btn_clk};

    // 复位后先等按键稳定松开，避免复位时按住按键导致误走第一步。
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

    // CPU 使用同步复位，复位期间也需要时钟。
    wire cpu_clk;
    wire clk_en = !lab_resetn || step_pulse;
    BUFGCE cpu_clk_cg(.I(raw_lcd_clk),.CE(clk_en),.O(cpu_clk));
//-----{单步按键同步和消抖}end

//-----{调用单周期CPU模块}begin

    //用于在FPGA板上显示结果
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
//-----{调用单周期CPU模块}end

//---------------------{调用触摸屏模块}begin--------------------//
//-----{实例化触摸屏}begin
//此小节不需要更改
    reg         display_valid;
    reg  [39:0] display_name;
    reg  [31:0] display_value;
    wire [5 :0] display_number;
    wire        input_valid;
    wire [31:0] input_value;

    lcd_module u_lcd(
        .clk            (lab_clk           ),   // 25 MHz
        .resetn         (lab_resetn        ),

        //调用触摸屏的接口
        .display_valid  (display_valid ),
        .display_name   (display_name  ),
        .display_value  (display_value ),
        .display_number (display_number),
        .input_valid    (input_valid   ),
        .input_value    (input_value   ),

        //lcd触摸屏相关接口，不需要更改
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
//-----{实例化触摸屏}end

//-----{从触摸屏获取输入}begin
//根据实际需要输入的数修改此小节，
//建议对每一个数的输入，编写单独一个always块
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
    assign rf_addr = display_number-6'd5;
    // 寄存器编号按十进制显示，如 $t2 为 REG10、$t3 为 REG11。
    wire [7:0] reg_tens = 8'd48 + (rf_addr / 5'd10);
    wire [7:0] reg_ones = 8'd48 + (rf_addr % 5'd10);
//-----{从触摸屏获取输入}end

//-----{输出到触摸屏显示}begin
//根据需要显示的数修改此小节，
//触摸屏上共有44块显示区域，可显示44组32位数据
//44块显示区域从1开始编号，编号为1~44，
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
//-----{输出到触摸屏显示}end
//----------------------{调用触摸屏模块}end---------------------//
endmodule
