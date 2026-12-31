// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An index that folds to a constant with X's selects nothing (IEEE 1800-2023 7.4.6, 11.5.1)

module t;
  localparam logic [23:0] P = 24'hfffff0;
  logic [15:0] v;
  logic [3:0][7:0] arr;
  logic a;
  logic b;
  logic c;
  logic [2:0] d;
  logic [7:0] e;
  logic [15:0] f;

  // verilator lint_off SELRANGE
  initial begin
    v = '1;
    arr = '1;
    f = 16'h55aa;
    #1;
    // P[72] is X
    a = P[{1'(P[72]), 4'd5}];
    b = v[{1'(P[72]), 3'd1}];
    c = v[4'd7/4'd0];
    d = v[{1'(P[72]), 3'd1}+:3];
    e = arr[{1'(P[72]), 1'd1}];
    f[{1'(P[72]), 3'd1}] = 1'b0;
    #1;
    `checkh(a, 1'b0);
    `checkh(b, 1'b0);
    `checkh(c, 1'b0);
    `checkh(d, 3'd0);
    `checkh(e, 8'd0);
    `checkh(f, 16'h55aa);
    // In range
    `checkh(P[{1'(P[0]), 4'd5}], 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
  // verilator lint_on SELRANGE
endmodule
