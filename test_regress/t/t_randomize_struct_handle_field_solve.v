// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constraint reading a member through a class handle in a rand unpacked struct is solved with
// the object holding the struct; through a null handle randomize() fails, also when called again
// with the same constraints

class Obj;
  rand bit [3:0] x;
endclass

typedef struct {rand Obj h;} st_t;

class Holder;
  rand st_t s;
  rand bit [3:0] k;
  constraint c_s {
    s.h.x == k;
    k == 4'd7;
  }
endclass

module t;
  initial begin
    automatic Obj dummy = new;
    automatic Holder hn = new;
    automatic Holder hs = new;
    int ok;
    repeat (3) begin
      ok = hn.randomize();
      `checkd(ok, 0);
    end
    // With a rand_mode of the members of the object too
    dummy.x.rand_mode(0);
    hs.s.h = new;
    repeat (3) begin
      ok = hs.randomize();
      `checkd(ok, 1);
      `checkd(hs.s.h.x, 7);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
