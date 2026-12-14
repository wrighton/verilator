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

// An untyped pattern as an operand of a conditional item of a queue concatenation takes the type of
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
    q = {c ? sa_t'{4'h9, 4'h9} : '{4'h4, 4'h2}, q};
    `checkd(q.size(), 2);
    `checkh(q[0], 33'h1ffffff99);
    `checkh(q[1], 33'h1);
    c = 1'b0;
    q = {q, c ? sa_t'{4'h9, 4'h9} : '{4'h8, 4'h2}};
    `checkd(q.size(), 3);
    `checkh(q[2], 33'h1ffffff82);
    // In conditionals of such conditionals, each takes the type beside it
    begin
      int iq[$];
      bit s;
      s = 1'b0;
      c = 1'b1;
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
    // Beside a pattern of a type reference, for a fixed-size target
    begin
      sa_t model;
      sa_t fq[2];
      c = 1'b0;
      fq = {sa_t'{4'h0, 4'h9}, c ? type (model) '{4'h8, 4'h1} : '{4'h8, 4'h2}};
      `checkd(int'(fq[1]), -126);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
