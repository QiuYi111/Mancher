module mancher (
    input  wire clk_12m,
    input  wire rst_n,
    output reg  manch_out
);

	parameter DIV_VAL = 100; // <--- 修改这里来改变速度

    reg [31:0] cnt_div; // 加宽一点防止溢出
    wire tick_slow;
    
    always @(posedge clk_12m or negedge rst_n) begin
        if (!rst_n) cnt_div <= 0;
        else begin
            if (cnt_div >= DIV_VAL) cnt_div <= 0;
            else cnt_div <= cnt_div + 1'b1;
        end
    end
    assign tick_slow = (cnt_div == 0);

    // ... (状态定义保持不变) ...
    localparam S_GAP      = 0;
    localparam S_PRE      = 1;
    localparam S_SYNC     = 2;
    localparam S_LOAD_DAT = 3;
    localparam S_SEND     = 4;
    localparam S_NEXT     = 5;

    reg [2:0] state;
    reg [2:0] pattern_idx;
    reg [7:0] shift_reg;
    reg [2:0] bit_cnt;
    reg [1:0] half_cnt;
    reg [23:0] gap_cnt; 

    // *** 新增：用于记录是谁发起的发送请求 ***
    // 0: Preamble, 1: Sync, 2: Data
    reg [1:0] send_source; 

    function [7:0] get_pattern;
        input [2:0] idx;
        begin
            case (idx)
                3'd0: get_pattern = 8'h55;
                3'd1: get_pattern = 8'hAA;
                3'd2: get_pattern = 8'hFF;
                3'd3: get_pattern = 8'h00;
                3'd4: get_pattern = 8'h5A;
                3'd5: get_pattern = 8'hA5;
                3'd6: get_pattern = 8'h96;
                3'd7: get_pattern = 8'h69;
                default: get_pattern = 8'h00;
            endcase
        end
    endfunction

    always @(posedge clk_12m or negedge rst_n) begin
        if (!rst_n) begin
            state       <= S_GAP;
            manch_out   <= 0;
            gap_cnt     <= 0;
            pattern_idx <= 0;
            bit_cnt     <= 0;
            half_cnt    <= 0;
            send_source <= 0; // 复位
        end 
        else if (tick_slow) begin
            // 默认GAP时拉低
            if (state == S_GAP) manch_out <= 0;

            case (state)
                S_GAP: begin
                    manch_out <= 0;
                    // 为了调试方便，建议先将 11700 改小（例如 500），
                    // 确认能看到波形后再改回 11700。
                    if (gap_cnt >= 700) begin 
                        state   <= S_PRE;
                        gap_cnt <= 0;
                    end else begin
                        gap_cnt <= gap_cnt + 1'b1;
                    end
                end

                S_PRE: begin
                    shift_reg   <= 8'hAA;
                    bit_cnt     <= 0;
                    half_cnt    <= 0;
                    send_source <= 0; // 标记：这是 Preamble
                    state       <= S_SEND;
                end
                
                S_SYNC: begin
                    shift_reg   <= 8'hD5;
                    bit_cnt     <= 0;
                    half_cnt    <= 0;
                    send_source <= 1; // 标记：这是 Sync
                    state       <= S_SEND;
                end

                S_LOAD_DAT: begin
                    shift_reg   <= get_pattern(pattern_idx);
                    bit_cnt     <= 0;
                    half_cnt    <= 0;
                    send_source <= 2; // 标记：这是 Data
                    state       <= S_SEND;
                end

                S_SEND: begin
                    // 曼彻斯特输出逻辑不变
                    if (half_cnt < 2) 
                        manch_out <= shift_reg[7 - bit_cnt];
                    else              
                        manch_out <= ~shift_reg[7 - bit_cnt];

                    if (half_cnt == 3) begin
                        half_cnt <= 0;
                        if (bit_cnt == 7) begin
                            // *** 修复点：根据 send_source 判断跳转，而不是 shift_reg ***
                            case (send_source)
                                0: state <= S_SYNC;     // Pre 发完去 Sync
                                1: state <= S_LOAD_DAT; // Sync 发完去 Load Data
                                2: state <= S_NEXT;     // Data 发完去 Next
                                default: state <= S_GAP;
                            endcase
                        end else begin
                            bit_cnt <= bit_cnt + 1'b1;
                        end
                    end else begin
                        half_cnt <= half_cnt + 1'b1;
                    end
                end

                S_NEXT: begin
                    if (pattern_idx == 7) begin
                        pattern_idx <= 0;
                        state       <= S_GAP;
                    end else begin
                        pattern_idx <= pattern_idx + 1'b1;
                        state       <= S_LOAD_DAT;
                    end
                end
            endcase
        end
    end

endmodule