`timescale 1ns / 1ps

module cordic_engine #(
    parameter DW = 16,   // data width (Q1.15 followed)
    parameter PW = 16,   // phase width (Q3.13 followed)
    parameter ITER = 16    // number of CORDIC rotations (precision)
)(
    input  wire clk,
    input  wire rst_n,
    input  wire valid_in,
    input  wire signed [DW-1:0] xi,         // input real
    input  wire signed [DW-1:0] yi,         // input imag
    input  wire signed [PW-1:0] phase_in,   // rotation angle (radians * 8192)
    output reg  signed [DW-1:0] xo,         // output real
    output reg  signed [DW-1:0] yo,         // output imag
    output reg  valid_out
);


    // Sign-extend data by ITER bits to absorb the right-shifts without losing precision
    // Right shifts can make us lose MSB, hence loss in precision, this prevents it
    localparam EW = DW + ITER;  //EW = 32, hence in calculations we get upto 32 bit precision

    localparam signed [15:0] PI_BY_2 = 16'sd12868;  // pi/2 in Q3.13 = 1.5708 * 8192 = 12868

    //Calculates the predetermined Tan values for fixed angles (16 used for precision)
    function signed [15:0] tan_value;
        input integer idx;
        case (idx)
            0: tan_value = 16'sd6434;   //tan(1) = 45.000 deg = 0.78540 rad == 6434
            1: tan_value = 16'sd3798;   //tan(0.5) = 26.565 deg = 0.46365 rad == 3798
            2: tan_value = 16'sd2007;   //tan(0.25) = 14.036 deg = 0.24498 rad == 2007
            3: tan_value = 16'sd1019;   //tan(0.125) =  7.125 deg = 0.12436 rad == 1019
            4: tan_value = 16'sd511;
            5: tan_value = 16'sd256;
            6: tan_value = 16'sd128;
            7: tan_value = 16'sd64;
            8: tan_value = 16'sd32;
            9: tan_value = 16'sd16;
            10: tan_value = 16'sd8;
            11: tan_value = 16'sd4;
            12: tan_value = 16'sd2;
            13: tan_value = 16'sd1;
            14: tan_value = 16'sd1;
            15: tan_value = 16'sd0;
            default: tan_value = 16'sd0;
        endcase
    endfunction


    // Temporary Array for x,y,phase, valid. 
    // [0] will have Pre-rotation value
    // [1], [2], .. [16] will have CORDIC iteration values  
    reg signed [EW-1:0] x_temp [0:ITER];  
    reg signed [EW-1:0] y_temp [0:ITER];  
    reg signed [PW-1:0] phase_temp [0:ITER];   
    reg                 valid_temp [0:ITER];  


    //Block to initially bring the input phase angle to either 1st or 4th Quadrant (+-90)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_temp[0] <= 1'b0;
            x_temp[0] <= {EW{1'b0}};
            y_temp[0] <= {EW{1'b0}};
            phase_temp[0] <= {PW{1'b0}};
        end 
        else begin                       //Sign Extention 16 bits done
            valid_temp[0] <= valid_in;
            if (phase_in > PI_BY_2) begin                      //if greater than 90 degree (2nd quad)
                x_temp[0] <=  $signed({{ITER{yi[DW-1]}}, yi}); // x = y in rotation from 2nd to 1st quad by 90 deg
                y_temp[0] <= -$signed({{ITER{xi[DW-1]}}, xi}); // y = -x in rotation
                phase_temp[0] <= phase_in - PI_BY_2;           //Subtract 90 (Bring to 1st quad)
            end 
            else if (phase_in < -PI_BY_2) begin                //if less than -90 degree (3rd quad)
                x_temp[0] <=  $signed({{ITER{yi[DW-1]}}, yi});
                y_temp[0] <= -$signed({{ITER{xi[DW-1]}}, xi});
                phase_temp[0] <= phase_in + PI_BY_2;           //Add 90 (Bring to 4th quad)
            end 
            else begin
                // no pre-rotation
                x_temp[0] <=  $signed({{ITER{xi[DW-1]}}, xi});
                y_temp[0] <=  $signed({{ITER{yi[DW-1]}}, yi});
                phase_temp[0] <= phase_in;
            end
        end
    end

    // Performs CORDIC rotation/Right shifts (Tan equivalent) using the Cordic equations
    genvar g;
    generate
        for (g = 0; g < ITER; g = g + 1) begin
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    valid_temp[g+1] <= 1'b0;
                    x_temp[g+1] <= {EW{1'b0}};
                    y_temp[g+1] <= {EW{1'b0}};
                    phase_temp[g+1] <= {PW{1'b0}};
                end 
                else begin
                    valid_temp[g+1] <= valid_temp[g];

                    //clockwise rotation 
                    if (phase_temp[g] >= 0) begin         
                        x_temp[g+1] <= x_temp[g] - (y_temp[g] >>> g);   // x - tan(q).y  - cordic Equation
                        y_temp[g+1] <= y_temp[g] + (x_temp[g] >>> g);   // x.tan(q) + y  - Cordic equation
                        phase_temp[g+1] <= phase_temp[g] - tan_value(g);
                    end 
                    // anti-clockwise rotation
                    else begin       
                        x_temp[g+1] <= x_temp[g] + (y_temp[g] >>> g);
                        y_temp[g+1] <= y_temp[g] - (x_temp[g] >>> g);
                        phase_temp[g+1] <= phase_temp[g] + tan_value(g);
                    end
                end
            end
        end
    endgenerate


    // Output magnitude is K=1.647x the true rotated value - "COS" value in Cordic equation not considered in this module
    // Assign the last value of x,y,value to the output (Contains the final value after 16 iterations)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_out <= 1'b0;
            xo        <= {DW{1'b0}};
            yo        <= {DW{1'b0}};
        end else begin
            valid_out <= valid_temp[ITER];
            xo <= x_temp[ITER][DW-1:0];   // lower DW bits carry the result (16 here)
            yo <= y_temp[ITER][DW-1:0];
        end
    end

endmodule
