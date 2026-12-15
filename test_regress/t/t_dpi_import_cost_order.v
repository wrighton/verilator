// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

`ifndef T_XOR
`define T_XOR 3
`endif

import "DPI-C" function int dpi_big_a(input int a);
import "DPI-C" function int dpi_big_b(input int a);

module t (
    input clk
);

  int cyc = 0;
  int r_a = 0;
  int r_b = 0;
  int r_c = 0;

  always @(posedge clk) r_a <= dpi_big_a(cyc);
  always @(posedge clk) r_b <= dpi_big_b(cyc);
  always @(posedge clk) begin
    cyc <= cyc + 1;
    r_c <= cyc ^ `T_XOR;
    if (cyc == 3) begin
      `checkd(r_a, 3);
      `checkd(r_b, 4);
      `checkd(r_c, 2 ^ `T_XOR);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule

`ifdef VERILATOR
`verilator_config
profile_data -hier-dpi "dpi_big_a" -cost 64'd3000000000
profile_data -hier-dpi "dpi_big_b" -cost 64'd30000000000
`verilog
`endif
