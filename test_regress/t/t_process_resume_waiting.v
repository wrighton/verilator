// DESCRIPTION: Verilator: Verilog Test module
//
// std::process::resume() of a process that is not suspended, waiting on a delay or finished, has
// no effect, so status() reads the state it had (IEEE 1800-2023 9.7)
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  process p;
  initial begin
    p = process::self();
    #100;
  end

  initial begin
    #10;
    `checkd(p.status(), process::WAITING);
    p.resume();
    `checkd(p.status(), process::WAITING);
    #200;
    `checkd(p.status(), process::FINISHED);
    p.resume();
    `checkd(p.status(), process::FINISHED);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
