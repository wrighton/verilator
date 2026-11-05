// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Loads where its clock falls, with an active-high clear, and an input that makes it unknown
primitive udp_load(state, upset, clear, tick, value);
  output state;
  reg state;
  input upset, clear, tick, value;
  table
    // upset clear tick value : state : next
    // The clear comes before all else
    ? 1 ? ? : ? : 0;
    // Load, and only at this edge
    ? 0 f 0 : ? : 0;
    ? 0 f 1 : ? : 1;
    ? 0 r ? : ? : -;
    // What the clear and the value do otherwise changes nothing
    ? f ? ? : ? : -;
    ? 0 ? * : ? : -;
    // Any change here makes the state unknown
    * 0 ? ? : ? : x;
  endtable
endprimitive

// Flop with active-high asynchronous reset, level-sensitive line first
primitive udp_dffrh(q, d, ck, r);
  output q;
  reg q;
  input d, ck, r;
  table
    // d ck r : q : q+
    ? ? 1 : ? : 0;
    1 r 0 : ? : 1;
    0 r 0 : ? : 0;
    ? (?0) ? : ? : -;
    * ? ? : ? : -;
    ? ? (?0) : ? : -;
  endtable
endprimitive

// Flop with active-low asynchronous set and reset, reset dominates
primitive udp_dffsr(q, d, ck, sb, rb);
  output q;
  reg q;
  input d, ck, sb, rb;
  initial q = 1'b0;
  table
    // d ck sb rb : q : q+
    ? ? ? 0 : ? : 0;
    ? ? 0 1 : 0 : 1;
    ? ? 0 1 : 1 : -;
    1 r 1 1 : ? : 1;
    0 r 1 1 : ? : 0;
    ? (?0) ? ? : ? : -;
    * ? ? ? : ? : -;
    ? ? (?1) ? : ? : -;
    ? ? ? (?1) : ? : -;
  endtable
endprimitive

// Flop with active-low asynchronous set, holding the output with a '-' line
primitive udp_dffs(q, d, ck, sb);
  output q;
  reg q;
  input d, ck, sb;
  table
    // d ck sb : q : q+
    ? ? 0 : 0 : 1;
    ? ? 0 : 1 : -;
    0 r ? : ? : 0;
    1 r ? : ? : 1;
    ? (?0) ? : ? : -;
    * ? ? : ? : -;
    ? ? (?1) : ? : -;
  endtable
endprimitive

// Level-sensitive line testing no input
primitive udp_pulse(q, ck, d);
  output q;
  reg q;
  input ck, d;
  initial q = 1'b0;
  table
    // ck d : q : q+
    r ? : ? : 0;
    ? ? : 0 : 1;
  endtable
endprimitive

// Level-sensitive latch
primitive udp_latch(q, d, en);
  output q;
  reg q;
  input d, en;
  table
    // d en : q : q+
    1 1 : ? : 1;
    0 1 : ? : 0;
    ? 0 : ? : -;
    * 0 : ? : -;
  endtable
endprimitive

