// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;

  int ran = 0;

  export "DPI-C" task dpi_export_delay;
  task dpi_export_delay();
    #1;
    ran = ran + 1;
  endtask

  import "DPI-C" context task dpi_await_task();

  initial begin
    dpi_await_task();
    `checkd(ran, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule

`ifdef VERILATOR
`verilator_config
profile_data -hier-dpi "dpi_await_task" -cost 64'd80000
`verilog
`endif
