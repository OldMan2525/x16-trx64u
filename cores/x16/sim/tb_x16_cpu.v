`timescale 1ns/1ps
module tb_x16_cpu;
reg clk = 0; always #20 clk = ~clk;
reg reset, cpu_sel, irq_n;
reg [1:0] cemode;              // 0: every clock, 1: 1-in-3, 2: 1-in-3 with stalls
reg [31:0] cnt;
reg ce;
wire [15:0] addr; wire [7:0] dout; wire we, cyc, sync, e_flag;
reg  [7:0] ram [0:65535];
wire [7:0] din = ram[addr];
x16_cpu dut (.clk(clk), .ce(ce), .reset(reset), .cpu_sel(cpu_sel), .irq_n(irq_n), .nmi_n(1'b1),
  .addr(addr), .dout(dout), .din(din), .we(we), .cyc(cyc), .sync(sync), .e_flag(e_flag));

always @(posedge clk) begin
  cnt <= cnt + 1;
  case (cemode)
    0: ce <= 1;
    1: ce <= (cnt % 3) == 0;
    default: ce <= ((cnt % 3) == 0) && !((cnt / 40) % 5 == 3);  // stalls of 40 clocks
  endcase
end
reg saw_e0; integer ncyc0;
always @(posedge clk) begin
  if (ce && we && cyc) begin
    if (addr == 16'hF000) irq_n <= 1'b1;       // IRQ acknowledge device
    else ram[addr] <= dout;
  end
  if (!reset && !e_flag) saw_e0 <= 1;
end

integer errs = 0, i;
task chk(input [15:0] a, input [7:0] v);
  if (ram[a] !== v) begin errs = errs + 1; $display("  FAIL ram[%h]=%h want %h", a, ram[a], v); end
endtask

task run(input sel, input [1:0] mode, input [15:0] entry, input native);
begin
  for (i = 0; i < 65536; i = i + 1) ram[i] = 8'hFF;
  // main program for both CPUs (65C02 instruction subset)
  {ram[16'h200],ram[16'h201]} = {8'hA2,8'hFF};                      // LDX #$FF
  ram[16'h202] = 8'h9A;                                             // TXS
  {ram[16'h203],ram[16'h204]} = {8'hA2,8'h00};                      // LDX #0
  {ram[16'h205],ram[16'h206],ram[16'h207]} = {8'h9C,8'h20,8'h00};   // STZ $0020
  {ram[16'h208],ram[16'h209]} = {8'hA9,8'h55};                      // LDA #$55
  {ram[16'h20A],ram[16'h20B],ram[16'h20C]} = {8'h8D,8'h00,8'h10};   // STA $1000
  ram[16'h20D] = 8'hE8;                                             // loop: INX
  ram[16'h20E] = 8'h8A;                                             // TXA
  {ram[16'h20F],ram[16'h210],ram[16'h211]} = {8'h9D,8'h00,8'h11};   // STA $1100,X
  {ram[16'h212],ram[16'h213]} = {8'hE0,8'h05};                      // CPX #5
  {ram[16'h214],ram[16'h215]} = {8'hD0,8'hF7};                      // BNE loop
  ram[16'h216] = 8'hDA;                                             // PHX
  {ram[16'h217],ram[16'h218],ram[16'h219]} = {8'h20,8'h30,8'h02};   // JSR $0230
  ram[16'h21A] = 8'hFA;                                             // PLX
  {ram[16'h21B],ram[16'h21C],ram[16'h21D]} = {8'h8E,8'h01,8'h10};   // STX $1001
  ram[16'h21E] = 8'h58;                                             // CLI
  {ram[16'h21F],ram[16'h220],ram[16'h221]} = {8'hAD,8'h20,8'h00};   // wait: LDA $0020
  {ram[16'h222],ram[16'h223]} = {8'hF0,8'hFB};                      // BEQ wait
  {ram[16'h224],ram[16'h225]} = {8'h80,8'h03};                      // BRA +3 (skips STZ)
  {ram[16'h226],ram[16'h227],ram[16'h228]} = {8'h9C,8'h05,8'h10};   // STZ $1005 (must be skipped)
  {ram[16'h229],ram[16'h22A]} = {8'hA9,8'hAA};                      // LDA #$AA
  {ram[16'h22B],ram[16'h22C],ram[16'h22D]} = {8'h8D,8'h03,8'h10};   // STA $1003
  {ram[16'h22E],ram[16'h22F]} = {8'h80,8'hFE};                      // BRA self
  {ram[16'h230],ram[16'h231]} = {8'hA9,8'h77};                      // sub: LDA #$77
  {ram[16'h232],ram[16'h233],ram[16'h234]} = {8'h8D,8'h04,8'h10};   // STA $1004
  ram[16'h235] = 8'h60;                                             // RTS
  // IRQ handler
  {ram[16'h300],ram[16'h301],ram[16'h302]} = {8'hEE,8'h20,8'h00};   // INC $0020
  {ram[16'h303],ram[16'h304],ram[16'h305]} = {8'h8D,8'h00,8'hF0};   // STA $F000 (ack)
  ram[16'h306] = 8'h40;                                             // RTI
  // native test (65C816 only)
  ram[16'h400] = 8'h18; ram[16'h401] = 8'hFB;                       // CLC; XCE
  {ram[16'h402],ram[16'h403]} = {8'hC2,8'h30};                      // REP #$30
  {ram[16'h404],ram[16'h405],ram[16'h406]} = {8'hA9,8'h34,8'h12};   // LDA #$1234 (16 bit)
  {ram[16'h407],ram[16'h408],ram[16'h409]} = {8'h8D,8'h00,8'h12};   // STA $1200
  ram[16'h40A] = 8'h38; ram[16'h40B] = 8'hFB;                       // SEC; XCE
  {ram[16'h40C],ram[16'h40D]} = {8'hA9,8'h99};                      // LDA #$99 (8 bit again)
  {ram[16'h40E],ram[16'h40F],ram[16'h410]} = {8'h8D,8'h02,8'h12};   // STA $1202
  {ram[16'h411],ram[16'h412]} = {8'h80,8'hFE};                      // BRA self
  {ram[16'hFFFC],ram[16'hFFFD]} = {entry[7:0], entry[15:8]};        // reset vector
  {ram[16'hFFFE],ram[16'hFFFF]} = {8'h00, 8'h03};                   // IRQ vector $0300
  cemode = mode; cnt = 0; saw_e0 = 0; irq_n = 1; cpu_sel = sel; reset = 1;
  repeat (20) @(negedge clk);
  reset = 0;
  if (!native) begin repeat (300) @(negedge clk); irq_n = 0; end   // IRQ arrives mid-program
  repeat (20000) @(posedge clk);
  if (!native) begin
    chk(16'h1000,8'h55); chk(16'h1001,8'h05); chk(16'h1002,8'hFF); chk(16'h1003,8'hAA);
    chk(16'h1004,8'h77); chk(16'h1005,8'hFF); chk(16'h1100,8'hFF);
    chk(16'h1101,1); chk(16'h1102,2); chk(16'h1103,3); chk(16'h1104,4); chk(16'h1105,5);
    chk(16'h0020,8'h01); chk(16'h01FF,8'h02); // IRQ pushed PCH ($02) over the PHX byte
  end else begin
    chk(16'h1200,8'h34); chk(16'h1201,8'h12); chk(16'h1202,8'h99);
    if (!saw_e0) begin errs = errs + 1; $display("  FAIL never left emulation mode"); end
    if (e_flag !== 1'b1) begin errs = errs + 1; $display("  FAIL e_flag not 1 after SEC/XCE"); end
  end
  $display("run sel=%0d cemode=%0d entry=%h : errs so far %0d", sel, mode, entry, errs);
end
endtask

initial begin
  run(0, 0, 16'h200, 0); run(0, 1, 16'h200, 0); run(0, 2, 16'h200, 0);
  run(1, 0, 16'h200, 0); run(1, 1, 16'h200, 0); run(1, 2, 16'h200, 0);
  run(1, 1, 16'h400, 1); run(1, 2, 16'h400, 1);
  if (errs == 0) $display("PASS"); else $display("FAIL (%0d errors)", errs);
  $finish;
end
endmodule
