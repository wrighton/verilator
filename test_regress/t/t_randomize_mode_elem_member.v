// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// rand_mode(0) of a field of a member object of an object of a rand handle array, which a
// constraint of the containing object reads: the field keeps its value (IEEE 1800-2023 18.8),
// for that object only

class Item;
  rand bit [3:0] v;
endclass

class Elem;
  rand Item h;
  rand bit [3:0] w;
  // Read by the containing object's solve of the objects
  constraint c_w {w == h.v;}
  function new;
    h = new;
  endfunction
endclass

class Holder;
  rand Elem a[3];
  bit [3:0] lo = 4'd10;
  constraint c {foreach (a[i]) a[i].h.v > lo;}
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

module t;
  Holder hd;
  int ok;

  // Randomize with the fields of the objects named in frozen off at the given values
  task automatic check_frozen(bit [2:0] frozen, bit [3:0] val);
    foreach (hd.a[i]) begin
      hd.a[i].h.v.rand_mode(!frozen[i]);
      if (frozen[i]) hd.a[i].h.v = val + 4'(i);
    end
    repeat (8) begin
      ok = hd.randomize();
      `checkd(ok, 1);
      foreach (hd.a[i]) begin
        if (frozen[i]) `checkd(hd.a[i].h.v, val + 4'(i));
        `checkd(hd.a[i].h.v > 10, 1);
        `checkd(hd.a[i].w, hd.a[i].h.v);
      end
    end
  endtask

  initial begin
    bit [3:0] vs[3];
    bit [3:0] ws[3];
    hd = new;

    // First, middle, last, and two
    check_frozen(3'b001, 4'd12);
    check_frozen(3'b010, 4'd11);
    check_frozen(3'b100, 4'd12);
    check_frozen(3'b101, 4'd11);

    // A frozen value the constraint excludes: fails, and keeps the values
    hd.a[1].h.v.rand_mode(0);
    hd.a[1].h.v = 4'd3;
    foreach (hd.a[i]) begin
      vs[i] = hd.a[i].h.v;
      ws[i] = hd.a[i].w;
    end
    ok = hd.randomize();
    `checkd(ok, 0);
    foreach (hd.a[i]) begin
      `checkd(hd.a[i].h.v, vs[i]);
      `checkd(hd.a[i].w, ws[i]);
    end

    // All on again
    check_frozen(3'b000, 4'd0);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
