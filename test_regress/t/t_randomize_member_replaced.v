// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// randomize() after the object of a rand class handle member, registered by an earlier call,
// is replaced or the handle set to null, and the object is deleted: its variables are not
// written, and those of the object the handle now refers to are solved (IEEE 1800-2023 18.4)

class Inner;
  rand bit [6:0] x;
  constraint c_in {x > 7'd100;}
endclass

class Outer;
  rand Inner inner;
  rand bit [3:0] len;
  constraint c {len < 4'd8;}
  function new;
    inner = new;
  endfunction
endclass

class Elem;
  rand Inner h;
  rand bit [3:0] y;
  function new;
    h = new;
  endfunction
endclass

class Holder;
  rand Elem a[2];
  constraint c {foreach (a[i]) a[i].y < 4'd8;}
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

module t;
  initial begin
    automatic Outer o = new;
    automatic Outer r = new;
    automatic Holder hd = new;
    int ok;

    // Set to null; the object is deleted
    ok = o.randomize();
    `checkd(ok, 1);
    `checkd(o.inner.x > 100, 1);
    o.inner = null;
    #1;
    repeat (4) begin
      ok = o.randomize();
      `checkd(ok, 1);
      `checkd(o.len < 8, 1);
    end
    // Set again
    o.inner = new;
    o.inner.x = 7'd3;
    repeat (4) begin
      ok = o.randomize();
      `checkd(ok, 1);
      `checkd(o.inner.x > 100, 1);
    end

    // Replaced; the old object is deleted
    ok = r.randomize();
    `checkd(ok, 1);
    r.inner = new;
    r.inner.x = 7'd3;
    #1;
    repeat (4) begin
      ok = r.randomize();
      `checkd(ok, 1);
      `checkd(r.inner.x > 100, 1);
    end

    // Through the objects of a rand handle array: a member set to null, an object replaced
    ok = hd.randomize();
    `checkd(ok, 1);
    hd.a[0].h = null;
    hd.a[1] = new;
    hd.a[1].h.x = 7'd3;
    #1;
    repeat (4) begin
      ok = hd.randomize();
      `checkd(ok, 1);
      `checkd(hd.a[1].h.x > 100, 1);
      foreach (hd.a[i]) `checkd(hd.a[i].y < 8, 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
