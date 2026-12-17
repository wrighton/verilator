// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A bank of single-bit always_ff processes with intra-assignment delays,
// compared every cycle with a serial model

module t;

  logic clk = 1'b0;
  always #5 clk = ~clk;

  int cyc = 0;
  logic [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire rst = cyc < 2;
  wire [5:0] idx = crc[5:0];
  wire en = crc[6];
  wire d = crc[7];

  // Folded
  logic [63:0] plain;
  for (genvar j = 0; j < 64; ++j) begin : g_plain
    always_ff @(posedge clk) begin
      if (rst) plain[j] <= 1'b0;
      else if (en && idx == j) plain[j] <= d;
    end
  end

  // Not folded: delayed update
  logic [63:0] delayed;
  for (genvar j = 0; j < 64; ++j) begin : g_delayed
    always_ff @(posedge clk) begin
      if (rst) delayed[j] <= 1'b0;
      else if (en && idx == j) delayed[j] <= #3 d;
    end
  end

  logic [63:0] plain_ref;
  logic [63:0] delayed_ref;
  always_ff @(posedge clk) begin
    if (rst) begin
      plain_ref <= '0;
      delayed_ref <= '0;
    end
    else if (en) begin
      plain_ref[idx] <= d;
      delayed_ref[idx] <= #3 d;
    end
  end

  // Also compare after the nonblocking updates but before the delayed ones
  always @(posedge clk) begin
    #2;
    `checkh(plain, plain_ref);
    `checkh(delayed, delayed_ref);
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    `checkh(plain, plain_ref);
    `checkh(delayed, delayed_ref);
    if (cyc == 200) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
