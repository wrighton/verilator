// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Without an action, each failing attempt calls $error (IEEE 1800-2023 16.14.1), also two
// failing on one tick, and one failing two checks on a tick once. Each failure reports the
// assertion, also of an instance.

module sub (
    input bit clk,
    input bit e,
    input bit d,
    input bit a
);
  chk: assert property (@(posedge clk) e |-> (d ##1 a))
  else $error("chk failed in %m");
  dflt: assert property (@(posedge clk) e |-> (d ##1 a));
endmodule

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  // The attempt of tick 0 fails on tick 1 for z, the attempt of tick 1 there for y
  wire x = cyc < 2;
  wire y = cyc == 0;
  wire z = 0;
  assert property (@(posedge clk) x |-> y ##1 z);

  // The attempt of tick 0 fails once, both rejected and failing its consequent
  wire r = cyc == 0;
  wire d = cyc == 0;
  wire a = 0;
  assert property (@(posedge clk) sync_reject_on (r) (d |-> a));

  // The attempts of ticks 0 and 1 fail on tick 1, for a and for d
  wire se = cyc < 3;
  wire sd = cyc != 1;
  sub u_sub (
      .clk,
      .e(se),
      .d(sd),
      .a(1'b0)
  );

  initial begin
    repeat (4) @(posedge clk);
    @(negedge clk);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
