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

// verilator lint_off WIDTHEXPAND
// verilator lint_off NONSTD

// An untyped pattern with a default key as an operand of a conditional item of a queue concatenation takes the type of
// the other, signed, operand and is one element (IEEE 1800-2023 10.9, 10.10), also after a timing
// control

typedef logic signed [1:0][3:0] sa_t;
typedef logic signed [7:0] s8_t;

module t;
  logic [32:0] q[$];
  int r[$];
  bit c;

  initial begin
    c = 1'b1;
    q = {33'h1};
    r = {1};
    #1;
    r = {c ? s8_t'{default: 1'b1} : '{default: 1'b1}, r};
    `checkd(r.size(), 2);
    `checkd(r[0], -1);
    // In conditionals of such conditionals, each takes the type beside it
    begin
      int iq[$];
      bit s;
      s = 1'b0;
      iq = {
        9,
        s ? (c ? s8_t
'{default: 1'b1}
        :
        '{7: 1'b1, default: 1'b0}
        ) : (c ? sa_t
'{4'h8, 4'h1}
        :
        '{4'h8, 4'h2}
        )
      };
      `checkd(iq.size(), 2);
      `checkd(iq[1], -127);
    end
    // Beside a pattern of a type reference
    begin
      s8_t model;
      int tq[$];
      tq = {c ? type (model) '{default: 1'b1} : '{7: 1'b1, default: 1'b0}, 5};
      `checkd(tq.size(), 2);
      `checkd(tq[0], -1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
