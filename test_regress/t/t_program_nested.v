// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// IEEE 1800-2023 24.3: a nested program without ports is implicitly instantiated once
module sub #(
    parameter int DELAY = 1
) (
    output int done
);
  program ps;
    initial #DELAY done = DELAY;
  endprogram
endmodule

interface ifc;
  int seen = 0;
  program pi;
    initial seen = 7;
  endprogram
endinterface

module t;
  int shared = 0;
  int ticks = 0;
  int done3;
  int done7;

  sub #(3) u_sub3 (.done(done3));
  sub #(7) u_sub7 (.done(done7));
  ifc u_ifc ();

  program p1;
    int local1 = 5;
    initial begin
      shared += 1;
      // Killed when the initial procedures of p1 end, at time 10 (IEEE 1800-2023 24.7)
      fork
        forever #3 ++ticks;
      join_none
      #10;
    end
    final `checkd(shared, 2);
  endprogram

  program automatic p2;
    // Automatic, the default lifetime of the program
    task count(output int o);
      int k;
      ++k;
      o = k;
    endtask
    int r1;
    int r2;
    initial begin
      count(r1);
      count(r2);
      #20 ++shared;
    end
  endprogram

  extern program p_empty;
  program p_empty;
  endprogram

  // Initial procedures outside programs do not delay the implicit $finish
  initial #100 $stop;

  final begin
    // Implicit $finish once the initial procedures of all programs have ended
    `checkd($time, 20);
    `checkd(ticks, 3);
    `checkd(p1.local1, 5);
    `checkd(p2.r1, 1);
    `checkd(p2.r2, 1);
    `checkd(done3, 3);
    `checkd(done7, 7);
    `checkd(u_ifc.seen, 7);
    $write("*-* All Finished *-*\n");
  end
endmodule
