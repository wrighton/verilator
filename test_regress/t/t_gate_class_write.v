// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Inner;
  int cnt = 0;
endclass

class Obj;
  int cnt = 0;
  Inner inner = new;
  event e;
endclass

interface ifc_t;
  int cnt = 0;
endinterface

module t;
  logic clk = 1'b0;
  always #5 clk = ~clk;

  // Processes whose only effect is a write through a class handle, or triggering an event
  // through one, are kept, though nothing reads the handles they write through
  Obj blk;
  Obj nba;
  Obj nest;
  Obj arr[2];
  int sel;
  Obj fire1;
  Obj fire2;
  always @(posedge clk) begin
    if (blk != null) blk.cnt = blk.cnt + 1;
  end
  always @(posedge clk) nba.cnt <= nba.cnt + 1;
  always @(posedge clk) nest.inner.cnt <= nest.inner.cnt + 1;
  always @(posedge clk) arr[sel].cnt = arr[sel].cnt + 1;
  always @(posedge clk) begin
    if (fire1 != null) begin
      ->fire1.e;
    end
  end
  always @(posedge clk) ->fire2.e;

  // Likewise for a process whose only effect is a write through a virtual interface
  ifc_t ifcs[2] ();
  virtual ifc_t vifs[2];
  int vsel;
  initial begin
    vsel = 1;
    vifs[vsel] = ifcs[1];
    vifs[vsel].cnt = 3;
  end

  // A process only reading through a class handle is removed
  Obj src;
  int unused_copy;
  always @(posedge clk) unused_copy = src.cnt;

  // The objects as read through other handles
  Obj r_blk;
  Obj r_nba;
  Obj r_nest;
  Obj r_arr;
  Obj r_fire1;
  Obj r_fire2;
  int fire1_wakes = 0;
  int fire2_wakes = 0;
  int checks = 0;
  initial begin
    Obj o;
    o = new;
    blk = o;
    r_blk = o;
    o = new;
    nba = o;
    r_nba = o;
    o = new;
    nest = o;
    r_nest = o;
    sel = 1;
    o = new;
    arr[sel] = o;
    r_arr = o;
    o = new;
    fire1 = o;
    r_fire1 = o;
    o = new;
    fire2 = o;
    r_fire2 = o;
    src = new;
    fork
      forever begin
        @(r_fire1.e);
        fire1_wakes += 1;
      end
      forever begin
        @(r_fire2.e);
        fire2_wakes += 1;
      end
    join_none
  end
  // Each process has run once per rising edge by the falling edge after it
  always @(negedge clk) begin
    automatic int edges = int'($time / 10);
    `checkd(r_blk.cnt, edges);
    `checkd(r_nba.cnt, edges);
    `checkd(r_nest.inner.cnt, edges);
    `checkd(r_arr.cnt, edges);
    `checkd(fire1_wakes, edges);
    `checkd(fire2_wakes, edges);
    `checkd(ifcs[1].cnt, 3);
    checks += 1;
    if (checks == 4) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
