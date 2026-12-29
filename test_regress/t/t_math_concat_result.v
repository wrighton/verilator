// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

// A word of a wide concatenation that has the result of an operator at its top bit. C++ gives the
// result the type bool, which becomes a signed int, so the word must not sign-extend.

// The result, 4 more that are 1, and constants, with the word not at a bound of the whole
`define CONC(top) {{(top), (a[3] == b[3]), (a[2] == b[2]), (a[1] == b[1]), (a[0] == b[0]), 27'h5}, 38'h15}
`define DUE {5'h1f, 27'h5, 38'h15}

module t (
    input clk
);
  int cyc = 0;
  logic [4:0] a, b;
  logic [39:0] wide_a, wide_b;
  logic signed [4:0] signed_a, signed_b;
  logic sel;
  real real_a;
  string string_a;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    a <= cyc[4:0];
    b <= cyc[5] ? cyc[4:0] : ~cyc[4:0];
    signed_a <= cyc[4:0];
    signed_b <= cyc[5] ? cyc[4:0] : ~cyc[4:0];
    wide_a <= {cyc[4:0], 35'd9};
    wide_b <= {cyc[5] ? cyc[4:0] : ~cyc[4:0], 35'd9};
    sel <= cyc[1];
    real_a <= real'(cyc[4:0]);
    string_a <= cyc[0] ? "a" : "b";
    if (cyc > 1 && a == b) begin
      // A narrow value
      if ({{a == b, a >= b, 30'h0} >> b} !== {2'h3, 30'h0} >> b) `stop;
      if (`CONC(a[4] == b[4]) !== `DUE) `stop;
      if (`CONC(a[4] != !b[4]) !== `DUE) `stop;
      if (`CONC(a >= b) !== `DUE) `stop;
      if (`CONC(a <= b) !== `DUE) `stop;
      if (`CONC(signed_a <= signed_b) !== `DUE) `stop;
      if (`CONC(signed_a >= signed_b) !== `DUE) `stop;
      if (`CONC(wide_a == wide_b) !== `DUE) `stop;
      if (`CONC(sel ? a[4] == b[4] : wide_a == wide_b) !== `DUE) `stop;
      if (`CONC(a[4] == b[4] || sel) !== `DUE) `stop;
      if ((|a) && `CONC((|a) && (|b)) !== `DUE) `stop;
      if ((|a) && `CONC(|a) !== `DUE) `stop;
      if ((&a) && `CONC(&a) !== `DUE) `stop;
      if ((^a) && `CONC(^a) !== `DUE) `stop;
      if ((a == 0) && `CONC(!(|a)) !== `DUE) `stop;
      if ((a == 0) && `CONC(real_a == 0.0) !== `DUE) `stop;
      if ((a < 9) && `CONC(real_a < 9.0) !== `DUE) `stop;
      if ((a > 9) && `CONC(a > 9) !== `DUE) `stop;
      if (a[0] && `CONC(string_a == "a") !== `DUE) `stop;
      if ($onehot(a) && `CONC($onehot(a)) !== `DUE) `stop;
      if ($onehot0(a) && `CONC($onehot0(a)) !== `DUE) `stop;
      // Conditional operators have the type of their values, not of their condition
      if ({{(sel ? a[4] == b[4] : a[4] != b[4]), (sel ? a[3] == b[3] : a[3] != b[3]),
            (sel ? a[2] == b[2] : a[2] != b[2]), (sel ? a[1] == b[1] : a[1] != b[1]),
            (sel ? a[0] == b[0] : a[0] != b[0]), 27'h5}, 38'h15}
          !== {{5{sel}}, 27'h5, 38'h15}) `stop;
      case (`CONC(a == b))
        `DUE: ;
        default: `stop;
      endcase
      // Constants that are single bits
      if ({(a[4] == b[4]), (a[3] == b[3]), (a[2] == b[2]), (a[1] == b[1]), (a[0] == b[0]),
           1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1,
           1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1,
           1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1,
           1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1,
           1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1} !== 70'h3f_ffffffff_ffffffff) `stop;
    end
    if (cyc == 70) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
