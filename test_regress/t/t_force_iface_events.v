// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Under a force of an interface's port, events see a net change to and from z: by IEEE
// 1800-2023 9.4.2 a change of any kind, a posedge from 0 to z and from z to 1, and a negedge from
// 1 to z and from z to 0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface pad_if (
    inout wire p
);
  wire inner;
  assign inner = p;
  int inner_falls = 0;
  always @(negedge inner) ++inner_falls;
endinterface

interface bus_if (
    inout wire [68:0] p
);
endinterface

module watcher (
    input wire a
);
  int changes = 0;
  int rises = 0;
  always @(a) ++changes;
  always_ff @(posedge a) rises <= rises + 1;
endmodule

module t;
  logic drive = 1;
  logic value = 0;
  wire n;
  assign n = drive ? value : 1'bz;
  pad_if i (.p(n));
  watcher u_watcher (.a(n));

  // Another pad, whose force is what the support is for; n is forced only later
  wire m;
  assign m = 1'b1;
  pad_if other (.p(m));

  // A net driven to 0 from the start, forced to z before it settles
  wire at_start;
  assign at_start = 1'b0;
  pad_if start (.p(at_start));
  int start_changes = 0;
  always @(at_start) ++start_changes;
  initial force start.p = 1'bz;

  logic enable = 1;
  logic clk = 0;
  logic was_z = 0;
  int changes = 0;
  int rises = 0;
  int falls = 0;
  int edges = 0;
  int enabled_rises = 0;
  int either = 0;
  int task_changes = 0;
  int property_rises = 0;
  always @(n) begin
    ++changes;
    was_z = n === 1'bz;
  end
  always @(posedge i.p) ++rises;
  always @(negedge n) ++falls;
  always @(edge n) ++edges;
  always @(posedge n iff enable) ++enabled_rises;
  always @(n or clk) ++either;
  task wait_change();
    @(n);
    ++task_changes;
  endtask
  initial forever wait_change();
  assert property (@(posedge n) 1) ++property_rises;

  wire [68:0] w;
  logic [68:0] w_value = '0;
  assign w = w_value;
  bus_if wide (.p(w));
  int wide_changes = 0;
  always @(w) ++wide_changes;

  int exp_changes = 0;
  int exp_rises = 0;
  int exp_falls = 0;
  task check(input int rise, input int fall);
    #1;
    ++exp_changes;
    exp_rises += rise;
    exp_falls += fall;
    `checkd(changes, exp_changes);
    `checkd(was_z, n === 1'bz);
    `checkd(rises, exp_rises);
    `checkd(falls, exp_falls);
    `checkd(edges, exp_changes);
    `checkd(task_changes, exp_changes);
    `checkd(property_rises, exp_rises);
    `checkd(u_watcher.changes, exp_changes);
    `checkd(u_watcher.rises, exp_rises);
    `checkd(i.inner_falls, exp_falls);
    `checkd(enabled_rises, exp_rises);
    `checkd(either, exp_changes);
  endtask

  initial begin
    #1;
    `checkd(start_changes, 1);
    // One driven to 0 throughout has no change
    `checkd(falls, 0);
    force other.p = 1'b0;
    #1;
    changes = 0;
    rises = 0;
    falls = 0;
    edges = 0;
    enabled_rises = 0;
    either = 0;
    task_changes = 0;
    property_rises = 0;
    u_watcher.changes = 0;
    u_watcher.rises = 0;
    i.inner_falls = 0;
    // By the driver
    drive = 0;
    check(1, 0);  // 0 to z
    drive = 1;
    check(0, 1);  // z to 0
    value = 1;
    check(1, 0);  // 0 to 1
    drive = 0;
    check(0, 1);  // 1 to z
    drive = 1;
    check(1, 0);  // z to 1
    // By a force, and its release
    force i.p = 1'bz;
    check(0, 1);  // 1 to z
    force i.p = 1'b0;
    check(0, 1);  // z to 0
    force i.p = 1'bz;
    check(1, 0);  // 0 to z
    release i.p;
    check(1, 0);  // z to 1
    // Not without a change
    force i.p = 1'b1;
    #1;
    `checkd(changes, exp_changes);
    release i.p;
    #1;
    `checkd(changes, exp_changes);

    enable = 0;
    drive = 0;
    #1;
    value = 0;
    drive = 1;
    #1;
    drive = 0;
    #1;
    `checkd(rises, exp_rises + 1);
    `checkd(enabled_rises, exp_rises);

    // Of any bit
    wide_changes = 0;
    force wide.p[66] = 1'bz;
    #1;
    `checkd(wide_changes, 1);
    release wide.p;
    #1;
    `checkd(wide_changes, 2);
    w_value[0] = 1;
    #1;
    `checkd(wide_changes, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
