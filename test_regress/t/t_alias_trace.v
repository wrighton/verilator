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
  join_ports u_join_ports (
      .a(x),
      .b(y)
  );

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

module join_ports (
    inout wire [31:0] a,
    inout wire [31:0] b
);
  wire [31:0] c;
  alias a = b;
  alias c = b;
endmodule
