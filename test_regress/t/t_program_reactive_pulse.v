// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A pulse a program thread writes around a #0 is an edge for the design, also
// in a design without other Reactive region logic (IEEE 1800-2023 4.4.2.6,
// 24.3.1)

interface pulse_if;
  bit x;
endinterface

program pulse_prog (pulse_if b);
  initial begin
    #1;
    b.x = 1;
    #0;
    b.x = 0;
    // Keep the program, and so the simulation, running past the check
    #10;
  end
endprogram

module t;
  pulse_if pb ();
  pulse_prog pp (pb);
  int hits = 0;
  always @(posedge pb.x) ++hits;

  initial begin
    #3;
    `checkd(hits, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
