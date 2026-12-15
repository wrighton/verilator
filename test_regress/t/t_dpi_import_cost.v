// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

import "DPI-C" function int dpi_huge_a(input int a);
import "DPI-C" function int dpi_huge_b(input int a);
import "DPI-C" task dpi_task();
import "DPI-C" function int dpi_light(input int a);
import "DPI-C" function int dpi_plain(input int a);

module t (
    input clk
);

  int cyc = 0;
  int r_a = 0;
  int r_b = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    r_a <= dpi_huge_a(cyc);
    r_b <= dpi_huge_b(cyc);
    if (cyc == 1) begin
      `checkd(r_a, 1);
      `checkd(r_b, 2);
    end
    if (cyc == 3) begin
      `checkd(r_a, 3);
      `checkd(r_b, 4);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  final begin
    int rl;
    int rp;
    dpi_task();
    rl = dpi_light(10);
    rp = dpi_plain(10);
    `checkd(rl, 11);
    `checkd(rp, 13);
  end

endmodule

`ifdef VERILATOR
`verilator_config
profile_data -hier-dpi "dpi_huge_a" -cost 64'd3000000000
profile_data -hier-dpi "dpi_huge_b" -cost 64'd18446744073709551615
profile_data -hier-dpi "dpi_task" -cost 64'd70000
profile_data -hier-dpi "dpi_light" -cost 64'd1
`verilog
`endif
