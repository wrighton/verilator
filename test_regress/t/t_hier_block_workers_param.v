// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);

`ifdef TEST_NAME_UNDERSCORES
 `define PAR par__x
 `define PAR_NAME "par__x"
`else
 `define PAR par
 `define PAR_NAME "par"
`endif
// verilog_format: on

`ifdef VERILATOR
`verilator_config
hier_workers -module `PAR_NAME -workers 2
`verilog
`endif

// Its library's name has the parameter's value
module `PAR #(
    parameter int STEP = 1
) (
    input logic clk,
    input logic [31:0] in,
    output logic [31:0] sum
);
  /*verilator hier_block*/
  localparam int REGS = 16;  // Independent, to use both threads
  logic [31:0] r[REGS];
  for (genvar i = 0; i < REGS; ++i) begin : g
    initial r[i] = 0;
    always @(posedge clk) begin
      for (int j = 0; j < 20; ++j) r[i][j] <= r[i][j] ^ (^(in * j)) ^ r[i][j+1];
      r[i][31:20] <= r[i][31:20] + 12'(in * STEP + i);
    end
  end
  always_comb begin
    sum = 0;
    for (int i = 0; i < REGS; ++i) sum += 32'(r[i][31:20]);
  end
endmodule

module t (
    input clk
);
  localparam int PARS = 4;
  logic [31:0] cyc = 0;
  logic [31:0] sum[PARS];

  for (genvar i = 0; i < PARS; ++i) begin : g
    `PAR #(
        .STEP(i + 3)
    ) u_par (
        .clk(clk),
        .in(cyc),
        .sum(sum[i])
    );
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 10) begin
      for (int i = 0; i < PARS; ++i) `checkh(sum[i], 16 * 45 * (i + 3) + 10 * 120);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
