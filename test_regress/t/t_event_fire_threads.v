// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Ev;
  event e;
endclass

// Independent clocked processes, each firing its own event, or both firing one event reached
// through a handle, which is not a variable the processes share
module t;
  logic clk = 0;
  always #5 clk = ~clk;

  logic [31:0] a[16] = '{default: 32'd1};
  int fired_a = 0;
  event ea;
  always_ff @(posedge clk) begin
    automatic logic [31:0] t = a[15];
    for (int i = 0; i < 16; ++i) begin
      t = t * 32'd1103515245 + a[i] + i;
      a[i] <= t;
    end
    if (t[4]) begin
      fired_a <= fired_a + 1;
      ->ea;
    end
  end
  int got_a = 0;
  initial forever begin
    @ea;
    ++got_a;
  end

  logic [31:0] b[16] = '{default: 32'd7};
  int fired_b = 0;
  event eb;
  always_ff @(posedge clk) begin
    automatic logic [31:0] t = b[15];
    for (int i = 0; i < 16; ++i) begin
      t = t * 32'd22695477 + b[i] + i;
      b[i] <= t;
    end
    if (t[4]) begin
      fired_b <= fired_b + 1;
      ->eb;
    end
  end
  int got_b = 0;
  initial forever begin
    @eb;
    ++got_b;
  end

  Ev obj = new;
  logic [31:0] c[16] = '{default: 32'd3};
  logic fired_c = 0;
  always_ff @(posedge clk) begin
    automatic logic [31:0] t = c[15];
    automatic Ev h = obj;
    for (int i = 0; i < 16; ++i) begin
      t = t * 32'd1103515245 + c[i] + i;
      c[i] <= t;
    end
    if (t[4]) ->h.e;
    fired_c <= t[4];
  end
  logic [31:0] d[16] = '{default: 32'd5};
  logic fired_d = 0;
  always_ff @(posedge clk) begin
    automatic logic [31:0] t = d[15];
    automatic Ev h = obj;
    for (int i = 0; i < 16; ++i) begin
      t = t * 32'd22695477 + d[i] + i;
      d[i] <= t;
    end
    if (t[4]) ->h.e;
    fired_d <= t[4];
  end
  // Fired once or twice in a time step, so resumed once
  int got_o = 0;
  initial forever begin
    @(obj.e);
    ++got_o;
  end
  int fired_o = 0;
  always @(posedge clk) if (fired_c || fired_d) fired_o <= fired_o + 1;

  int cyc = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    `checkd(got_a, fired_a);
    `checkd(got_b, fired_b);
    if (cyc == 999) begin
      `checkd(fired_a, 519);
      `checkd(fired_b, 474);
      `checkd(got_o, fired_o + 32'(fired_c || fired_d));
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
