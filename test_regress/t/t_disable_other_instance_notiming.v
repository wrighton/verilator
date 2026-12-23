// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A disable by an instance path from inside a block that cannot suspend needs no process, so no
// --timing
module sub (
    input logic clk,
    input logic en,
    input logic [7:0] a,
    output logic [7:0] y
);
  logic [7:0] next;
  task calc();
    next = a + 8'd1;
  endtask
  always @(posedge clk) begin : b
    calc();
    y <= a;
    if (en) disable t.u_sub0.b;
    y <= next;
  end
endmodule

// All instances name themselves
module own (
    input logic clk,
    input logic en,
    input logic [7:0] a,
    output logic [7:0] y
);
  logic [7:0] next;
  task calc();
    next = a + 8'd1;
  endtask
  always @(posedge clk) begin : b
    calc();
    y <= a;
    if (en) disable u_own.b;
    y <= next;
  end
endmodule

module above (
    input logic clk,
    input logic en,
    input logic [7:0] a,
    output logic [7:0] y
);
  own u_own (.*);
endmodule

module t (
    input logic clk
);
  logic [7:0] y0, y1, y2, y3;
  integer cyc;
  initial cyc = 0;
  wire en = cyc[0];
  wire [7:0] a = cyc[7:0];
  sub u_sub0 (
      .clk,
      .en,
      .a,
      .y(y0)
  );
  sub u_sub1 (
      .clk,
      .en,
      .a,
      .y(y1)
  );
  above u_above0 (
      .clk,
      .en,
      .a,
      .y(y2)
  );
  above u_above1 (
      .clk,
      .en(1'b0),
      .a,
      .y(y3)
  );
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc > 0) begin
      // Of the values at the edge before, when 'en' was the inverse
      if (y0 !== (en ? a : a - 8'd1)) $stop;
      if (y1 !== a) $stop;
      if (y2 !== y0) $stop;
      if (y3 !== a) $stop;
    end
    if (cyc == 9) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
