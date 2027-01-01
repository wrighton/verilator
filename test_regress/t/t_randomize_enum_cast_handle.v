// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A rand enum takes only its values (IEEE 1800-2023 6.19, 18.3), also when a constraint reads
// it under a cast of the same width, through a rand handle or directly

typedef enum bit [63:0] {
  E0 = 64'h0000_0000_0000_0003,
  E1 = 64'h0000_0001_0000_0000,
  E2 = 64'h8000_0000_0000_0005
} e64_t;
typedef bit [63:0] v_t;

class Leaf;
  rand e64_t a;
endclass

class WidthCast;
  rand Leaf lf;
  rand bit [63:0] x;
  function new;
    lf = new;
  endfunction
  constraint c {x == 64'(lf.a);}
endclass

class TypeCast;
  rand Leaf lf;
  rand bit [63:0] x;
  function new;
    lf = new;
  endfunction
  constraint c {x == v_t'(lf.a);}
endclass

class SignedCast;
  rand Leaf lf;
  function new;
    lf = new;
  endfunction
  constraint c {$signed(lf.a) != 0;}
endclass

class UnsignedCast;
  rand Leaf lf;
  function new;
    lf = new;
  endfunction
  constraint c {$unsigned(lf.a) != 0;}
endclass

class SignedCompare;
  rand Leaf lf;
  function new;
    lf = new;
  endfunction
  constraint c {$signed(lf.a) > 0;}
endclass

class OwnCast;
  rand e64_t a;
  rand bit [63:0] x;
  constraint c {x == 64'(a);}
endclass

module t;
  initial begin
    automatic WidthCast wc = new;
    automatic TypeCast tc = new;
    automatic SignedCast sc = new;
    automatic UnsignedCast uc = new;
    automatic SignedCompare sg = new;
    automatic OwnCast oc = new;
    int ok;
    repeat (20) begin
      ok = wc.randomize();
      `checkd(ok, 1);
      `checkd(wc.lf.a inside {E0, E1, E2}, 1'b1);
      `checkd(wc.x, 64'(wc.lf.a));
      ok = tc.randomize();
      `checkd(ok, 1);
      `checkd(tc.lf.a inside {E0, E1, E2}, 1'b1);
      ok = sc.randomize();
      `checkd(ok, 1);
      `checkd(sc.lf.a inside {E0, E1, E2}, 1'b1);
      ok = uc.randomize();
      `checkd(ok, 1);
      `checkd(uc.lf.a inside {E0, E1, E2}, 1'b1);
      ok = sg.randomize();
      `checkd(ok, 1);
      // E2 is negative as signed
      `checkd(sg.lf.a inside {E0, E1}, 1'b1);
      ok = oc.randomize();
      `checkd(ok, 1);
      `checkd(oc.a inside {E0, E1, E2}, 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
