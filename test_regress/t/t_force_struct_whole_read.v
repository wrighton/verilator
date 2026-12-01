// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An unpacked struct read as a whole while a member much smaller than it, or not of its type,
// is forced: the force of the member applies to the member only (the read used to take the
// member's forced value for the whole struct, reading beyond it)

module t;
  typedef struct {logic [7:0] x;} in_t;
  typedef struct {
    logic [7:0] a;
    in_t inner;
    logic [1048575:0] big;
  } st_t;

  typedef struct {
    logic [7:0] a;
    string str;
  } str_t;

  st_t copy;
  st_t s;
  in_t fi;
  str_t scopy;
  str_t ss;
  str_t fss;
  logic [7:0] fa;

  initial begin
    s.a = 8'h11;
    s.inner.x = 8'h12;
    s.big = '0;
    s.big[1048575] = 1'b1;
    fi.x = 8'h66;
    ss.a = 8'h01;
    ss.str = "orig";
    fss.a = 8'h21;
    fss.str = "forced";
    fa = 8'h77;
    #1;
    force s.inner = fi;
    force ss.a = fa;
    #1;
    scopy = ss;
    `checkh(scopy.a, 8'h77);
    if (scopy.str != "orig") $stop;
    force ss = fss;
    #1;
    scopy = ss;
    `checkh(scopy.a, 8'h21);
    if (scopy.str != "forced") $stop;
    force ss.a = fa;
    #1;
    scopy = ss;
    `checkh(scopy.a, 8'h77);
    if (scopy.str != "forced") $stop;
    copy = s;
    `checkh(copy.a, 8'h11);
    `checkh(copy.inner.x, 8'h66);
    `checkh(copy.big[1048575], 1'b1);
    `checkh(copy.big[0], 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
