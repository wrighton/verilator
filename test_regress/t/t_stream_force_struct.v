// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A force or procedural continuous assignment of a stream to an unpacked structure (IEEE 1800-2023
// 10.6, 11.4.14)
module t;
  typedef struct {
    logic [3:0] a;
    logic [3:0] b;
  } us_t;
  typedef struct {
    logic [3:0] a;
    logic [3:0] arr[2];
  } sa_t;

  initial begin
    begin
      // A force follows its stream
      us_t s;
      logic [7:0] v;
      v = 8'h5a;
      force s = {>>{v}};
      #1;
      `checkh(s.a, 4'h5);
      `checkh(s.b, 4'ha);
      v = 8'h3c;
      #1;
      `checkh(s.a, 4'h3);
      `checkh(s.b, 4'hc);
      release s;
    end
    begin
      // Also of a '<<' stream
      us_t s;
      logic [7:0] v;
      v = 8'h5a;
      force s = {<<4{v}};
      #1;
      `checkh(s.a, 4'ha);
      `checkh(s.b, 4'h5);
      release s;
    end
    begin
      // A procedural continuous assignment
      us_t s;
      logic [7:0] v;
      v = 8'h5a;
      // verilator lint_off IEEEMAYDEPRECATE
      assign s = {>>{v}};
      #1;
      `checkh(s.a, 4'h5);
      `checkh(s.b, 4'ha);
      deassign s;
      // verilator lint_on IEEEMAYDEPRECATE
    end
    begin
      // Also of a structure with an unpacked array member
      sa_t s;
      logic [11:0] v;
      v = 12'h523;
      // verilator lint_off IEEEMAYDEPRECATE
      assign s = {>>{v}};
      // verilator lint_on IEEEMAYDEPRECATE
      #1;
      `checkh(s.a, 4'h5);
      `checkh(s.arr[0], 4'h2);
      `checkh(s.arr[1], 4'h3);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
