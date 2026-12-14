// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A static member of a class, set before a save, survives the save and restore (--savable), and a
// change after the save is not restored
class Counter;
  static int count = 3;
  static function void bump(int by);
    count += by;
  endfunction
endclass

module t (
    input clk
);
  integer cyc = 0;
  bit restored = 0;

  export "DPI-C" function get_count;
  function int get_count();
    return Counter::count;
  endfunction

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if ($test$plusargs("save_restore") != 0 && !restored) begin
      restored = 1;
      `checkd(Counter::count, 42);
    end
    if (cyc == 0) begin
      Counter::bump(39);
    end
    else if (cyc == 1) begin
      if ($test$plusargs("save_restore") != 0) begin
        // Don't allow the restored model to run from time 0, it must run from a restore
        $write("%%Error: didn't really restore\n");
        `stop;
      end
    end
    else if (cyc == 70) begin
      Counter::bump(100);
    end
    else if (cyc == 99) begin
      `checkd(Counter::count, 142);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
