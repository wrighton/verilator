// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%b exp=%b\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// Forces in a row: an inout port of an interface to a net inside it, and that net to one with a
// pull strength driver and a clocking output. Each follows the last, and a release returns each to
// its own drivers (IEEE 1800-2023 10.6.2, 14.3)

interface last_if (
    input bit tick
);
  wire [4:0] level;
  assign (pull0, pull1) level = 5'h0a;
  clocking cb @(posedge tick);
    output level;
  endclocking
endinterface

interface middle_if;
  logic on = 1'b0;
  wire [4:0] level;
  assign level = on ? 5'h15 : 'z;
endinterface

interface first_if (
    inout wire [4:0] level,
    input bit tick
);
  logic follow = 1'b0;
  middle_if middle ();
  last_if last (.tick(tick));
  always @(follow) begin
    if (follow) begin
      force level = middle.level;
      force middle.level = last.level;
    end else begin
      release middle.level;
      release level;
    end
  end
endinterface

module t;
  bit tick = 1'b0;
  logic [4:0] data = 5'h03;
  wire [4:0] driven;
  wire [4:0] open;
  assign driven = data;
  first_if x (
      .level(driven),
      .tick(tick)
  );
  first_if y (
      .level(open),
      .tick(tick)
  );
  wire [4:0] copy = open;
  virtual last_if vif;

  task clock();
    #1 tick = 1'b1;
    #1 tick = 1'b0;
    #1;
  endtask

  initial begin
    #1;
    `checkb(driven, 5'h03);
    `checkb(open, 5'bz);
    `checkb(x.last.level, 5'h0a);
    // Only one instance's port is forced
    y.follow = 1'b1;
    #1;
    `checkb(open, 5'h0a);
    `checkb(copy, 5'h0a);
    `checkb(driven, 5'h03);
    vif = y.last;
    for (int i = 0; i < 4; ++i) begin
      vif.cb.level <= 5'(7 * i);
      clock();
      `checkb(vif.level, 5'(7 * i));
      `checkb(y.middle.level, 5'(7 * i));
      `checkb(open, 5'(7 * i));
      `checkb(copy, 5'(7 * i));
      `checkb(x.last.level, 5'h0a);
    end
    // And the other one's, over its drivers
    x.middle.on = 1'b1;
    x.follow = 1'b1;
    #1;
    `checkb(driven, 5'h0a);
    `checkb(x.middle.level, 5'h0a);
    data = 5'h11;
    #1;
    `checkb(driven, 5'h0a);
    x.follow = 1'b0;
    y.follow = 1'b0;
    #1;
    `checkb(driven, 5'h11);
    `checkb(x.middle.level, 5'h15);
    `checkb(open, 5'bz);
    `checkb(copy, 5'bz);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
