// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An associative array, or a fixed-size array of resizable ones, named by many constraints has
// its elements recorded once per randomize(), however many constraints name it

localparam int N_KEYS = 100000;
localparam int N_FIXED = 1000;

class Many;
  rand bit [6:0] arr[int];
  constraint c0 {arr[0] < 7'd100;}
  constraint c1 {arr[1] < 7'd100;}
  constraint c2 {arr[2] < 7'd100;}
  constraint c3 {arr[3] < 7'd100;}
  constraint c4 {arr[4] < 7'd100;}
  constraint c5 {arr[5] < 7'd100;}
  constraint c6 {arr[6] < 7'd100;}
  constraint c7 {arr[7] < 7'd100;}
  constraint c8 {arr[8] < 7'd100;}
  constraint c9 {arr[9] < 7'd100;}
  constraint c10 {arr[10] < 7'd100;}
  constraint c11 {arr[11] < 7'd100;}
  constraint c12 {arr[12] < 7'd100;}
  constraint c13 {arr[13] < 7'd100;}
  constraint c14 {arr[14] < 7'd100;}
  constraint c15 {arr[15] < 7'd100;}
endclass

class ManyFixed;
  rand bit [6:0] fa[2][int];
  rand bit [6:0] fd[2][];
  constraint c0 {fa[1][0] < 7'd100; fd[1][0] < 7'd100;}
  constraint c1 {fa[1][1] < 7'd100; fd[1][1] < 7'd100;}
  constraint c2 {fa[1][2] < 7'd100; fd[1][2] < 7'd100;}
  constraint c3 {fa[1][3] < 7'd100; fd[1][3] < 7'd100;}
  constraint c4 {fa[1][4] < 7'd100; fd[1][4] < 7'd100;}
  constraint c5 {fa[1][5] < 7'd100; fd[1][5] < 7'd100;}
  constraint c6 {fa[1][6] < 7'd100; fd[1][6] < 7'd100;}
  constraint c7 {fa[1][7] < 7'd100; fd[1][7] < 7'd100;}
  constraint c8 {fa[1][8] < 7'd100; fd[1][8] < 7'd100;}
  constraint c9 {fa[1][9] < 7'd100; fd[1][9] < 7'd100;}
  constraint c10 {fa[1][10] < 7'd100; fd[1][10] < 7'd100;}
  constraint c11 {fa[1][11] < 7'd100; fd[1][11] < 7'd100;}
  constraint c12 {fa[1][12] < 7'd100; fd[1][12] < 7'd100;}
  constraint c13 {fa[1][13] < 7'd100; fd[1][13] < 7'd100;}
  constraint c14 {fa[1][14] < 7'd100; fd[1][14] < 7'd100;}
  constraint c15 {fa[1][15] < 7'd100; fd[1][15] < 7'd100;}
endclass

module t;
  initial begin
    automatic Many many = new;
    longint recorded;
    int ok;
    for (int i = 0; i < N_KEYS; ++i) many.arr[i] = 7'd100;
    repeat (2) begin
`ifdef VERILATOR
      recorded = $c64("VlRandomizerState::arrayElemsRecorded()");
`endif
      ok = many.randomize();
      `checkd(ok, 1);
`ifdef VERILATOR
      `checkd($c64("VlRandomizerState::arrayElemsRecorded()") - recorded, longint'(N_KEYS));
`endif
      for (int i = 0; i < 16; ++i) `checkd(many.arr[i] < 7'd100, 1'b1);
    end
    begin
      automatic ManyFixed many_fixed = new;
      for (int k = 0; k < 2; ++k) begin
        for (int i = 0; i < N_FIXED; ++i) many_fixed.fa[k][i] = 7'd100;
        many_fixed.fd[k] = new[N_FIXED];
      end
`ifdef VERILATOR
      recorded = $c64("VlRandomizerState::arrayElemsRecorded()");
`endif
      ok = many_fixed.randomize();
      `checkd(ok, 1);
`ifdef VERILATOR
      `checkd($c64("VlRandomizerState::arrayElemsRecorded()") - recorded, longint'(4 * N_FIXED));
`endif
      for (int i = 0; i < 16; ++i) begin
        `checkd(many_fixed.fa[1][i] < 7'd100, 1'b1);
        `checkd(many_fixed.fd[1][i] < 7'd100, 1'b1);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
