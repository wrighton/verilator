// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A block that waits only in a task exported to the DPI import it calls is ended by a disable
module t;
  export "DPI-C" task wait_some;
  import "DPI-C" context task call_wait_some();

  task wait_some();
    #5;
  endtask

  int n = 0;
  initial begin
    begin : b_import
      call_wait_some();
      n += 1;
    end
    n += 10;
    `checkd($time, 2);
  end
  initial #2 disable b_import;

  initial begin
    #9;
    `checkd(n, 10);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
