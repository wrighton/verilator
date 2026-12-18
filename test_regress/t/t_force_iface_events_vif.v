// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Events wait through a virtual interface for a net only a force drives, which may be z: by IEEE
// 1800-2023 9.4.2 a change from 0 to z or z to 1 is a posedge

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A clock only a force drives, waited for through a virtual interface
interface tick_if;
  wire tick;
  wire idle;
endinterface

interface follow_if (
    inout wire p,
    input logic on,
    input logic value
);
  tick_if from ();
  tick_if to ();
  assign from.tick = on ? value : 1'bz;
  initial begin
    force to.tick = from.tick;
    force p = to.tick;
  end
endinterface

class Counter;
  virtual tick_if vif;
  int count = 0;
  task run();
    forever begin
      @(posedge vif.tick);
      ++count;
    end
  endtask
endclass

module t;
  wire f;
  assign f = 1'b1;
  logic tick_on = 0;
  logic tick = 0;
  follow_if follow (
      .p(f),
      .on(tick_on),
      .value(tick)
  );
  virtual tick_if vif = follow.to;
  Counter counter;
  int vif_rises = 0;
  int vif_changes = 0;
  always @(posedge vif.tick) ++vif_rises;
  always @(vif.tick) ++vif_changes;

  initial begin
    counter = new;
    counter.vif = follow.to;
    fork
      counter.run();
    join_none
    tick_on = 1;
    #1;
    vif_rises = 0;
    vif_changes = 0;
    counter.count = 0;
    tick = 1;  // 0 to 1
    #1;
    tick_on = 0;  // 1 to z
    #1;
    tick = 0;
    tick_on = 1;  // z to 0
    #1;
    tick_on = 0;  // 0 to z
    #1;
    `checkd(vif_changes, 4);
    `checkd(vif_rises, 2);
    `checkd(counter.count, 2);
    `checkd(follow.to.tick === 1'bz, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
