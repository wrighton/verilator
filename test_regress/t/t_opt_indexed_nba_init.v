// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A bank of single-bit always_ff processes resetting vectors of different
// widths, with random initial values, compared every cycle with a serial model

module t (
    input clk
);

  int cyc = 0;
  logic [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire rst = cyc < 2;
  wire [5:0] idx = crc[5:0];
  wire en = crc[6];
  wire d = crc[7];

  // Not folded: the upper half of 'wide' is never written
  logic [63:0] narrow;
  logic [127:0] wide;
  for (genvar j = 0; j < 64; ++j) begin : g_lane
    always_ff @(posedge clk) begin
      if (rst) begin
        narrow[j] <= 1'b0;
        wide[j] <= 1'b0;
      end
      else if (en && idx == j) narrow[j] <= d;
    end
  end

  logic [63:0] narrow_ref;
  always_ff @(posedge clk) begin
    if (rst) narrow_ref <= '0;
    else if (en) narrow_ref[idx] <= d;
  end

  logic [63:0] wide_hi;
  initial wide_hi = wide[127:64];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc >= 2) begin
      `checkh(narrow, narrow_ref);
      `checkh(wide, {wide_hi, 64'h0});
    end
    `checkh(wide[127:64], wide_hi);
    if (cyc == 100) begin
      `checkd(wide_hi != 0, 1'b1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
