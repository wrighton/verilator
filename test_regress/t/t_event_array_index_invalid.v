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

// Event controls on elements of event arrays selected by a variable index. An index out of
// range selects no event, which is never triggered (IEEE 1800-2023 7.4.6), not another element.
class Cls;
  event a[3];
  int idx = 0;
  bit en = 1;
  time iffSeen = 0;
  time plainSeen = 0;
  time waitSeen = 0;
  time again0 = 0;
  time again1 = 0;
  task iffWait();
    @(a[idx] iff en);
    iffSeen = $time;
  endtask
  task plainWait();
    @(a[idx]);
    plainSeen = $time;
  endtask
  task trigWait();
    wait (a[idx].triggered);
    waitSeen = $time;
  endtask
  event a2[3][2];
  int gi = 1;
  int gj = 1;
  int gCount = 0;
  task gLoop();
    forever begin
      @(a2[gi][gj] iff en);
      gCount = gCount + 1;
    end
  endtask
  time outerSeen = 0;
  task outerWait();
    @(a2[idx][1]);
    outerSeen = $time;
  endtask
  event nz[5:3];
  event asc[1:3];
  int nzIdx = 6;
  int ascIdx = 4;
  time nzSeen = 0;
  time ascSeen = 0;
  task boundsWait();
    fork
      begin
        @(nz[nzIdx]);
        nzSeen = $time;
      end
      begin
        @(asc[ascIdx]);
        ascSeen = $time;
      end
    join_none
  endtask
  time slotSeen = 0;
  task slotWait();
    ->a[idx];
    @(a[idx]);
    slotSeen = $time;
  endtask
  task twiceWait();
    @(a[idx]);
    again0 = $time;
    @(a[idx]);
    again1 = $time;
  endtask
endclass

interface ifc;
  event a[3];
endinterface

class Dyn;
  event a[][3];
  int idx = 1;
  function new();
    a = new[2];
  endfunction
endclass

