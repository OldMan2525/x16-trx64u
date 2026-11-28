`timescale 1ns/1ps
// Bench: KERNAL i2c_read_byte sequence (start, 0x84, reg, stop, start, 0x85, read, NACK, stop), ~10 us/bit, keys -> SMC.
module tb_x16_smc;
    reg clk = 0; always #20 clk = ~clk;  // 25 MHz
    reg rst = 1; reg [63:0] keys = 0;
    reg m_sda = 0, m_scl = 0; // 1 = master pulls low
    wire sda_oe; wire [7:0] kd; wire kv, kp; wire rq, nq;
    wire sda = ~m_sda & ~sda_oe, scl = ~m_scl;
    x16_keys K(.clk(clk), .rst(rst), .keys(keys), .kb_data(kd), .kb_valid(kv), .kb_pop(kp));
    x16_smc S(.clk(clk), .rst(rst), .sda_in(sda), .scl_in(scl), .sda_oe(sda_oe), .kb_data(kd), .kb_valid(kv), .kb_pop(kp), .reset_req(rq), .nmi_req(nq));
    integer errs = 0; reg [7:0] got; reg ack; integer nrq = 0;
    always @(posedge clk) if (rq) nrq = nrq + 1;
    task d; begin #5000; end endtask
    task scl_hi; begin m_scl = 0; d; end endtask
    task scl_lo; begin m_scl = 1; d; end endtask
    task start; begin m_sda = 0; scl_hi; m_sda = 1; d; scl_lo; end endtask  // SDA low, SCL low
    task stop;  begin m_sda = 1; scl_hi; m_sda = 0; d; end endtask
    task wbyte(input [7:0] b); integer i; begin
        for (i = 7; i >= 0; i = i - 1) begin m_sda = ~b[i]; d; scl_hi; scl_lo; end
        m_sda = 0; d; scl_hi; ack = ~sda; scl_lo;
    end endtask
    task rbyte(input nack); integer i; begin
        m_sda = 0; got = 0;
        for (i = 7; i >= 0; i = i - 1) begin d; scl_hi; got[i] = sda; scl_lo; end
        m_sda = ~nack; d; scl_hi; scl_lo; m_sda = 0;
    end endtask
    task rd(input [7:0] r); begin  // i2c_read_byte
        start; wbyte(8'h84); if (!ack) begin errs = errs + 1; $display("no ack addr w"); end
        wbyte(r); if (!ack) errs = errs + 1;
        stop; start; wbyte(8'h85); if (!ack) begin errs = errs + 1; $display("no ack addr r"); end
        rbyte(1); stop;
    end endtask
    task exp(input [7:0] e); begin rd(8'h07); if (got !== e) begin errs = errs + 1; $display("FAIL got %h exp %h", got, e); end end endtask
    task wr(input [7:0] r, input [7:0] v); begin start; wbyte(8'h84); wbyte(r); wbyte(v); stop; end endtask
    initial begin
        #200 rst = 0;
        rd(8'h30); if (got !== 0) begin errs = errs + 1; $display("ver"); end
        rd(8'h18); if (got !== 0) errs = errs + 1;
        rd(8'h21); if (got !== 0) errs = errs + 1;
        exp(0);
        keys[1*8+2] = 1;                       // A (idx 10): 1C
        #20000; exp(8'h1C); exp(0);
        keys[1*8+7] = 1;                       // LSHIFT 12
        keys[0*8+7] = 1;                       // CRSR DN: E0 72
        #20000; exp(8'hE0); exp(8'h72); exp(8'h12); exp(0);
        keys[1*8+2] = 0; keys[0*8+7] = 0;      // release A: F0 1C ; DN: E0 F0 72
        #20000; exp(8'hE0); exp(8'hF0); exp(8'h72); exp(8'hF0); exp(8'h1C); exp(0);
        keys[1*8+7] = 0; #20000; exp(8'hF0); exp(8'h12); exp(0);
        keys[7*8+7] = 1; #20000; exp(8'h76); exp(0); keys[7*8+7] = 0; #20000; exp(8'hF0); exp(8'h76);
        wr(8'h1a, 8'hf3); wr(8'h02, 8'h00); #1000;
        if (nrq !== 1) begin errs = errs + 1; $display("reset_req count %0d", nrq); end
        exp(0);
        if (errs == 0) $display("PASS tb_x16_smc"); else $display("FAIL tb_x16_smc errs=%0d", errs);
        $finish;
    end
    initial begin #400000000 $display("FAIL timeout"); $finish; end
endmodule
