// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

// A net forced from a net that mirrors it forms a combinational cycle
module mirror #(
    parameter int WIDTH = 1
) (
    input logic en,
    input logic [WIDTH-1:0] drv
);
  // verilator lint_off UNOPTFLAT
  wire [WIDTH-1:0] pin;
  wire [WIDTH-1:0] mon;
  // verilator lint_on UNOPTFLAT
  assign mon = en ? drv : pin;
  initial force pin = mon;
endmodule

module t;
  int pending = 0;  // Test blocks running

  logic en = 1'b1;
  logic [64:0] drv;

  mirror #(.WIDTH(7)) narrow (
      en,
      drv[6:0]
  );
  mirror #(.WIDTH(65)) wide (
      en,
      drv
  );

  // Test: nets forced from nets that mirror them, while mirroring and after
  initial begin
    ++pending;
    for (int cycle = 0; cycle < 6; ++cycle) begin
      // While mirroring, the forced net holds its last value
      if (cycle == 4) en = 1'b0;
      drv = 65'h1_1234_5678_9abc_def0 ^ 65'(cycle * 13);
      #1;
      `checkh(narrow.pin, 7'(65'h1_1234_5678_9abc_def0 ^ 65'((cycle < 4 ? cycle : 3) * 13)));
      `checkh(wide.pin, 65'h1_1234_5678_9abc_def0 ^ 65'((cycle < 4 ? cycle : 3) * 13));
      `checkh(narrow.mon, narrow.pin);
      `checkh(wide.mon, wide.pin);
    end
    --pending;
  end

  // Test: two nets forced from each other form a cycle of forced nets only
  logic [6:0] da;
  logic [6:0] db;
  // verilator lint_off UNOPTFLAT
  wire [6:0] a;
  wire [6:0] b;
  // verilator lint_on UNOPTFLAT
  assign a = da;
  assign b = db;
  initial begin
    ++pending;
    for (int cycle = 0; cycle < 4; ++cycle) begin
      da = 7'h11 + 7'(cycle * 5);
      db = 7'h40 + 7'(cycle * 3);
      #1;
      // Both hold the value of the net forced first, whatever their drivers do
      force a = b;
      force b = a;
      #1;
      `checkh(a, db);
      `checkh(b, db);
      da = ~da;
      db = ~db;
      #1;
      `checkh(a, ~db);
      `checkh(b, ~db);
      // A released net follows its driver, and the net still forced follows it
      release a;
      #1;
      `checkh(a, da);
      `checkh(b, da);
      release b;
      #1;
      `checkh(a, da);
      `checkh(b, db);
    end
    --pending;
  end

  initial begin
    #1;
    wait (pending == 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
