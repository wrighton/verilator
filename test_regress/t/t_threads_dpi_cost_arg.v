// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`ifdef VERILATOR
`verilator_config
profile_data -hier-dpi "dpi_work" -cost 64'd100000
`verilog
`endif

module t (
    input clk
);
  import "DPI-C" function int dpi_work(input int id);

  int cyc = 0;
  int id = 0;
  int sum1 = 0;
  int sum2 = 0;

  // Imports not of a library, so not ordered, although they pass the same variable
  always @(posedge clk) sum1 <= sum1 + dpi_work(id);
  always @(posedge clk) sum2 <= sum2 ^ dpi_work(id);

  always @(negedge clk) id = id + 1;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 10) begin
      if (sum1 == 0) $stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
