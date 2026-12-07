`timescale 1ns / 1ps

module fft_butterfly #(                         //Single Butterfly Unit
    parameter DW = 16,   // data width (Q1.15)
    parameter PW = 16    // phase width (Q3.13)
)(
    input wire clk,
    input wire rst_n,

    input wire signed [DW-1:0] a_re,   // Upper butterfly input  A = (a_re, a_im)
    input wire signed [DW-1:0] a_im,
    input wire signed [DW-1:0] b_re,  // Lower butterfly input  B = (b_re, b_im)
    input wire signed [DW-1:0] b_im,
    input wire valid_in,

    input wire signed [PW-1:0] twiddle,

    output reg signed [DW-1:0] p_re,   // Butterfly outputs P = A + W*B
    output reg signed [DW-1:0] p_im,
    output reg signed [DW-1:0] q_re,   // Q = A - W*B
    output reg signed [DW-1:0] q_im,
    output reg valid_out
);

    localparam CORDIC_DELAY = 17; //Delay taken by Cordic unit to give B*twiddle
    
    reg valid_delay [0:CORDIC_DELAY-1];                 //Input a,b,valid after delay
    reg signed [DW-1:0] a_re_delay [0:CORDIC_DELAY-1];
    reg signed [DW-1:0] a_im_delay [0:CORDIC_DELAY-1];
    
    //DELAY UNIT
    integer k;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (k = 0; k < CORDIC_DELAY; k = k + 1) begin
                a_re_delay[k] <= {DW{1'b0}};
                a_im_delay[k] <= {DW{1'b0}};
                valid_delay[k] <= 1'b0;
            end
        end else begin
            a_re_delay[0] <= a_re;   //Initially assigned with input a, b
            a_im_delay[0] <= a_im;
            valid_delay[0] <= valid_in;

            for (k = 1; k < CORDIC_DELAY; k = k + 1) begin   //a,b delayed for 17 cycles
                a_re_delay[k] <= a_re_delay[k-1];
                a_im_delay[k] <= a_im_delay[k-1];
                valid_delay[k] <= valid_delay[k-1];
            end
        end
    end


    // GAIN SCALING: In our Cordic unit, COS component is not considered
    // It is pre-multiplied here with constant COS (16 precision) and sent into cordic engine 

    wire signed [DW-1:0] b_re_scaled;
    wire signed [DW-1:0] b_im_scaled;
    wire signed [2*DW-1:0] b_re_tmp;  //Taking 32 bits since it will store multiply output
    wire signed [2*DW-1:0] b_im_tmp;

    assign b_re_tmp  = $signed(b_re) * $signed(16'sh4DBA);   //Multiply with 0.6073 (COS component)
    assign b_im_tmp  = $signed(b_im) * $signed(16'sh4DBA);   //0.6073 in Q1.15 = round(0.6073 * 32768) = 19898 = 16'h4DBA
    assign b_re_scaled = b_re_tmp[2*DW-2 : DW-1];           //[30:15] of the multiplier o/p [31 = sign bit]
    assign b_im_scaled = b_im_tmp[2*DW-2 : DW-1];


    //TWIDDLE Multiplication
    wire signed [DW-1:0] wb_re;
    wire signed [DW-1:0] wb_im;  // Output: W*B from cordic
    wire cordic_valid;

    //Takes the value of B input and multiplies it with twiddle factor and gives
    cordic_engine #(
        .DW   (DW),
        .PW   (PW),
        .ITER (16)
    ) u_cordic (
        .clk       (clk),
        .rst_n     (rst_n),
        .valid_in  (valid_in),
        .xi        (b_re_scaled),   // Gain scaled inputs
        .yi        (b_im_scaled),   
        .phase_in  (twiddle),
        .xo        (wb_re),        
        .yo        (wb_im),
        .valid_out (cordic_valid)
    );


    //Butterfly Estimation
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_out <= 1'b0;
            p_re <= {DW{1'b0}};
            p_im <= {DW{1'b0}};
            q_re <= {DW{1'b0}};
            q_im <= {DW{1'b0}};
        end else begin
            valid_out <= cordic_valid;
            if (cordic_valid) begin
                p_re <= a_re_delay[CORDIC_DELAY-1] + wb_re;  // P = Delayed A + W*B from Cordic
                p_im <= a_im_delay[CORDIC_DELAY-1] + wb_im;
                q_re <= a_re_delay[CORDIC_DELAY-1] - wb_re;  // Q = Delayed A - W*B from Cordic
                q_im <= a_im_delay[CORDIC_DELAY-1] - wb_im;
            end
        end
    end

endmodule

