// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// Many classes declaring a struct type the module holds, so their large headers are included by
// the module header
`define CLS(n) class C``n; typedef struct { int a; int b; } s_t; static int count; int vals[4]; function int bump(); ++count; vals[0] = count; return vals[0]; endfunction endclass
`define CLS10(n) `CLS(n``0) `CLS(n``1) `CLS(n``2) `CLS(n``3) `CLS(n``4) `CLS(n``5) `CLS(n``6) `CLS(n``7) `CLS(n``8) `CLS(n``9)
`define CLS100(n) `CLS10(n``0) `CLS10(n``1) `CLS10(n``2) `CLS10(n``3) `CLS10(n``4) `CLS10(n``5) `CLS10(n``6) `CLS10(n``7) `CLS10(n``8) `CLS10(n``9)
`define HOLD(n) p::C``n::s_t q``n[$];
`define HOLD10(n) `HOLD(n``0) `HOLD(n``1) `HOLD(n``2) `HOLD(n``3) `HOLD(n``4) `HOLD(n``5) `HOLD(n``6) `HOLD(n``7) `HOLD(n``8) `HOLD(n``9)
`define HOLD100(n) `HOLD10(n``0) `HOLD10(n``1) `HOLD10(n``2) `HOLD10(n``3) `HOLD10(n``4) `HOLD10(n``5) `HOLD10(n``6) `HOLD10(n``7) `HOLD10(n``8) `HOLD10(n``9)
`define USE(n) begin automatic p::C``n::s_t e; e.a = 1; q``n.push_back(e); sum += q``n[0].a; end
`define USE10(n) `USE(n``0) `USE(n``1) `USE(n``2) `USE(n``3) `USE(n``4) `USE(n``5) `USE(n``6) `USE(n``7) `USE(n``8) `USE(n``9)
`define USE100(n) `USE10(n``0) `USE10(n``1) `USE10(n``2) `USE10(n``3) `USE10(n``4) `USE10(n``5) `USE10(n``6) `USE10(n``7) `USE10(n``8) `USE10(n``9)
// verilog_format: on

package p;
  `CLS100(1)
  `CLS100(2)
  `CLS100(3)
endpackage

module t;
  `HOLD100(1)
  `HOLD100(2)
  `HOLD100(3)
  initial begin
    int sum;
    sum = 0;
    `USE100(1)
    `USE100(2)
    `USE100(3)
    `checkd(sum, 300);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
