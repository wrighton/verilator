// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkt(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0t exp=%0t\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An event assigned from an element of an event array selected out of range is no event
// (IEEE 1800-2023 7.4.6), so triggering it wakes no other process; in range, it is the element
class Cls;
  event a[3];
  event b[3];
  event alias_ev;
  int idx = 23;
  time aSeen = 0;
  time bSeen = 0;
  time trigSeen = 0;
  task aWait();
    @(a[idx]);
    aSeen = $time;
  endtask
  task bWait();
    @(b[idx]);
    bSeen = $time;
  endtask
  task trigWait();
    wait (a[idx].triggered);
    trigSeen = $time;
  endtask
  event g[3][2];
  int gi = 1;
  int gj = 1;
  bit en = 1;
  int gCount = 0;
  task gLoop();
    forever begin
      @(g[gi][gj] iff en);
      gCount = gCount + 1;
    end
  endtask
  task iffWait();
    @(a[idx] iff en);
    aSeen = $time;
  endtask
  time slotSeen = 0;
  task slotWait();
    ->a[idx];
    @(a[idx]);
    slotSeen = $time;
  endtask
  task fireAlias();
    alias_ev = a[idx];
    ->alias_ev;
  endtask
endclass

class Other;
  event c[3];
  int idx = -1;
  time seen = 0;
  task cWait();
    @(c[idx]);
    seen = $time;
  endtask
endclass

class Aliaser;
  event alias_ev;
  task fire(Cls obj);
    alias_ev = obj.a[obj.idx];
    ->alias_ev;
  endtask
endclass

module t;
  event mg[3][2];
  int mgi = 2;
  int mgj = 0;
  int mgCount = 0;
  always @(mg[mgi][mgj]) mgCount = mgCount + 1;
  // A static process and dynamic ones, by an automatic index, waiting on elements of an array
  event sd[3];
  int sdIdx = 1;
  int sdStatic = 0;
  int sdDynamic = 0;
  always @(sd[sdIdx]) sdStatic = sdStatic + 1;
  task automatic sdWait(int i);
    forever begin
      @(sd[i]);
      sdDynamic = sdDynamic + 1;
    end
  endtask
  // A process of the module waiting through a handle, where events are assigned
  Cls hc = new;
  int hcCount = 0;
  initial forever begin
    @(hc.a[hc.idx]);
    hcCount = hcCount + 1;
  end

  initial begin
    Cls c1;
    Cls c2;
    Other o;
    Aliaser al;
    bit trig;
    time t0;
    c1 = new;
    c2 = new;
    o = new;
    al = new;
    hc.idx = 1;
    fork
      c1.aWait();
      c1.bWait();
      c2.aWait();
      c2.trigWait();
      o.cWait();
    join_none
    #1;
    // Within the class, across its instances
    c1.fireAlias();
    trig = c2.a[c2.idx].triggered;
    #1;
    `checkd(trig, 1'b0);
    // From another class
    al.fire(c2);
    trig = o.c[o.idx].triggered;
    #1;
    `checkd(trig, 1'b0);
    `checkt(c1.aSeen, 0);
    `checkt(c1.bSeen, 0);
    `checkt(c2.aSeen, 0);
    `checkt(c2.trigSeen, 0);
    `checkt(o.seen, 0);
    // In range, the event assigned is the element
    c1.idx = 1;
    c1.alias_ev = c1.a[c1.idx];
    fork
      c1.aWait();
    join_none
    #1;
    t0 = $time;
    ->c1.alias_ev;
    #1;
    `checkt(c1.aSeen, t0);
    repeat (2) begin
      #1;
      ->hc.a[1];
    end
    #1;
    foreach (hc.a[k]) ->hc.a[k];
    #1;
    `checkd(hcCount, 3);
    // A fire before the wait starts is not seen
    c2 = new;
    c2.idx = 1;
    ->c2.a[1];
    #1;
    fork
      c2.iffWait();
      c2.trigWait();
    join_none
    #1;
    `checkt(c2.aSeen, 0);
    t0 = $time;
    ->c2.a[1];
    #1;
    `checkt(c2.aSeen, t0);
    // A fire in the same time step before the wait starts is not seen
    c2 = new;
    c2.idx = 1;
    fork
      c2.slotWait();
    join_none
    #1;
    `checkt(c2.slotSeen, 0);
    t0 = $time;
    ->c2.a[1];
    #1;
    `checkt(c2.slotSeen, t0);
    // A static and a dynamic process waiting on the same element both see a fire, and none
    // sees one of another element while the index is out of range
    fork
      sdWait(1);
      sdWait(7);
    join_none
    #1;
    ->sd[1];
    #1;
    `checkd(sdStatic, 1);
    `checkd(sdDynamic, 1);
    sdIdx = 7;
    #1;
    ->sd[0];
    #1;
    `checkd(sdStatic, 1);
    `checkd(sdDynamic, 1);
    // Waits looping on elements of two-dimensional arrays
    c2 = new;
    fork
      c2.gLoop();
    join_none
    repeat (2) begin
      #1;
      ->c2.g[1][1];
      ->mg[2][0];
    end
    #1;
    `checkd(c2.gCount, 2);
    `checkd(mgCount, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
