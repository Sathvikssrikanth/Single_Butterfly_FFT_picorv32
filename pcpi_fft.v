`timescale 1ns / 1ps

// Custom instruction encoding (opcode = CUSTOM1 = 7'b0101011):
//
//   funct3 = 001  (F3_LOAD): Load two complex samples into input buffer
//     rs1 = { Re[pair*2],   Im[pair*2]   }  (each 16-bit Q1.15)
//     rs2 = { Re[pair*2+1], Im[pair*2+1] }
//     pair = insn[27:25]  (3-bit, 0..7  ->  samples 0..15)
//
//   funct3 = 000  (F3_EXEC): Start FFT and wait for completion
//     No rs1/rs2 used. Stalls CPU until fft_done.
//
//   funct3 = 011  (F3_RDIN): Read output pair, first element
//     rd = { Re[pair*2], Im[pair*2] }
//
//   funct3 = 100  (F3_RDAT): Read output pair, second element
//     rd = { Re[pair*2+1], Im[pair*2+1] }

module pcpi_fft (
    input  wire        clk,
    input  wire        resetn,
    input  wire        pcpi_valid,
    input  wire [31:0] pcpi_insn,
    input  wire [31:0] pcpi_rs1,
    input  wire [31:0] pcpi_rs2,
    output reg         pcpi_wr,
    output reg  [31:0] pcpi_rd,
    output wire        pcpi_wait,
    output reg         pcpi_ready
);

    localparam [6:0] CUSTOM1 = 7'b0101011;

    localparam [2:0]
        F3_LOAD = 3'b001,
        F3_EXEC = 3'b000,
        F3_RDIN = 3'b011,
        F3_RDAT = 3'b100;

    wire        is_our_insn = pcpi_valid && (pcpi_insn[6:0] == CUSTOM1);
    wire [2:0]  f3          = pcpi_insn[14:12];

    wire [2:0]  pair        = pcpi_insn[27:25];

    reg [2:0] f3_lat;
    reg [2:0] pair_lat;

    reg [15:0] inp_re [0:15];
    reg [15:0] inp_im [0:15];

    reg [255:0] din_re_bus;
    reg [255:0] din_im_bus;

    wire [255:0] dout_re_bus;
    wire [255:0] dout_im_bus;

    reg  fft_start;
    wire fft_done;

    fft16_top #(.DW(16)) u_fft (
        .clk    (clk),
        .rst_n  (resetn),
        .start  (fft_start),
        .din_re (din_re_bus),
        .din_im (din_im_bus),
        .dout_re(dout_re_bus),
        .dout_im(dout_im_bus),
        .done   (fft_done)
    );

    // Pack input buffers into flat buses (combinational)
    integer j;
    always @(*) begin
        for (j = 0; j < 16; j = j + 1) begin
            din_re_bus[16*j +: 16] = inp_re[j];
            din_im_bus[16*j +: 16] = inp_im[j];
        end
    end

    localparam [1:0]
        S_IDLE = 2'd0,
        S_LOAD = 2'd1,
        S_EXEC = 2'd2,
        S_READ = 2'd3;

    reg [1:0] fsm;

    reg fft_started;

    assign pcpi_wait = (is_our_insn && f3 == F3_EXEC && fsm == S_IDLE)
                     || (fsm == S_EXEC);

    always @(posedge clk) begin
        if (!resetn) begin
            fsm         <= S_IDLE;
            pcpi_ready  <= 0;
            pcpi_wr     <= 0;
            pcpi_rd     <= 0;
            fft_start   <= 0;
            fft_started <= 0;
            f3_lat      <= 0;
            pair_lat    <= 0;
        end else begin
            pcpi_ready  <= 0;
            pcpi_wr     <= 0;
            fft_start   <= 0;

            case (fsm)

            S_IDLE: begin
                if (is_our_insn) begin
                    f3_lat   <= f3;
                    pair_lat <= pair;

                    case (f3)
                    F3_LOAD: begin
                        // Store two complex samples packed in rs1, rs2
                        inp_re[{pair, 1'b0}] <= pcpi_rs1[31:16];
                        inp_im[{pair, 1'b0}] <= pcpi_rs1[15:0];
                        inp_re[{pair, 1'b1}] <= pcpi_rs2[31:16];
                        inp_im[{pair, 1'b1}] <= pcpi_rs2[15:0];
                        fsm <= S_LOAD;
                    end
                    F3_EXEC: begin
                        fft_started <= 0;
                        fsm <= S_EXEC;
                    end
                    F3_RDIN,
                    F3_RDAT: begin
                        fsm <= S_READ;
                    end
                    default: ;
                    endcase
                end
            end

            S_LOAD: begin
                pcpi_ready <= 1;
                fsm <= S_IDLE;
            end

            // EXEC: pulse fft_start for ONE cycle, then wait for done
            S_EXEC: begin
                if (!fft_started) begin
                    fft_start   <= 1;
                    fft_started <= 1;
                end

                if (fft_done) begin
                    pcpi_ready  <= 1;
                    fft_started <= 0;
                    fsm         <= S_IDLE;
                end
            end

            // READ: return one output pair element
            S_READ: begin
                pcpi_ready <= 1;
                pcpi_wr    <= 1;
                if (f3_lat == F3_RDIN) begin
                    pcpi_rd <= {
                        dout_re_bus[16*{pair_lat, 1'b0} +: 16],
                        dout_im_bus[16*{pair_lat, 1'b0} +: 16]
                    };
                end else begin
                    pcpi_rd <= {
                        dout_re_bus[16*{pair_lat, 1'b1} +: 16],
                        dout_im_bus[16*{pair_lat, 1'b1} +: 16]
                    };
                end
                fsm <= S_IDLE;
            end

            endcase
        end
    end

endmodule