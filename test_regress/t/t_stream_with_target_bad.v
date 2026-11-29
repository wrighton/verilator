// DESCRIPTION: Verilator: Verilog Test module
//
// A stream target 'with [...]' of a range outside its fixed-size array unpacks
// only the items within it, and is an error; a reversed or negative range, or a
// value without the bits of the range, is an error unpacking none; a bounded
// queue discards the items past its bound, with a warning
// (IEEE 1800-2023 7.10.5, 11.4.14.3, 11.4.14.4).
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

module t;
  byte unsigned arr[];
  byte unsigned fa[4];
  byte unsigned bq[$:2];
  int n;
  initial begin
    fa = '{0, 0, 0, 0};
    n = 3;
    {>>{fa with [n:n+1]}} = 16'h1122;  // Bad: index 4 outside fa
    `checkp(fa, "'{'h0, 'h0, 'h0, 'h11}");
    arr = '{1, 2};
    n = -1;
    {>>{arr with [n:0]}} = 16'h1122;  // Bad: negative index
    `checkp(arr, "'{'h1, 'h2}");
    n = 2;
    {>>{arr with [n:0]}} = 16'h1122;  // Bad: reversed
    `checkp(arr, "'{'h1, 'h2}");
    {>>{arr with [0:2]}} = 16'h1122;  // Bad: 16 bits for 3 items
    `checkp(arr, "'{'h1, 'h2}");
    bq = '{8'h1};
    {>>{bq with [2:3]}} = 16'h1122;  // Bad: index 3 past the bound of bq
    `checkp(bq, "'{'h1, 'h0, 'h11}");
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
