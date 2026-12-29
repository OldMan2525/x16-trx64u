// The 65C02 as a WDC part (x16_cpu, rtl/cpu65c02-x16.patch), each check on both CPUs: WAI waits for an interrupt (with I clear and with I set), an interrupt clears D and the old D
// comes back, an interrupt line that goes up again while the BRK sequence runs still pushes B = 0, indexed accesses touch a device once and never the page below, vector pull only for vectors.
`timescale 1ns/1ps
module tb_x16_cpu02;
  reg clk = 0; always #20 clk = ~clk;
  reg reset = 1, sel = 0, irq_n = 1, ce = 0; reg [7:0] ram [0:65535];
  wire [15:0] a; wire [7:0] d; wire we, cyc, sync, e, vpb_n;
  integer i, bad = 0, n, len, div = 1, k = 0, nrd, nwr, nio, nvec, busy, pulse = 0, c, tn = 0;
  x16_cpu dut (.clk(clk), .ce(ce), .reset(reset), .cpu_sel(sel), .irq_n(irq_n), .nmi_n(1'b1), .addr(a), .dout(d), .din(ram[a]), .we(we), .cyc(cyc), .sync(sync), .e_flag(e), .vpb_n(vpb_n));
  always @(posedge clk) begin
    k <= (k + 1) % div; ce <= (k == 0) | reset;
    if (ce & cyc & !reset) begin
      busy = busy + 1;
      if (a[15:8] == 8'h9F) begin nio = nio + 1; if (we) nwr = nwr + 1; else nrd = nrd + 1; end
      if (!vpb_n) nvec = nvec + 1;
      if (we) begin if (a == 16'hF000) irq_n <= 1; else ram[a] <= d; end
    end
  end
  // pulse != 0: the line goes up again that many CPU cycles after it went down, nobody acknowledged it
  always @(posedge clk) if (pulse != 0 && !irq_n && ce) begin c = c + 1; if (c == pulse) irq_n <= 1; end
  task put(input [7:0] b); begin ram[n] = b; n = n + 1; end endtask
  task init; begin reset = 1; irq_n = 1; pulse = 0; c = 0; for (i = 0; i < 65536; i = i + 1) ram[i] = 8'hEA; ram[16'hFFFC] = 0; ram[16'hFFFD] = 2; ram[16'hFFFE] = 0; ram[16'hFFFF] = 3; n = 16'h200;
    // interrupt handler: PHP PLA -> $11 (flags inside), stacked P -> $12, ADC #1 on 9 -> $13, count $10, ack
    {ram[16'h300],ram[16'h301],ram[16'h302],ram[16'h303]} = {8'h48,8'hDA,8'h08,8'h68}; {ram[16'h304],ram[16'h305]} = {8'h85,8'h11}; ram[16'h306] = 8'hBA; {ram[16'h307],ram[16'h308],ram[16'h309]} = {8'hBD,8'h03,8'h01};
    {ram[16'h30A],ram[16'h30B]} = {8'h85,8'h12}; {ram[16'h30C],ram[16'h30D],ram[16'h30E],ram[16'h30F],ram[16'h310],ram[16'h311],ram[16'h312]} = {8'hA9,8'h09,8'h18,8'h69,8'h01,8'h85,8'h13};
    {ram[16'h313],ram[16'h314],ram[16'h315],ram[16'h316],ram[16'h317],ram[16'h318],ram[16'h319],ram[16'h31A]} = {8'hE6,8'h10,8'h8D,8'h00,8'hF0,8'hFA,8'h68,8'h40};
    ram[16'h10] = 0; put(8'hA2); put(8'hFF); put(8'h9A); end endtask
  task go(input integer clks); begin repeat (20) @(negedge clk); nrd = 0; nwr = 0; nio = 0; nvec = 0; busy = 0; reset = 0; repeat (clks * div) @(negedge clk); end endtask
  task chk(input ok, input [8*44:1] what); begin tn = tn + 1; if (ok !== 1'b1) begin bad = bad + 1; $display("bad: %0s, 1 in %0d clocks: %0s", sel ? "65C816" : "65C02", div, what); end end endtask
  // one indexed access: op with X = Y = idx; how many reads and writes of page $9F
  task acc(input [7:0] op, input integer l, input [15:0] base, input [7:0] idx, input integer wr, input integer ww, input [8*44:1] what); begin
    init; put(8'hA2); put(idx); put(8'hA0); put(idx); ram[16'h50] = base[7:0]; ram[16'h51] = base[15:8]; put(op); if (l == 3) begin put(base[7:0]); put(base[15:8]); end else put(8'h50); put(8'h80); put(8'hFE);
    go(60); chk(nrd == wr && nwr == ww, what); end endtask
  integer q0;
  initial begin
    for (sel = 0; tn < 1000; ) begin
      for (div = 1; div < 4; div = div + 2) begin
        // WAI, I clear: stops, no bus cycles, one interrupt, goes on behind it
        init; put(8'h58); put(8'hA9); put(8'h5A); put(8'hCB); put(8'h85); put(8'h20); put(8'h80); put(8'hFE); ram[16'h20] = 0;
        go(100); chk(ram[16'h20] == 0, "WAI does not wait"); q0 = busy; repeat (100 * div) @(negedge clk); chk(busy == q0, "WAI: the bus is not idle");
        irq_n = 0; repeat (100 * div) @(negedge clk); chk(ram[16'h20] == 8'h5A && ram[16'h10] == 1, "WAI, I clear: handler and then the next instruction");
        // WAI, I set: goes on without the handler
        init; put(8'h78); put(8'hA9); put(8'h5A); put(8'hCB); put(8'h85); put(8'h20); put(8'h80); put(8'hFE); ram[16'h20] = 0;
        go(100); chk(ram[16'h20] == 0, "WAI, I set, does not wait"); irq_n = 0; repeat (100 * div) @(negedge clk); chk(ram[16'h20] == 8'h5A && ram[16'h10] == 0, "WAI, I set: goes on, no handler");
        // WAI with the interrupt there already
        init; put(8'h78); put(8'hCB); put(8'hA9); put(8'h77); put(8'h85); put(8'h20); put(8'h80); put(8'hFE); ram[16'h20] = 0; irq_n = 0; go(100); chk(ram[16'h20] == 8'h77, "WAI with a pending interrupt hangs");
        // D: main adds in decimal, the handler in binary
        init; put(8'hF8); put(8'h58); put(8'hCB); put(8'hA9); put(8'h09); put(8'h18); put(8'h69); put(8'h01); put(8'h85); put(8'h21); put(8'h80); put(8'hFE);
        go(40); irq_n = 0; repeat (120 * div) @(negedge clk); chk(ram[16'h13] == 8'h0A && !ram[16'h11][3], "D is not cleared by an interrupt"); chk(ram[16'h12][3] && ram[16'h21] == 8'h10, "D does not come back");
        // D right after SED, CLD, PLP: 09 + 01
        init; put(8'hD8); put(8'h18); put(8'hA9); put(8'h09); put(8'hF8); put(8'h69); put(8'h01); put(8'h85); put(8'h21); put(8'h18); put(8'hA9); put(8'h09); put(8'hD8); put(8'h69); put(8'h01); put(8'h85); put(8'h22);
        put(8'hA9); put(8'h3C); put(8'h48); put(8'hA9); put(8'h09); put(8'h28); put(8'h69); put(8'h01); put(8'h85); put(8'h23); put(8'h80); put(8'hFE); go(150);
        chk(ram[16'h21] == 8'h10, "SED, ADC"); chk(ram[16'h22] == 8'h0A, "CLD, ADC"); chk(ram[16'h23] == 8'h10, "PLP, ADC");
        // reset in the middle of SED SED SED ... (a crash): the memory check of the X16 ROM (HW FAULT B0) must give $55
        for (i = 0; i < 6; i = i + 1) begin : rs integer p; p = i;
          init; for (i = 16'h200; i < 16'h300; i = i + 1) ram[i] = 8'hF8; go(30); repeat (p) @(negedge clk); reset = 1; repeat (4) @(negedge clk); n = 16'h200;
          put(8'h78); put(8'hA9); put(8'h55); put(8'h85); put(8'h02); put(8'h0A); put(8'h45); put(8'h02); put(8'hE6); put(8'h02); put(8'h65); put(8'h02); put(8'h85); put(8'h24); put(8'h80); put(8'hFE); ram[16'h24] = 0;
          go(80); chk(ram[16'h24] == 8'h55, "D survives a reset (HW FAULT B0)"); i = p; end
        // B: a line that is down for a few cycles only
        for (i = 1; i < 9; i = i + 1) begin : pl integer p; p = i;
          init; put(8'h58); put(8'h80); put(8'hFE); go(40); pulse = p; c = 0; irq_n = 0; repeat (100 * div) @(negedge clk); chk(ram[16'h10] == 0 || !ram[16'h12][4], "an interrupt looks like a BRK"); i = p; end
        init; put(8'h00); put(8'hEA); put(8'h80); put(8'hFE); go(100); chk(ram[16'h10] == 1 && ram[16'h12][4], "BRK without B"); chk(nvec == 4, "BRK: two vector reads (and two at reset)");
        init; put(8'hAD); put(8'hFE); put(8'hFF); put(8'h80); put(8'hFE); go(60); chk(nvec == 2, "a read of FFFE looks like a vector pull");
        // devices
        acc(8'h9D, 3, 16'h9F20, 3, 0, 1, "STA abs,X"); acc(8'h9E, 3, 16'h9F20, 3, 0, 1, "STZ abs,X"); acc(8'h99, 3, 16'h9F20, 3, 0, 1, "STA abs,Y"); acc(8'h91, 2, 16'h9F20, 3, 0, 1, "STA (zp),Y");
        acc(8'hBD, 3, 16'h9F20, 3, 1, 0, "LDA abs,X"); acc(8'hB1, 2, 16'h9F20, 3, 1, 0, "LDA (zp),Y"); acc(8'hBD, 3, 16'h9FE3, 8'h40, 0, 0, "LDA abs,X into $A0xx"); acc(8'hB9, 3, 16'h9FE3, 8'h40, 0, 0, "LDA abs,Y into $A0xx");
        acc(8'h9D, 3, 16'h9FE3, 8'h40, 0, 0, "STA abs,X into $A0xx"); acc(8'h91, 2, 16'h9FE3, 8'h40, 0, 0, "STA (zp),Y into $A0xx"); acc(8'hB1, 2, 16'h9FE3, 8'h40, 0, 0, "LDA (zp),Y into $A0xx"); acc(8'hFE, 3, 16'h9FE3, 8'h40, 0, 0, "INC abs,X into $A0xx");
      end
      if (sel) tn = tn + 10000; else sel = 1;
    end
    if (bad == 0) $display("PASS (%0d checks)", tn - 10000); else $display("FAIL (%0d bad)", bad); $finish(0);
  end
endmodule
