// DESCRIPTION: Verilator: Verilog Test module
//
// Disables by paths through instances of named blocks and a task of one module, the blocks nested
// and not, and one under an unnamed block, each disabling the block or task of the instance its
// path names
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module m;
  int n = 0;
  int k = 0;
  int kt = 0;
  task automatic tk();
    #10 kt = 1;
  endtask
  initial tk();
  int nb = 0;
  initial begin : a
    begin
      begin : b
        #10 nb = 1;
      end
    end
  end
  initial begin : outer
    begin : inner
      #10 n = 1;
    end
    #10 k = 1;
  end
endmodule

module t;
  m u1 ();
  m u2 ();
  m u3 ();
  m u4 ();
  initial begin
    #1;
    disable u1.outer.inner;
    disable u2.outer;
    disable u4.outer.inner;
    disable u3.tk;
    disable u2.a.b;
    #30;
    `checkh(u1.n, 0);
    `checkh(u1.k, 1);
    `checkh(u2.n, 0);
    `checkh(u2.k, 0);
    `checkh(u3.n, 1);
    `checkh(u3.k, 1);
    `checkh(u4.n, 0);
    `checkh(u4.k, 1);
    `checkh(u1.kt, 1);
    `checkh(u2.kt, 1);
    `checkh(u3.kt, 0);
    `checkh(u4.kt, 1);
    `checkh(u1.nb, 1);
    `checkh(u2.nb, 0);
    `checkh(u3.nb, 1);
    `checkh(u4.nb, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
