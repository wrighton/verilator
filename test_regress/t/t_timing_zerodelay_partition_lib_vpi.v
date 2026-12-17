// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

`ifdef PROCESS_TOP
module t;
  import "DPI-C" function int peek(input string name);

  logic clk = 1'b0;

  // C code after #0 reads through the VPI a public variable of a library created
  // without --vpi, so the library updated by what changed before the #0 runs before it
  logic [6:0] d = 7'd0;
  logic [6:0] y;
  libchild u (
      .d(d),
      .y(y)
  );
  int seen = 0;
  always @(posedge clk) d = d + 7'd5;
  always @(posedge clk) begin
    #0 seen = peek("t.u.pub");
  end

  initial begin
    for (int i = 1; i <= 20; ++i) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
      `checkd(y, 7'(5 * i + 3));
      `checkd(seen, 5 * i + 3);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

`else
module libchild (
    input logic [6:0] d,
    output logic [6:0] y
);
  logic [6:0] pub  /*verilator public_flat_rd*/;
  assign pub = d + 7'd3;
  assign y = pub;
endmodule
`endif
