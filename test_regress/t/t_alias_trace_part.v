// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Traced nets and ports that are aliases of parts of others
`define STRINGIFY(x) `"x`"

module t;
  logic [31:0] val = 32'h12345678;
  wire [31:0] x = val;
  wire [31:0] y;
  swap u_swap (
      .a(x),
      .b(y)
  );

  wire [7:0] p, q;
  alias p[3:0] = q[7:4];
  alias p[7:4] = q[3:0];
  assign p = val[7:0];

  wire [7:0] r, s;
  alias r = s;
  assign r = val[15:8];

  initial begin
    $dumpfile({`STRINGIFY(`TEST_OBJ_DIR), "/simx.vcd"});
    $dumpvars;
    #10;
    val = 32'h000000a5;
    #10;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module swap (
    inout wire [31:0] a,
    inout wire [31:0] b
);
  wire [31:0] c;
  alias {a[7:0], a[15:8], a[23:16], a[31:24]} = b;
  alias c = b;
endmodule
