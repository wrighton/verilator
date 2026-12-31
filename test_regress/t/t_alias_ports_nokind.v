// DESCRIPTION: Verilator: Alias of ports declared without a port kind
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2025 Antmicro
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t;
  // The ports omit the port kind, so are nets (IEEE 1800-2023 23.2.2.3)
  logic [31:0] value = 32'hd70a4497;
  wire [31:0] a = value;
  wire [31:0] b;
  sub s (
      .a(a),
      .b(b)
  );

  initial begin
    #1;
    `checkh(b, 32'hd70a4497);
    value = 32'h5aef0c8d;
    #1;
    `checkh(b, 32'h5aef0c8d);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module sub (
    inout [31:0] a,
    inout [31:0] b
);
  alias a = b;
endmodule
