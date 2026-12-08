// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A #0 of a program thread resumes once the chain of Reactive region wakeups
// it starts in assertion actions waiting on events has drained, also without a
// #0 in an assertion action (IEEE 1800-2023 4.4.2.7, 4.5)

interface chain_if;
  bit clk;
  bit kick;
  bit mid;
  bit ready;
endinterface

program chain_prog (chain_if b);
  initial begin
    #2;
    b.kick = 1;
    #0;
    `checkd(b.ready, 1);
    // Keep the program, and so the simulation, running past the final check
    #10;
  end
endprogram

module t;
  chain_if b ();
  chain_prog p (b);

  assert property (@(posedge b.clk) 1'b1) begin
    @(posedge b.kick);
    b.mid = 1;
  end

  assert property (@(posedge b.clk) 1'b1) begin
    @(posedge b.mid);
    b.ready = 1;
  end

  initial begin
    #1;
    b.clk = 1;
    #3;
    `checkd(b.ready, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
