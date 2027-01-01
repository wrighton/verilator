// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t;
  typedef struct packed {
    logic [31:0] m0;
    logic [39:0] m1;
  } wide_t;

  wide_t dyns[3][];  // Not a power of two, so an index can be out of range
  wide_t queues[4:2][$];
  bit [71:0] twos[3][];
  int n;
  logic [31:0] y;
  logic clk = 0;
  logic [31:0] q;

  // An if with an else, which is a conditional expression when optimized
  always_ff @(posedge clk) begin
    if (n < 3) q <= dyns[n][0].m0;
    else q <= 32'h77;
  end

  initial begin
    foreach (dyns[i]) begin
      dyns[i] = new[2];
      dyns[i][0] = {32'h10 + 32'(i), 40'h123456789a};
      dyns[i][1] = {32'h20 + 32'(i), 40'h0};
    end
    foreach (queues[i]) queues[i].push_back({32'h30 + 32'(i), 40'hff});

    // Reads of a member, part or bit of a wide element, not evaluated if out of range
    n = 3;
    #1;
    y = n < 3 ? dyns[n][0].m0 : 32'h55;
    `checkh(y, 32'h55);
    if (n < 3) y = dyns[n][1].m0;
    else y = 32'h66;
    `checkh(y, 32'h66);
    y = 32'(n < 3 && dyns[n][0].m0[4]);
    `checkh(y, 32'h0);
    y = 32'(n >= 3 || dyns[n][0].m0[4]);
    `checkh(y, 32'h1);
    case (1'b1)
      n < 3: y = dyns[n][0].m0;
      default: y = 32'h88;
    endcase
    `checkh(y, 32'h88);
    clk = 1;
    #1;
    `checkh(q, 32'h77);
    clk = 0;
    n = 1;
    #1;
    y = n >= 2 ? queues[n][0].m0 : 32'h99;
    `checkh(y, 32'h99);

    // In range
    n = 2;
    #1;
    y = n < 3 ? dyns[n][0].m0 : 32'h55;
    `checkh(y, 32'h12);
    y = n < 3 ? 32'(dyns[n][0].m1[4+:8]) : 32'h55;
    `checkh(y, 32'h89);
    y = n >= 2 ? queues[n][0].m0 : 32'h99;
    `checkh(y, 32'h32);
    clk = 1;
    #1;
    `checkh(q, 32'h12);

    // Out of range without a check, so the default value
    foreach (twos[i]) begin
      twos[i] = new[1];
      twos[i][0] = '1;
    end
    n = 3;
    #1;
    y = twos[n][0][40+:32];
    `checkh(y, 32'h0);
    n = 2;
    #1;
    y = twos[n][0][40+:32];
    `checkh(y, 32'hffff_ffff);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
