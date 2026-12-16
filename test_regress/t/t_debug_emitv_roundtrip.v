// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package p;
  typedef struct {
    logic x;
    logic y;
  } S;
endpackage

module t;
  // Of the same name as the package's, with the members reversed
  typedef struct {
    logic y;
    logic x;
  } S;
  typedef struct packed {
    logic \a-b ;
    logic \default ;
  } E;

  p::S ps;
  E e;
  int rb[1:0];
  int ua[0:1];

  initial begin
    rb = '{5, 6};
    // Printed as written before width, and as converted after, then read back (see .py)
    ps = p::S'{x: 1, y: 0};
    e = '{\a-b : 1, \default : 0};
    ua = rb;
    `checkh(ps.x, 1'b1);
    `checkh(ps.y, 1'b0);
    `checkh(e, 2'b10);
    `checkh(ua[0], 5);
    `checkh(ua[1], 6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
