// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Methods of the same name in many classes, each called from its own process

class Base;
  int n = 0;
  virtual task wait_one();
    #1;
    ++n;
  endtask
endclass

class Spec #(
    int I = 0
) extends Base;
  virtual task wait_one();
    #(I % 2 + 1);
    ++n;
  endtask
endclass

module t #(
    parameter int Size = 4
);
  Base objs[Size];
  int done = 0;
  int n_done = 0;
  always @(done)++n_done;
  for (genvar i = 0; i < Size; ++i) begin : gen_obj
    initial begin
      automatic Spec #(i) obj = new;
      objs[i] = obj;
      #1 objs[i].wait_one();
      ++done;
    end
  end

  initial begin
    #10;
    foreach (objs[i]) `checkd(objs[i].n, 1);
    `checkd(done, Size);
    `checkd(n_done, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
