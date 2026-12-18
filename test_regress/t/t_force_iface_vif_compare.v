// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Under a force of an interface's port, combinational logic that compares a net of another
// interface through a virtual interface is evaluated again where the net goes between 0 and z,
// whose values are the same (IEEE 1800-2023 9.2.2.2, 11.4.5)

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%b exp=%b\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

interface port_if (
    inout wire p
);
endinterface

interface bus_if (
    inout wire [3:0] p
);
endinterface

interface net_if;
  wire a;
  function logic is_low();
    return a === 1'b0;
  endfunction
endinterface

// No virtual interface has the type of the inner one
interface inner_if;
  wire a;
endinterface

interface outer_if;
  inner_if inner ();
endinterface

module t;
  logic on = 1;
  logic value = 0;
  wire n;
  assign n = on ? value : 1'bz;
  port_if port_i (.p(n));
  net_if net_i ();
  assign net_i.a = n;
  virtual net_if vif = net_i;
  // Through an interface within the one of the virtual interface
  outer_if outer ();
  assign outer.inner.a = n;
  virtual outer_if vif_outer = outer;
  logic low_inner;
  always_comb low_inner = vif_outer.inner.a === 1'b0;
  logic copy_inner;
  always_comb copy_inner = vif_outer.inner.a;
  int inner_changes = 0;
  always @(vif_outer.inner.a) ++inner_changes;
  // Waited for where only forces drive it, so its value and drive state may be updated one after
  // the other
  net_if forced_net ();
  virtual net_if vif_forced = forced_net;
  int forced_changes = 0;
  int forced_low = 0;
  always @(vif_forced.a) ++forced_changes;
  always begin
    wait (vif_forced.a === 1'b0);
    ++forced_low;
    wait (vif_forced.a !== 1'b0);
  end
  // At time 0, where the net is never z, or not yet; the value they start with is not theirs
  logic driven = 1'b0;
  wire m;
  assign m = driven;
  port_if driven_port (.p(m));
  net_if driven_net ();
  bit gate = 1;
  assign driven_net.a = gate ? m : 1'bz;
  virtual net_if vif_driven = driven_net;
  logic listed = 1;
  always @(m) listed = m === 1'bz;
  logic gated = 1;
  always @* gated = vif_driven.a === 1'bz;
  int early = 0;
  always @(negedge m) ++early;

  logic clk = 0;
  logic low;
  logic other = 0;
  logic [1:0] kind;
  logic floats;
  logic low_method;
  logic low_clocked;
  wire same;
  int events = 0;
  int falls = 0;
  int floating = 0;
  logic taken;
  int takes = 0;

  always_comb low = vif.a === 1'b0;
  always_comb low_method = vif.is_low();
  assign same = vif.a === other;
  always @* floats = vif.a === 1'bz;
  always_comb begin
    case (vif.a)
      1'b0: kind = 0;
      1'b1: kind = 1;
      default: kind = 2;
    endcase
  end
  always @(posedge clk) begin
    case (vif.a)
      1'b0: low_clocked <= 1;
      default: low_clocked <= 0;
    endcase
  end
  always @(vif.a) ++events;
  always @(negedge n) ++falls;
  // The condition is compared with z too
  always @(vif.a iff vif.a === 1'bz) ++floating;
  // An event within an assignment
  always begin
    taken = @(posedge n) 1'b1;
    ++takes;
  end

  // A block that waits for what it reads is combinational, so has the first value too
  logic [3:0] first = 4'h7;
  wire [3:0] from_start;
  assign from_start = first;
  bus_if start (.p(from_start));
  logic [3:0] kept = 0;
  always @(start.p) kept = start.p;

  int exp_events;
  int exp_inner_changes;
  int exp_falls;
  int exp_floating;
  int exp_takes;
  task check(input logic [1:0] state, input int change, input int fall, input int rise);
    #1;
    clk = 1;
    #1;
    clk = 0;
    `checkb(low, state == 0);
    `checkb(low_method, state == 0);
    `checkb(low_inner, state == 0);
    `checkb(copy_inner, state == 1);
    `checkb(low_clocked, state == 0);
    `checkb(same, state == 0);
    `checkb(floats, state == 2);
    `checkb(kind, state);
    exp_events += change;
    exp_inner_changes += change;
    exp_falls += fall;
    exp_takes += rise;
    if (change != 0 && state == 2) ++exp_floating;
    `checkb(events, exp_events);
    `checkb(inner_changes, exp_inner_changes);
    `checkb(falls, exp_falls);
    `checkb(floating, exp_floating);
    `checkb(takes, exp_takes);
  endtask

  initial begin
    #1;
    `checkb(listed, 1'b0);
    `checkb(gated, 1'b0);
    `checkb(early, 0);
    force driven_port.p = 1'b1;
    `checkb(kept, 4'h7);
    first = 4'h9;
    #1;
    `checkb(kept, 4'h9);
    force forced_net.a = 1'b1;
    #1;
    forced_changes = 0;
    forced_low = 0;
    force forced_net.a = 1'bz;
    #0;
    #0;
    `checkb(forced_changes, 1);
    force forced_net.a = 1'b1;
    #0;
    #0;
    `checkb(forced_changes, 2);
    `checkb(forced_low, 0);
    force forced_net.a = 1'b0;
    #0;
    #0;
    `checkb(forced_changes, 3);
    `checkb(forced_low, 1);
    force port_i.p = 1'b1;
    #1;
    release port_i.p;
    #1;
    exp_events = events;
    exp_inner_changes = inner_changes;
    exp_falls = falls;
    exp_floating = floating;
    exp_takes = takes;
    check(0, 0, 0, 0);
    // One change each, also where the driver changes after a zero delay
    on = 0;
    check(2, 1, 0, 1);  // 0 to z
    on = 1;
    check(0, 1, 1, 0);  // z to 0
    #0 value = 1;
    check(1, 1, 0, 1);  // 0 to 1
    #0 on = 0;
    check(2, 1, 1, 0);  // 1 to z
    #0 on = 1;
    check(1, 1, 0, 1);  // z to 1
    value = 0;
    check(0, 1, 1, 0);  // 1 to 0
    force port_i.p = 1'bz;
    check(2, 1, 0, 1);  // 0 to z
    release port_i.p;
    check(0, 1, 1, 0);  // z to 0
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