module t;
  event mg[3][2];
  int mgi = 2;
  int mgj = 0;
  int mgCount = 0;
  always @(mg[mgi][mgj]) mgCount = mgCount + 1;
  event m[3];
  int mIdx = 1;
  int mCount = 0;
  always @(m[mIdx]) mCount = mCount + 1;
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

  // Processes of the module waiting through a handle, a virtual interface, an outer dynamic
  // dimension, and a conditional of events
  Cls hc = new;
  ifc i ();
  virtual ifc vi = i;
  Dyn dn = new;
  event fallback;
  bit sel = 1;
  int viIdx = 2;
  int badIdx = 7;
  int hcCount = 0;
  int hcIffCount = 0;
  int hcBadCount = 0;
  int viCount = 0;
  int viBadCount = 0;
  int dnCount = 0;
  int selCount = 0;
  initial forever begin
    @(hc.a[hc.idx]);
    hcCount = hcCount + 1;
  end
  initial forever begin
    @(hc.a[hc.idx] iff hc.en);
    hcIffCount = hcIffCount + 1;
  end
  initial forever begin
    @(hc.a[badIdx]);
    hcBadCount = hcBadCount + 1;
  end
  initial forever begin
    @(vi.a[viIdx]);
    viCount = viCount + 1;
  end
  initial forever begin
    @(vi.a[badIdx]);
    viBadCount = viBadCount + 1;
  end
  initial forever begin
    @(dn.a[0][dn.idx]);
    dnCount = dnCount + 1;
  end
  initial forever begin
    @(sel ? dn.a[1][1] : fallback);
    selCount = selCount + 1;
  end
  initial begin
    hc.idx = 1;
    #1;
    repeat (2) begin
      #1;
      ->hc.a[1];
      ->i.a[2];
      ->dn.a[0][1];
      ->dn.a[1][1];
    end
    #1;
    foreach (hc.a[k]) ->hc.a[k];
    foreach (i.a[k]) ->i.a[k];
    #1;
    `checkd(hcCount, 3);
    `checkd(hcIffCount, 3);
    `checkd(hcBadCount, 0);
    `checkd(viCount, 3);
    `checkd(viBadCount, 0);
    `checkd(dnCount, 2);
    `checkd(selCount, 2);
  end

  task automatic invalidIndex(int index);
    Cls c;
    c = new;
    c.idx = index;
    fork
      c.iffWait();
      c.plainWait();
      c.trigWait();
      c.outerWait();
    join_none
    #1;
    // No element is the one waited on
    foreach (c.a[i]) ->c.a[i];
    foreach (c.a2[i, j]) ->c.a2[i][j];
    #1;
    `checkt(c.outerSeen, 0);
    `checkt(c.iffSeen, 0);
    `checkt(c.plainSeen, 0);
    `checkt(c.waitSeen, 0);
    c.idx = index;
    ->c.a[c.idx];  // An element out of range, so no event
    #1;
    `checkt(c.iffSeen, 0);
    `checkt(c.plainSeen, 0);
    `checkt(c.waitSeen, 0);
  endtask

  initial begin
    Cls c;
    time t0;
    invalidIndex(23);
    invalidIndex(-1);
    invalidIndex(3);
    // The index changes from out of range to in range while waiting
    c = new;
    c.idx = 7;
    fork
      c.plainWait();
    join_none
    #1;
    ->c.a[0];
    #1 c.idx = 2;
    t0 = $time;
    #1;
    ->c.a[2];
    #1;
    `checkt(c.plainSeen, t0 + 1);
    // A fire while the condition is false is not seen once it is true
    c = new;
    c.idx = 1;
    fork
      c.iffWait();
    join_none
    #1 c.en = 0;
    ->c.a[1];
    #1 c.en = 1;
    #1;
    `checkt(c.iffSeen, 0);
    t0 = $time;
    ->c.a[1];
    #1;
    `checkt(c.iffSeen, t0);
    // An event control awaited again sees only a later fire
    c = new;
    c.idx = 2;
    fork
      c.twiceWait();
    join_none
    #1;
    t0 = $time;
    ->c.a[2];
    #3;
    ->c.a[2];
    #1;
    `checkt(c.again0, t0);
    `checkt(c.again1, t0 + 3);
    // A fire before the wait starts is not seen
    c = new;
    c.idx = 1;
    ->c.a[1];
    #1;
    fork
      c.plainWait();
      c.iffWait();
    join_none
    #1;
    `checkt(c.plainSeen, 0);
    `checkt(c.iffSeen, 0);
    t0 = $time;
    ->c.a[1];
    #1;
    `checkt(c.plainSeen, t0);
    `checkt(c.iffSeen, t0);
    // A fire in the same time step before the wait starts is not seen
    c = new;
    c.idx = 1;
    fork
      c.slotWait();
    join_none
    #1;
    `checkt(c.slotSeen, 0);
    t0 = $time;
    ->c.a[1];
    #1;
    `checkt(c.slotSeen, t0);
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
    c = new;
    fork
      c.gLoop();
    join_none
    repeat (2) begin
      #1;
      ->c.a2[1][1];
      ->mg[2][0];
    end
    #1;
    `checkd(c.gCount, 2);
    `checkd(mgCount, 2);
    // Arrays with nonzero bounds, ascending and descending, out of range above and below
    c = new;
    c.boundsWait();
    #1;
    foreach (c.nz[i]) ->c.nz[i];
    foreach (c.asc[i]) ->c.asc[i];
    #1;
    `checkt(c.nzSeen, 0);
    `checkt(c.ascSeen, 0);
    c = new;
    c.nzIdx = 2;
    c.ascIdx = 0;
    c.boundsWait();
    #1;
    foreach (c.nz[i]) ->c.nz[i];
    foreach (c.asc[i]) ->c.asc[i];
    #1;
    `checkt(c.nzSeen, 0);
    `checkt(c.ascSeen, 0);
    // In range once the index changes, with no earlier fire
    c = new;
    c.nzIdx = 2;
    c.ascIdx = 0;
    c.boundsWait();
    #1;
    c.nzIdx = 3;
    c.ascIdx = 3;
    #1;
    t0 = $time;
    ->c.nz[3];
    ->c.asc[3];
    #1;
    `checkt(c.nzSeen, t0);
    `checkt(c.ascSeen, t0);
    // Static logic on a selected element of a module's event array
    #1;
    ->m[1];
    #1;
    ->m[0];
    mIdx = 7;
    #1;
    foreach (m[i]) ->m[i];
    #1;
    `checkd(mCount, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