module t;
  logic ck = 1'b0;
  initial forever #5 ck = ~ck;

  logic value1 = 1'b1;
  logic clear1 = 1'b0;
  logic upset1 = 1'b0;
  wire state1;
  udp_load u_load (state1, upset1, clear1, ck, value1);
  logic before_clear1;
  always @(posedge clear1) before_clear1 = state1;
  initial begin
    @(negedge ck);
    #1 `checkd(state1, 1'b1);
    // Holds until the clock falls again
    value1 = 1'b0;
    @(posedge ck);
    #1 `checkd(state1, 1'b1);
    @(negedge ck);
    #1 `checkd(state1, 1'b0);
    value1 = 1'b1;
    @(negedge ck);
    #1 `checkd(state1, 1'b1);
    // Cleared without the clock, and the update is as at an edge, so a process that the clear
    // triggers still sees the old state
    clear1 = 1'b1;
    #1 `checkd(state1, 1'b0);
    `checkd(before_clear1, 1'b1);
    // The clear wins over the clock and over the unknown (IEEE 1800-2023 29.10)
    @(negedge ck);
    #1 `checkd(state1, 1'b0);
    upset1 = 1'b1;
    #1 `checkd(state1, 1'b0);
    clear1 = 1'b0;
    #1 `checkd(state1, 1'b0);
    // The unknown is 1 with --x-assign 1
    upset1 = 1'b0;
    #1 `checkd(state1, 1'b1);
    @(posedge ck);
    #1 `checkd(state1, 1'b1);
    value1 = 1'b0;
    @(negedge ck);
    #1 `checkd(state1, 1'b0);
  end

  logic d2 = 1'b1;
  logic r2 = 1'b0;
  wire q2;
  udp_dffrh u_dffrh (q2, d2, ck, r2);
  initial begin
    @(posedge ck);
    #1 `checkd(q2, 1'b1);
    r2 = 1'b1;
    #1 `checkd(q2, 1'b0);
    @(posedge ck);
    #1 `checkd(q2, 1'b0);
    r2 = 1'b0;
    #1 `checkd(q2, 1'b0);
    @(posedge ck);
    #1 `checkd(q2, 1'b1);
    d2 = 1'b0;
    @(posedge ck);
    #1 `checkd(q2, 1'b0);
  end

  logic d3 = 1'b0;
  logic sb3 = 1'b1;
  logic rb3 = 1'b1;
  wire q3;
  udp_dffsr u_dffsr (q3, d3, ck, sb3, rb3);
  initial begin
    @(posedge ck);
    #1 `checkd(q3, 1'b0);
    sb3 = 1'b0;
    #1 `checkd(q3, 1'b1);
    @(posedge ck);
    #1 `checkd(q3, 1'b1);
    rb3 = 1'b0;
    #1 `checkd(q3, 1'b0);
    // Releasing the reset while set is active sets again
    rb3 = 1'b1;
    #1 `checkd(q3, 1'b1);
    sb3 = 1'b1;
    #1 `checkd(q3, 1'b1);
    @(posedge ck);
    #1 `checkd(q3, 1'b0);
  end

  // Set held from time 0
  logic d5 = 1'b0;
  logic sb5 = 1'b0;
  logic rb5 = 1'b1;
  wire q5;
  udp_dffsr u_dffsr5 (q5, d5, ck, sb5, rb5);
  initial begin
    #1 `checkd(q5, 1'b1);
    sb5 = 1'b1;
    @(posedge ck);
    #1 `checkd(q5, 1'b0);
  end

  logic d7 = 1'b0;
  logic sb7 = 1'b1;
  wire q7;
  udp_dffs u_dffs (q7, d7, ck, sb7);
  initial begin
    @(posedge ck);
    #1 `checkd(q7, 1'b0);
    sb7 = 1'b0;
    #1 `checkd(q7, 1'b1);
    // The '-' line under set dominates the clock edge
    @(posedge ck);
    #1 `checkd(q7, 1'b1);
    sb7 = 1'b1;
    @(posedge ck);
    #1 `checkd(q7, 1'b0);
  end

  logic d6 = 1'b0;
  wire q6;
  udp_pulse u_pulse (q6, ck, d6);
  initial begin
    #1 `checkd(q6, 1'b1);
    @(posedge ck);
    #1 `checkd(q6, 1'b0);
    d6 = 1'b1;
    #1 `checkd(q6, 1'b1);
  end

  logic d4 = 1'b1;
  logic en4 = 1'b1;
  wire q4;
  udp_latch u_latch (q4, d4, en4);
  initial begin
    #1 d4 = 1'b0;
    #1 `checkd(q4, 1'b0);
    en4 = 1'b0;
    d4 = 1'b1;
    #1 `checkd(q4, 1'b0);
    en4 = 1'b1;
    #1 `checkd(q4, 1'b1);
  end

  initial begin
    #100;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
