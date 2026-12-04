// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Objects seeded alike draw the same dist values, whatever other random calls come between,
// also for the draws of weights summing to more than 2^64, of a range of all 2^64 values of
// state bounds, and of a range of all 2^64 values of constant bounds (IEEE 1800-2023 18.14)

class WideSum;
  rand bit [63:0] x;
  constraint c {
    x dist {
      [64'h0 : 64'hffff_ffff_ffff_fffe] := 1,
      64'hffff_ffff_ffff_ffff := 64'hffff_ffff_ffff_ffff
    };
  }
endclass

class StateFull;
  rand bit [63:0] x;
  bit [63:0] lo_val = 0, hi_val = '1;
  constraint c {
    x dist {
      [lo_val : hi_val] :/ 3,
      64'd5 := 1
    };
  }
endclass

class ConstFull;
  rand bit [63:0] x;
  constraint c {
    x dist {
      [64'h0 : 64'hffff_ffff_ffff_ffff] :/ 3,
      64'd5 := 1
    };
  }
endclass

module t;
  initial begin
    automatic WideSum w1 = new, w2 = new;
    automatic StateFull s1 = new, s2 = new;
    automatic ConstFull c1 = new, c2 = new;
    int ok1, ok2;
    int high;
    w1.srandom(5);
    w2.srandom(5);
    s1.srandom(9);
    s2.srandom(9);
    c1.srandom(11);
    c2.srandom(11);
    high = 0;
    repeat (20) begin
      ok1 = w1.randomize();
      void'($urandom);
      ok2 = w2.randomize();
      `checkd(ok1, 1);
      `checkd(ok2, 1);
      `checkd(w1.x, w2.x);
      ok1 = s1.randomize();
      void'($urandom);
      ok2 = s2.randomize();
      `checkd(ok1, 1);
      `checkd(ok2, 1);
      `checkd(s1.x, s2.x);
      if (s1.x[63]) ++high;
      ok1 = c1.randomize();
      void'($urandom);
      ok2 = c2.randomize();
      `checkd(ok1, 1);
      `checkd(ok2, 1);
      `checkd(c1.x, c2.x);
    end
    // The range is drawn about 3/4 of the time, half of its values with the top bit set
    if (high < 2) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
