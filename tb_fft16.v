`timescale 1ns/1ps


module tb_fft16_top;

    parameter DW = 16;

    reg clk, rst_n, start;
    reg  [DW*16-1:0] din_re, din_im;
    wire [DW*16-1:0] dout_re, dout_im;
    wire             done;

    fft16_top #(.DW(DW)) dut (
        .clk(clk), .rst_n(rst_n), .start(start),
        .din_re(din_re), .din_im(din_im),
        .dout_re(dout_re), .dout_im(dout_im),
        .done(done)
    );

    always #5 clk = ~clk;

    integer i;

    task run_and_print;
        input [80*8-1:0] test_name;
        begin
            @(negedge clk); start = 1;
            @(negedge clk); start = 0;
            @(posedge done); #1;
            $display("\n=== %0s ===", test_name);
            $display("Bin |   Re   |   Im");
            $display("----|--------|--------");
            for (i = 0; i < 16; i = i + 1)
                $display(" %2d | %6d | %6d", i,
                    $signed(dout_re[DW*i +: DW]),
                    $signed(dout_im[DW*i +: DW]));
        end
    endtask

    initial begin
        clk = 0; rst_n = 0; start = 0;
        din_re = 0; din_im = 0;
        #20 rst_n = 1;
        #10;

        // =====================================================================
        // TEST 1: Impulse  x[0] = 1.0,  x[1..15] = 0
        // Expected: ALL bins Re=32767, Im=0
        // =====================================================================
        din_re = 0; din_im = 0;
        din_re[DW*0 +: DW] = 16'sd32767;  // x[0] = 1.0

        run_and_print("TEST 1: Impulse  x[0]=1.0  =>  expect ALL bins Re=32767 Im=0");

        #20;

        // =====================================================================
        // TEST 2: DC  x[n] = 1024 for all n  (all equal, bit-reversal unchanged)
        // Expected: Bin[0] Re=16384, Im=0  |  Bin[1..15] Re≈0, Im≈0
        // =====================================================================
        din_re = 0; din_im = 0;
        for (i = 0; i < 16; i = i + 1)
            din_re[DW*i +: DW] = 16'sd1024;  // x[n] = 1024 (small DC)

        run_and_print("TEST 2: DC  x[n]=1024  =>  expect Bin[0] Re=16384, rest=0");

        #20;

        // =====================================================================
        // TEST 3: Single-tone cosine at bin 2
        //   x[n] = round(1024 * cos(2*pi*2*n/16))  for n = 0..15
        //
        //   cos(pi*n/4) values scaled by 1024:
        //     n= 0:  1024   n= 4: -1024   n= 8:  1024   n=12: -1024
        //     n= 1:   724   n= 5:  -724   n= 9:   724   n=13:  -724
        //     n= 2:     0   n= 6:     0   n=10:     0   n=14:     0
        //     n= 3:  -724   n= 7:   724   n=11:  -724   n=15:   724
        //
        // Expected output (N/2 * amplitude = 8 * 1024 = 8192):
        //   Bin  2: Re =  8192, Im =  0     <- positive frequency
        //   Bin 14: Re =  8192, Im =  0     <- negative frequency (symmetric)
        //   All other bins: Re ~= 0, Im ~= 0
        //
        // Inputs in NATURAL order (module handles bit-reversal internally)
        // =====================================================================
        din_re = 0; din_im = 0;
        din_re[DW* 0 +: DW] =  16'sd1024;
        din_re[DW* 1 +: DW] =  16'sd724;
        din_re[DW* 2 +: DW] =  16'sd0;
        din_re[DW* 3 +: DW] = -16'sd724;
        din_re[DW* 4 +: DW] = -16'sd1024;
        din_re[DW* 5 +: DW] = -16'sd724;
        din_re[DW* 6 +: DW] =  16'sd0;
        din_re[DW* 7 +: DW] =  16'sd724;
        din_re[DW* 8 +: DW] =  16'sd1024;
        din_re[DW* 9 +: DW] =  16'sd724;
        din_re[DW*10 +: DW] =  16'sd0;
        din_re[DW*11 +: DW] = -16'sd724;
        din_re[DW*12 +: DW] = -16'sd1024;
        din_re[DW*13 +: DW] = -16'sd724;
        din_re[DW*14 +: DW] =  16'sd0;
        din_re[DW*15 +: DW] =  16'sd724;

        run_and_print("TEST 3: Cosine at bin 2  =>  expect Bin[2] Re=8192, Bin[14] Re=8192, rest~0");

        #20;

        // =====================================================================
        // TEST 7: Delayed impulse at n=4  —  x[n] = 1024 * delta[n-4]
        //
        // FFT shift property: delay of n0 samples = linear phase rotation
        //   X[k] = 1024 * e^(-j*2*pi*k*4/16) = 1024 * e^(-j*pi*k/2)
        //
        // This exercises ALL 16 twiddle factors simultaneously (unlike previous
        // tests where many bins were zero). Every butterfly in every stage
        // contributes to the non-trivial result.
        //
        // Expected output — rotating phase, period 4, constant magnitude 1024:
        //   Bin  0: Re= 1024  Im=    0   (e^0        = 1      )
        //   Bin  1: Re=    0  Im= -1024  (e^(-jpi/2) = -j     )
        //   Bin  2: Re=-1024  Im=    0   (e^(-jpi)   = -1     )
        //   Bin  3: Re=    0  Im= +1024  (e^(-j3pi/2)= +j     )
        //   Bin  4: Re= 1024  Im=    0   (pattern repeats every 4 bins)
        //   Bin  5: Re=    0  Im= -1024
        //   Bin  6: Re=-1024  Im=    0
        //   Bin  7: Re=    0  Im= +1024
        //   Bin  8: Re= 1024  Im=    0
        //   Bin  9: Re=    0  Im= -1024
        //   Bin 10: Re=-1024  Im=    0
        //   Bin 11: Re=    0  Im= +1024
        //   Bin 12: Re= 1024  Im=    0
        //   Bin 13: Re=    0  Im= -1024
        //   Bin 14: Re=-1024  Im=    0
        //   Bin 15: Re=    0  Im= +1024
        // =====================================================================
        din_re = 0; din_im = 0;
        din_re[DW*4 +: DW] = 16'sd1024;   // impulse at n=4

        run_and_print("TEST 7: Delayed impulse n=4  =>  all bins mag=1024, phase rotates by -pi/2 per bin");

        #20;

        // =====================================================================
        // TEST 8: Complex exponential at bin 5  —  x[n] = e^(j*2*pi*5*n/16)
        //   re[n] = 1024 * cos(5*pi*n/8)
        //   im[n] = 1024 * sin(5*pi*n/8)
        //
        // A complex exponential is ONE-SIDED in frequency — unlike a real cosine
        // which produces two symmetric spikes (positive + negative bin), a complex
        // exponential produces energy at ONLY ONE bin with no mirror image.
        // This directly tests that your imaginary input path works correctly.
        //
        // Sample values (angle = 5*pi*n/8, scaled by 1024):
        //   n= 0: re= 1024  im=    0   (  0 deg)
        //   n= 1: re= -392  im=  946   (112.5 deg)
        //   n= 2: re= -724  im= -724   (225.0 deg)
        //   n= 3: re=  946  im= -392   (337.5 deg)
        //   n= 4: re=    0  im= 1024   ( 90.0 deg)
        //   n= 5: re= -946  im= -392   (202.5 deg)
        //   n= 6: re=  724  im= -724   (315.0 deg)
        //   n= 7: re=  392  im=  946   ( 67.5 deg)
        //   n= 8: re=-1024  im=    0   (180.0 deg)
        //   n= 9: re=  392  im= -946   (292.5 deg)
        //   n=10: re=  724  im=  724   ( 45.0 deg)
        //   n=11: re= -946  im=  392   (157.5 deg)
        //   n=12: re=    0  im=-1024   (270.0 deg)
        //   n=13: re=  946  im=  392   ( 22.5 deg)
        //   n=14: re= -724  im=  724   (135.0 deg)
        //   n=15: re= -392  im= -946   (247.5 deg)
        //
        // Expected output:
        //   Bin  5: Re = 16384, Im = 0     <- ALL energy here, single spike
        //   ALL other bins: Re = 0, Im = 0 <- no mirror, no leakage
        // =====================================================================
        din_re = 0; din_im = 0;
        din_re[DW* 0 +: DW] =  16'sd1024;  din_im[DW* 0 +: DW] =  16'sd0;
        din_re[DW* 1 +: DW] = -16'sd392;   din_im[DW* 1 +: DW] =  16'sd946;
        din_re[DW* 2 +: DW] = -16'sd724;   din_im[DW* 2 +: DW] = -16'sd724;
        din_re[DW* 3 +: DW] =  16'sd946;   din_im[DW* 3 +: DW] = -16'sd392;
        din_re[DW* 4 +: DW] =  16'sd0;     din_im[DW* 4 +: DW] =  16'sd1024;
        din_re[DW* 5 +: DW] = -16'sd946;   din_im[DW* 5 +: DW] = -16'sd392;
        din_re[DW* 6 +: DW] =  16'sd724;   din_im[DW* 6 +: DW] = -16'sd724;
        din_re[DW* 7 +: DW] =  16'sd392;   din_im[DW* 7 +: DW] =  16'sd946;
        din_re[DW* 8 +: DW] = -16'sd1024;  din_im[DW* 8 +: DW] =  16'sd0;
        din_re[DW* 9 +: DW] =  16'sd392;   din_im[DW* 9 +: DW] = -16'sd946;
        din_re[DW*10 +: DW] =  16'sd724;   din_im[DW*10 +: DW] =  16'sd724;
        din_re[DW*11 +: DW] = -16'sd946;   din_im[DW*11 +: DW] =  16'sd392;
        din_re[DW*12 +: DW] =  16'sd0;     din_im[DW*12 +: DW] = -16'sd1024;
        din_re[DW*13 +: DW] =  16'sd946;   din_im[DW*13 +: DW] =  16'sd392;
        din_re[DW*14 +: DW] = -16'sd724;   din_im[DW*14 +: DW] =  16'sd724;
        din_re[DW*15 +: DW] = -16'sd392;   din_im[DW*15 +: DW] = -16'sd946;

        run_and_print("TEST 8: Complex exp bin 5  =>  ONLY Bin[5] Re=16384 Im=0, ALL others=0");

        #20;

        // =====================================================================
        // TEST 9: Shifted impulse at n=1  —  x[n] = 1024 * delta[n-1]
        //
        // X[k] = 1024 * e^(-j*2*pi*k/16) = 1024 * e^(-j*pi*k/8)
        //
        // Unlike Test 7 (period-4 phase), here the phase rotates by -pi/8 per bin
        // — a much finer step. This forces EVERY twiddle angle used in Stage 3
        // to be exercised with a non-zero input, making it the most thorough
        // single-pass twiddle verification test.
        //
        // Expected output — constant magnitude ~1024, phase = -pi*k/8 per bin:
        //   Bin  0: Re= 1024  Im=    0
        //   Bin  1: Re=  946  Im= -392
        //   Bin  2: Re=  724  Im= -724
        //   Bin  3: Re=  392  Im= -946
        //   Bin  4: Re=    0  Im=-1024
        //   Bin  5: Re= -392  Im= -946
        //   Bin  6: Re= -724  Im= -724
        //   Bin  7: Re= -946  Im= -392
        //   Bin  8: Re=-1024  Im=    0
        //   Bin  9: Re= -946  Im=  392
        //   Bin 10: Re= -724  Im=  724
        //   Bin 11: Re= -392  Im=  946
        //   Bin 12: Re=    0  Im= 1024
        //   Bin 13: Re=  392  Im=  946
        //   Bin 14: Re=  724  Im=  724
        //   Bin 15: Re=  946  Im=  392
        //
        // Pass criteria: every bin must have |Re|^2 + |Im|^2 ≈ 1024^2 = 1048576
        // =====================================================================
        din_re = 0; din_im = 0;
        din_re[DW*1 +: DW] = 16'sd1024;   // impulse at n=1

        run_and_print("TEST 9: Shifted impulse n=1  =>  all bins mag=1024, phase = -pi*k/8");
        #10;

        // =====================================================================
        // TEST 10: Pure imaginary input
        //   Re[n] = 0 for all n
        //   Im[n] = 1,2,4,5,7,8,10,11,13,14,16,17,19,20,22,23
        //
        // Since input is purely imaginary, the FFT output will have:
        //   X[k] = -j * DFT{im[n]}
        // i.e. the real and imaginary parts of the output are swapped and negated
        // compared to if the same sequence were fed as real input.
        // =====================================================================
        din_re = 0; din_im = 0;
        din_im[DW* 0 +: DW] =  16'sd1;
        din_im[DW* 1 +: DW] =  16'sd2;
        din_im[DW* 2 +: DW] =  16'sd4;
        din_im[DW* 3 +: DW] =  16'sd5;
        din_im[DW* 4 +: DW] =  16'sd7;
        din_im[DW* 5 +: DW] =  16'sd8;
        din_im[DW* 6 +: DW] =  16'sd10;
        din_im[DW* 7 +: DW] =  16'sd11;
        din_im[DW* 8 +: DW] =  16'sd13;
        din_im[DW* 9 +: DW] =  16'sd14;
        din_im[DW*10 +: DW] =  16'sd16;
        din_im[DW*11 +: DW] =  16'sd17;
        din_im[DW*12 +: DW] =  16'sd19;
        din_im[DW*13 +: DW] =  16'sd20;
        din_im[DW*14 +: DW] =  16'sd22;
        din_im[DW*15 +: DW] =  16'sd23;

        run_and_print("TEST 10: Pure imaginary input  =>  Re[n]=0, Im[n]=1,2,4,5,7,8,10,11,13,14,16,17,19,20,22,23");

        #20;
        $display("\nAll tests done.");
        $finish;
    end

endmodule