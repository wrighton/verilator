// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Processes with output, run in the Active region because of the #0 below, triggered again in the
// same time step without executing their nonblocking assignments again. The update scheduled by
// the first run still happens in the NBA region.
module t;
  bit clk = 0;
  always #5 clk = ~clk;

  initial begin
    #0;
    $display("after #0");
  end

  // Test: triggered again by a second event in a later pass of the Active region
  logic late = 0;
  always @(posedge clk) late = 1;
  always @(negedge clk) late = 0;
  logic [6:0] q1 = 0, r1 = 0;
  logic c1_l = 0, l1_l = 0;
  always @(clk or late) begin
    if ((clk && !c1_l) || (late && !l1_l)) begin
      q1 <= q1 + 7'd1;
      r1 <= q1;
      if (q1 == 7'h7e) $display("wrapped");
    end
    c1_l = clk;
    l1_l = late;
  end

  // Test: triggered again after a #0 of the same time step
  logic late0 = 0;
  always @(posedge clk) begin
    #0;
    late0 = 1;
  end
  always @(negedge clk) late0 = 0;
  logic [6:0] q2 = 0;
  logic c2_l = 0, l2_l = 0;
  always @(clk or late0) begin
    if (clk && !c2_l) begin
      q2 <= q2 + 7'd1;
      if (q2 == 7'h7e) $display("wrapped");
    end
    c2_l = clk;
    l2_l = late0;
  end

  // Test: a blocking write of the variable between the two runs; the bits a part select does not
  // assign keep the value written
  logic l3 = 0, late3 = 0;
  always @(posedge clk) l3 = 1;
  always @(negedge clk) l3 = 0;
  logic [6:0] q3 = 0, w3 = 0;
  always @(posedge l3) begin
    q3 = w3;
    late3 = 1;
  end
  always @(negedge l3) late3 = 0;
  logic c3_l = 0, l3_l = 0;
  always @(clk or late3) begin
    if (clk && !c3_l) w3 <= w3 + 7'h11;
    if (late3 && !l3_l) q3[3:0] <= q3[3:0] + 4'h1;
    if (q3 == 7'h7f) $display("full");
    c3_l = clk;
    l3_l = late3;
  end

  initial begin
    int k;
    #2;
    for (k = 1; k <= 6; ++k) begin
      #10;
      `checkh(q1, 7'(k));
      `checkh(r1, 7'(k - 1));
      `checkh(q2, 7'(k));
      `checkh(w3, 7'(k * 'h11));
      `checkh(q3, 7'((k - 1) * 'h11 + 1));
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
