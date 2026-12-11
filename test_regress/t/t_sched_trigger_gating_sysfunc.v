// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Triggers on system functions whose value changes with simulation state, without a write of
// their arguments, fire as often as it changes

module t;
  // A formatted time, which $timeformat changes with the time unchanged, with a constant and with
  // a variable format
  time stamp = 0;
  string stamp_format = "%0t";
  int n_stamp = 0;
  int n_stamp_format = 0;
  always @($sformatf("%0t", stamp)) n_stamp++;
  always @($sformatf(stamp_format, stamp)) n_stamp_format++;
  initial begin
    $timeformat(-9, 0, "ns", 0);
    #1 stamp = 1000;
    #1;
    begin
      automatic int n_stamp_was = n_stamp;
      automatic int n_stamp_format_was = n_stamp_format;
      $timeformat(-6, 0, "us", 0);
      #1;
      `checkd(n_stamp, n_stamp_was + 1);
      `checkd(n_stamp_format, n_stamp_format_was + 1);
    end
  end

  // A plusarg test, which arguments the C++ code adds change
  import "DPI-C" context function void dpi_add_plusarg();
  int n_plusarg = 0;
  always @(posedge 1'($test$plusargs("gating_late_arg"))) n_plusarg++;
  initial begin
    #1;
    `checkd($test$plusargs("gating_late_arg"), 0);
    dpi_add_plusarg();
    #1;
    `checkd($test$plusargs("gating_late_arg"), 1);
    `checkd(n_plusarg, 1);
  end

  initial begin
    #4;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
