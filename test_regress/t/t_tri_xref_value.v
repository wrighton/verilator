// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='b%x exp='b%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A net of another module read through a hierarchical reference carries its high impedance into
// the nets it drives (IEEE 1800-2023 6.5, 6.6.3)
module t (
    input clk
);
  integer cyc = 0;
  logic [3:0] lfsr = 4'b1011;
  wire en = lfsr[0];
  wire a = lfsr[1];
  sub s (
      .en(en),
      .a(a)
  );
  wand w_and;
  assign w_and = s.tz;
  assign w_and = 1'b1;
  wor w_or;
  assign w_or = s.tz;
  assign w_or = 1'b0;
  wand [1:0] w_bit;
  assign w_bit[0] = s.tz;
  assign w_bit[0] = 1'b1;
  assign w_bit[1] = 1'b1;
  wire single = s.tz;
  wire multi;
  assign multi = s.tz;
  assign multi = 1'b1;

  always @(posedge clk) begin
    `checkb(w_and, en ? a : 1'b1);
    `checkb(w_or, en ? a : 1'b0);
    `checkb(w_bit, {1'b1, en ? a : 1'b1});
    `checkb(single === 1'bz, !en);
    if (en) `checkb(single, a);
    if (!en || a) `checkb(multi, 1'b1);
    cyc <= cyc + 1;
    lfsr <= {lfsr[2:0], lfsr[3] ^ lfsr[2]};
    if (cyc == 30) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

module sub (
    input logic en,
    input logic a
);
  wire tz = en ? a : 1'bz;
endmodule
