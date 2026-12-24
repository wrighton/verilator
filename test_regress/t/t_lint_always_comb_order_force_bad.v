// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A force, release or $readmem after a read of the same variable in an always_comb is a write
// after a read, as a plain assignment is

module t (
    input logic [7:0] d,
    output logic [7:0] y1,
    output logic [7:0] y2,
    output logic [7:0] y3,
    output logic [7:0] y4,
    output logic [7:0] y5,
    output logic [7:0] y6,
    output logic [7:0] y7
);

  // Read, then force, then a plain assignment
  logic [7:0] m1;
  always_comb begin
    y1 = m1;
    force m1 = d;
    m1 = 1;
  end

  // Read, then force
  logic [7:0] m2;
  always_comb begin
    y2 = m2;
    force m2 = d;
  end

  // Read, then release
  logic [7:0] m3;
  always_comb begin
    y3 = m3;
    release m3;
  end

  // Read and force in two blocks: not a write after a read in one block
  logic [7:0] m4;
  always_comb y4 = m4;
  always_comb force m4 = d;

  // A plain always @*: no order check
  logic [7:0] m5;
  always @* begin
    y5 = m5;
    force m5 = d;
    m5 = 1;
  end

  // A task call between the read and the force
  logic [7:0] m6;
  task automatic nop();
  endtask
  always_comb begin
    y6 = m6;
    nop();
    force m6 = d;
  end

  // Read, then $readmem
  logic [7:0] mem[4];
  always_comb begin
    y7 = mem[0];
    $readmemh("t_lint_always_comb_order_force_bad.mem", mem);
  end

endmodule
