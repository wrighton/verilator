// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  int cyc = 0;
  wire a = cyc[0];
  wire b = cyc[1];
  wire c = cyc[2];
  wire d = cyc[3];
  wire r = cyc[4];
  int n = 0;

  // An accept_on in the consequent of an implication of a cover property, whose accepted
  // attempts the automaton does not count apart
  cover property (@(posedge clk) a |-> accept_on (r) (d [-> 2])) n++;
  cover property (@(posedge clk) a ##[1:2] b |-> accept_on (r) (d [-> 2])) n++;
  cover property (@(posedge clk) a |=> accept_on (r) (c ##1 d)) n++;
  cover property (@(posedge clk) a ##1 b |-> accept_on (r) (c ##1 d)) n++;
  cover property (@(posedge clk) a |=> accept_on (r) (c ##[1:2] d)) n++;
  cover property (@(posedge clk) a ##[1:2] b |-> accept_on (r) (c ##1 d));
  // Of one over an implication after an antecedent of several ticks or matches, or of a
  // nonoverlapped implication, whose vacuous successes share threads with other attempts
  cover property (@(posedge clk) a |=> accept_on (r) (c |-> d)) n++;
  cover property (@(posedge clk) a ##1 b |-> sync_accept_on (r) (c |=> d)) n++;
  cover property (@(posedge clk) a ##[1:2] b |-> accept_on (r) (c |-> d)) n++;
  cover property (@(posedge clk) (a ##1 b or c) |=> accept_on (r) (c |=> d)) n++;

  always @(posedge clk) cyc <= cyc + 1;
endmodule
