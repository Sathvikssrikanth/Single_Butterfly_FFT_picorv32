`timescale 1ns / 1ps

module tb_picorv32;

    reg clk = 0;
    always #5 clk = ~clk;

    reg resetn = 0;
    initial begin
        #50 resetn = 1;
    end

    wire        mem_valid;
    wire        mem_instr;
    reg         mem_ready;
    wire [31:0] mem_addr;
    wire [31:0] mem_wdata;
    wire [3:0]  mem_wstrb;
    reg  [31:0] mem_rdata;

    wire        pcpi_valid;
    wire [31:0] pcpi_insn;
    wire [31:0] pcpi_rs1;
    wire [31:0] pcpi_rs2;
    wire        pcpi_wr;
    wire [31:0] pcpi_rd;
    wire        pcpi_wait;
    wire        pcpi_ready;

    integer idx;
    
    wire [31:0] rom_rdata;
    wire [31:0] ram_rdata;
    
    reg         ram_en;
    wire        is_rom = (mem_addr[31:16] == 16'h0000);
    wire        is_ram = (mem_addr[31:16] == 16'h0001);
        
    
    // CPU
    picorv32 #(
        .ENABLE_PCPI       (1),
        .ENABLE_REGS_16_31 (1),
        .BARREL_SHIFTER    (1),
        .ENABLE_PCPI_FFT   (1)
    ) u_cpu (
        .clk(clk),
        .resetn(resetn),

        .mem_valid(mem_valid),
        .mem_instr(mem_instr),
        .mem_ready(mem_ready),
        .mem_addr(mem_addr),
        .mem_wdata(mem_wdata),
        .mem_wstrb(mem_wstrb),
        .mem_rdata(mem_rdata),

        .pcpi_valid(pcpi_valid),
        .pcpi_insn(pcpi_insn),
        .pcpi_rs1(pcpi_rs1),
        .pcpi_rs2(pcpi_rs2),
        .pcpi_wr(pcpi_wr),
        .pcpi_rd(pcpi_rd),
        .pcpi_wait(pcpi_wait),
        .pcpi_ready(pcpi_ready)
    );

    // FFT PCPI
    pcpi_fft u_fft (
        .clk(clk),
        .resetn(resetn),
        .pcpi_valid(pcpi_valid),
        .pcpi_insn(pcpi_insn),
        .pcpi_rs1(pcpi_rs1),
        .pcpi_rs2(pcpi_rs2),
        .pcpi_wr(pcpi_wr),
        .pcpi_rd(pcpi_rd),
        .pcpi_wait(pcpi_wait),
        .pcpi_ready(pcpi_ready)
    );
    

    // ROM
    blk_mem_gen_0 u_rom (
        .clka  (clk),
        .addra (mem_addr[9:2]),
        .douta (rom_rdata)
    );
    
    // RAM
    blk_mem_gen_1 u_ram (
        .clka  (clk),
        .ena   (ram_en),
        .wea   (is_ram ? mem_wstrb : 4'b0000),
        .addra (mem_addr[9:2]),
        .dina  (mem_wdata),
        .douta (ram_rdata)
    );

    reg mem_valid_r;
    
    always @(posedge clk) begin
        if (!resetn) begin
            mem_ready   <= 0;
            mem_valid_r <= 0;
            ram_en      <= 0;
        end else begin
            mem_valid_r <= mem_valid && !mem_ready;
            mem_ready   <= mem_valid_r;   // ready one cycle after valid seen
            ram_en      <= is_ram && mem_valid;
    
            if (mem_valid_r) begin
                if (is_rom)      mem_rdata <= rom_rdata;
                else if (is_ram) mem_rdata <= ram_rdata;
                else             mem_rdata <= 32'hDEADBEEF;
            end
        end
    end

endmodule