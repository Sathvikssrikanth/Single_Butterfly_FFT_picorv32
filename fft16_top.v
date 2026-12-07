`timescale 1ns / 1ps

module fft16_top #(
    parameter DW = 16   // data width (Q1.15)
)(
    input wire clk,
    input wire rst_n,

    input wire [DW*16-1:0] din_re,  //16 Inputs in order 1-16
    input wire [DW*16-1:0] din_im,

    output reg  [DW*16-1:0] dout_re,  //16 outputs in order 1-16
    output reg  [DW*16-1:0] dout_im,

    input wire start,           // pulse high to begin FFT
    output reg done             // pulses high for one cycle when FFT is complete
);


    localparam CORDIC_LAT  = 17;              // CORDIC unit time
    localparam BFLY_CYCLES = CORDIC_LAT + 4;  // 21 cycles per butterfly (Cordic + 4 FSM)
    localparam TOTAL_BFLY  = 32;              // 4 stages x 8 butterflies

    localparam [1:0] IDLE   = 2'd0,
                     LOAD   = 2'd1,
                     EXEC   = 2'd2,
                     FINISH = 2'd3;

    reg [1:0] state;
    integer i;

    // RAM initialized: 16 words of (re, im)
    reg signed [DW-1:0] ram_re [0:15];
    reg signed [DW-1:0] ram_im [0:15];


    //  Determines what inputs (a,b) has to go into each butterfly (Currently just indexes - no shuffling)
    // Input shuffling required for DITFFT is done later using bit reversing - 0,8,4,12,2....etc 
    //  Stage 0 : (0,1),(2,3),(4,5),(6,7),(8,9),(10,11),(12,13),(14,15)
    //  Stage 1 : (0,2),(1,3),(4,6),(5,7),(8,10),(9,11),(12,14),(13,15)
    //  Stage 2 : (0,4),(1,5),(2,6),(3,7),(8,12),(9,13),(10,14),(11,15)
    //  Stage 3 : (0,8),(1,9),(2,10),(3,11),(4,12),(5,13),(6,14),(7,15)

    function [3:0] a_input;    //only a inputs
        input [1:0] stg;
        input [2:0] bffly;
        case ({stg, bffly})
            
            5'd0:  a_input = 4'd0;  // Stage 0
            5'd1:  a_input = 4'd2;
            5'd2:  a_input = 4'd4;
            5'd3:  a_input = 4'd6;
            5'd4:  a_input = 4'd8;
            5'd5:  a_input = 4'd10;
            5'd6:  a_input = 4'd12;
            5'd7:  a_input = 4'd14;
            
            5'd8:  a_input = 4'd0;  // Stage 1
            5'd9:  a_input = 4'd1;
            5'd10: a_input = 4'd4;
            5'd11: a_input = 4'd5;
            5'd12: a_input = 4'd8;
            5'd13: a_input = 4'd9;
            5'd14: a_input = 4'd12;
            5'd15: a_input = 4'd13;
            
            5'd16: a_input = 4'd0;  // Stage 2
            5'd17: a_input = 4'd1;
            5'd18: a_input = 4'd2;
            5'd19: a_input = 4'd3;
            5'd20: a_input = 4'd8;
            5'd21: a_input = 4'd9;
            5'd22: a_input = 4'd10;
            5'd23: a_input = 4'd11;
            
            5'd24: a_input = 4'd0;  // Stage 3
            5'd25: a_input = 4'd1;
            5'd26: a_input = 4'd2;
            5'd27: a_input = 4'd3;
            5'd28: a_input = 4'd4;
            5'd29: a_input = 4'd5;
            5'd30: a_input = 4'd6;
            5'd31: a_input = 4'd7;
            default: a_input = 4'd0;
        endcase
    endfunction

    function [3:0] b_input;         //Only b inputs
        input [1:0] stg;
        input [2:0] bffly;
        case ({stg, bffly})
            
            5'd0: b_input = 4'd1;   // Stage 0
            5'd1: b_input = 4'd3;
            5'd2: b_input = 4'd5;
            5'd3: b_input = 4'd7;
            5'd4: b_input = 4'd9;
            5'd5: b_input = 4'd11;
            5'd6: b_input = 4'd13;
            5'd7: b_input = 4'd15;
            
            5'd8: b_input = 4'd2;   // Stage 1
            5'd9: b_input = 4'd3;
            5'd10: b_input = 4'd6;
            5'd11: b_input = 4'd7;
            5'd12: b_input = 4'd10;
            5'd13: b_input = 4'd11;
            5'd14: b_input = 4'd14;
            5'd15: b_input = 4'd15;
            
            5'd16: b_input = 4'd4;   // Stage 2
            5'd17: b_input = 4'd5;
            5'd18: b_input = 4'd6;
            5'd19: b_input = 4'd7;
            5'd20: b_input = 4'd12;
            5'd21: b_input = 4'd13;
            5'd22: b_input = 4'd14;
            5'd23: b_input = 4'd15;
            
            5'd24: b_input = 4'd8;   // Stage 3
            5'd25: b_input = 4'd9;
            5'd26: b_input = 4'd10;
            5'd27: b_input = 4'd11;
            5'd28: b_input = 4'd12;
            5'd29: b_input = 4'd13;
            5'd30: b_input = 4'd14;
            5'd31: b_input = 4'd15;
            default: b_input = 4'd0;
        endcase
    endfunction

    function signed [15:0] twiddle_input;    //Twiddle (w) inputs
        input [1:0] stg;
        input [2:0] bffly;
        case ({stg, bffly})
            5'd0:  twiddle_input =  16'sd0;   // Stage 0: all trivial (W = 1, angle = 0)
            5'd1:  twiddle_input =  16'sd0;
            5'd2:  twiddle_input =  16'sd0;
            5'd3:  twiddle_input =  16'sd0;
            5'd4:  twiddle_input =  16'sd0;
            5'd5:  twiddle_input =  16'sd0;
            5'd6:  twiddle_input =  16'sd0;
            5'd7:  twiddle_input =  16'sd0;
            
            5'd8:  twiddle_input =  16'sd0;     // Stage 1: alternating 0 and -pi/2
            5'd9:  twiddle_input = -16'sd12868;
            5'd10: twiddle_input =  16'sd0;
            5'd11: twiddle_input = -16'sd12868;
            5'd12: twiddle_input =  16'sd0;
            5'd13: twiddle_input = -16'sd12868;
            5'd14: twiddle_input =  16'sd0;
            5'd15: twiddle_input = -16'sd12868;
            
            5'd16: twiddle_input =  16'sd0;    // Stage 2: 0, -pi/4, -pi/2, -3pi/4 (repeated twice)
            5'd17: twiddle_input = -16'sd6434;
            5'd18: twiddle_input = -16'sd12868;
            5'd19: twiddle_input = -16'sd19302;
            5'd20: twiddle_input =  16'sd0;
            5'd21: twiddle_input = -16'sd6434;
            5'd22: twiddle_input = -16'sd12868;
            5'd23: twiddle_input = -16'sd19302;
            
            5'd24: twiddle_input =  16'sd0;    // Stage 3: 0, -pi/8, -pi/4, -3pi/8, -pi/2, -5pi/8, -3pi/4, -7pi/8
            5'd25: twiddle_input = -16'sd3217;
            5'd26: twiddle_input = -16'sd6434;
            5'd27: twiddle_input = -16'sd9651;
            5'd28: twiddle_input = -16'sd12868;
            5'd29: twiddle_input = -16'sd16085;
            5'd30: twiddle_input = -16'sd19302;
            5'd31: twiddle_input = -16'sd22519;
            default: twiddle_input = 16'sd0;
        endcase
    endfunction


    // The input for DITFFT has to go in order - 0,8,4,12,2,10,6,14,1,9,5,13,3,11,7,15.
    // Bit reversal logic: Bffly1 B input = 0001, reversed = 1000 = 8 (Required)
    function [3:0] bit_reverse;
        input [3:0] x;
        bit_reverse = {x[0], x[1], x[2], x[3]};
    endfunction


    // FSM counters (For execution FSM)
    reg [1:0] stage;    // current FFT stage 0-3
    reg [2:0] bfly;     // butterfly within stage 0-7
    reg [4:0] cycle;    // cycles per butterfly 0-20   
    reg [3:0] wb_a_idx, wb_b_idx;  // Index in the RAM where Writeback happens from a butterfly

    //Generating Indexes for ram
    wire [3:0] a_idx;
    wire [3:0] b_idx;
    wire signed [15:0] twid;

    assign a_idx = a_input(stage, bfly);
    assign b_idx = b_input(stage, bfly);
    assign twid = twiddle_input(stage, bfly);

    //Signals that go into Single Butterfly unit for all instances
    reg                 bfly_valid_in;
    reg signed [DW-1:0] bfly_a_re, bfly_a_im;    // (RAM is read combinationally; register for setup time)   
    reg signed [DW-1:0] bfly_b_re, bfly_b_im;
    reg signed [15:0]   bfly_twiddle;
    wire signed [DW-1:0] p_re, p_im, q_re, q_im;
    wire                 bfly_valid_out;


    fft_butterfly #(
        .DW (DW),
        .PW (16)
    ) u_butterfly (
        .clk    (clk),
        .rst_n  (rst_n),
        .valid_in  (bfly_valid_in),
        .a_re (bfly_a_re),           
        .a_im (bfly_a_im),
        .b_re (bfly_b_re),
        .b_im (bfly_b_im),
        .twiddle (bfly_twiddle),
        .p_re (p_re),
        .p_im (p_im),
        .q_re (q_re),
        .q_im (q_im),
        .valid_out (bfly_valid_out)
    );

    //Single Butterfly inputs driven 
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bfly_a_re <= {DW{1'b0}};
            bfly_a_im <= {DW{1'b0}};
            bfly_b_re <= {DW{1'b0}};
            bfly_b_im <= {DW{1'b0}};
            bfly_twiddle <= 16'sd0;
        end else if (cycle == 5'd0 && state == EXEC) begin
            bfly_a_re <= ram_re[a_idx];    // RAM values for current butterfly pair
            bfly_a_im <= ram_im[a_idx];
            bfly_b_re <= ram_re[b_idx];
            bfly_b_im <= ram_im[b_idx];
            bfly_twiddle <= twid;
        end
    end


    //Execution FSM
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= IDLE;
            stage         <= 2'b0;
            bfly          <= 3'b0;
            cycle         <= 5'b0;
            done          <= 1'b0;
            bfly_valid_in <= 1'b0;
            wb_a_idx      <= 4'b0;
            wb_b_idx      <= 4'b0;
            for (i = 0; i < 16; i = i + 1) begin
                ram_re[i] <= 0;
                ram_im[i] <= 0;
            end
        end 
        else begin
            done <= 1'b0;   
            bfly_valid_in <= 1'b0;

            case (state)
                IDLE: begin
                    if (start) 
                        state <= LOAD;
                end

                LOAD: begin                            //Performs Input shuffling + RAM loading in order
                    for (i = 0; i < 16; i = i + 1) begin
                        ram_re[bit_reverse(i[3:0])] <= $signed(din_re[DW*i +: DW]);
                        ram_im[bit_reverse(i[3:0])] <= $signed(din_im[DW*i +: DW]);
                    end
                    stage <= 2'd0;
                    bfly <= 3'd0;
                    cycle <= 5'd0;
                    state <= EXEC;
                end

                EXEC: begin               //executes all 32 butterflies (4 stages x 8 butterflies)
                    cycle <= cycle + 5'd1;

                    if (cycle == 5'd0) begin     
                        bfly_valid_in <= 1'b1;  //Start the butterfly by driving valid_in
                        wb_a_idx <= a_idx;      //Save the indexes for Writeback
                        wb_b_idx <= b_idx;   
                    end


                    if (cycle == BFLY_CYCLES - 1) begin  //After loading the butterfly, wait for 21 cycles
                        cycle <= 5'd0;
                        if (bfly == 3'd7) begin
                            bfly <= 3'd0;
                            if (stage == 2'd3) begin  //if 4th stage, 8th butterfly, stage done
                                state <= FINISH;
                            end else begin
                                stage <= stage + 2'd1;
                            end
                        end else begin
                            bfly <= bfly + 3'd1;
                        end
                    end
                    
                    // Output of the Butterfly stored back in ram when valid_out comes 
                    if (bfly_valid_out && state == EXEC) begin
                        ram_re[wb_a_idx] <= p_re;   // P = A + W*B 
                        ram_im[wb_a_idx] <= p_im;
                        ram_re[wb_b_idx] <= q_re;   // Q = A - W*B 
                        ram_im[wb_b_idx] <= q_im;
                    end
                end

                FINISH: begin
                    for (i = 0; i < 16; i = i + 1) begin  // Copy RAM outputs into O/p port
                        dout_re[DW*i +: DW] <= ram_re[i];
                        dout_im[DW*i +: DW] <= ram_im[i];
                    end
                    done  <= 1'b1;
                    state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
