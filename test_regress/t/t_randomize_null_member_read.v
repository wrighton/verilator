// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Constraints of a holder reading members of rand member objects through handles it tests, while
// the handles are null or set; names of members and constraints of the form the merge of member
// objects' constraints uses do not change which constraints apply

class Inner;
  rand bit [7:0] v;
  constraint c_q {v < 8'd50;}
endclass

class Mid;
  rand Inner q;
  rand bit [7:0] w;
  constraint c_p {w < 8'd20;}
endclass

class Named;
  rand Mid p;
  rand Mid a__DT__b;
  rand bit [7:0] x;
  // Named like a merged constraint: applies whether p is null or not
  constraint x__DT__y {
    p == null -> x == 8'd5;
    p != null -> x == 8'd6;
  }
endclass

class Arrays;
  rand bit [7:0] arr[3];
  rand bit [7:0] v;
endclass

class ArrayHolder;
  rand Arrays q;
  rand bit [7:0] x;
  constraint c {
    q != null -> q.arr[1] == x;
    q != null -> q.v == x + 1;
    x < 8'd100;
  }
endclass

module t;
  initial begin
    automatic Named n = new;
    automatic ArrayHolder ah = new;
    int ok;
    repeat (10) begin
      ok = n.randomize();
      `checkd(ok, 1);
      `checkd(n.x, 5);
    end
    n.p = new;
    repeat (10) begin
      ok = n.randomize();
      `checkd(ok, 1);
      `checkd(n.x, 6);
      `checkd(n.p.w < 20, 1'b1);
    end
    n.a__DT__b = new;
    repeat (10) begin
      ok = n.randomize();
      `checkd(ok, 1);
      `checkd(n.a__DT__b.w < 20, 1'b1);
    end
    n.a__DT__b.q = new;
    n.p.q = new;
    repeat (10) begin
      ok = n.randomize();
      `checkd(ok, 1);
      `checkd(n.a__DT__b.q.v < 50 && n.p.q.v < 50, 1'b1);
    end
    repeat (10) begin
      ok = ah.randomize();
      `checkd(ok, 1);
      `checkd(ah.x < 100, 1'b1);
    end
    ah.q = new;
    repeat (10) begin
      ok = ah.randomize();
      `checkd(ok, 1);
      `checkd(ah.q.arr[1], ah.x);
      `checkd(ah.q.v, 8'(ah.x + 1));
    end
    ah.q = null;
    repeat (10) begin
      ok = ah.randomize();
      `checkd(ok, 1);
      `checkd(ah.x < 100, 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
