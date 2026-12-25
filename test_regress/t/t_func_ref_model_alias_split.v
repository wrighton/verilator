// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Parts split off a task with an argument passed by reference, as from its fork items, read
// through the argument the value the task writes to the variable it refers to

module t;
  int g;
  int readFirst;
  int readLast;
  int other;

  class C;
    task forked(const ref int a, input int k);
      fork
        begin
          #1;
          if (k > 0) begin
            readFirst = a;
            g = 7;
            readLast = a;
            other = other + 1;
            other = other + 2;
            other = other + 3;
            other = other + 4;
            other = other + 5;
            other = other + 6;
            other = other + 7;
            other = other + 8;
            other = other + 9;
            other = other + 10;
            other = other + 11;
            other = other + 12;
            other = other + 13;
            other = other + 14;
            other = other + 15;
            other = other + 16;
            other = other + 17;
            other = other + 18;
            other = other + 19;
            other = other + 20;
          end
        end
        begin
          #2;
        end
      join
    endtask
    task timed(const ref int a, input int k);
      #1;
      if (k > 0) begin
        readFirst = a;
        g = 6;
        readLast = a;
        other = other + 1;
        other = other + 2;
        other = other + 3;
        other = other + 4;
        other = other + 5;
        other = other + 6;
        other = other + 7;
        other = other + 8;
        other = other + 9;
        other = other + 10;
        other = other + 11;
        other = other + 12;
        other = other + 13;
        other = other + 14;
        other = other + 15;
        other = other + 16;
        other = other + 17;
        other = other + 18;
        other = other + 19;
        other = other + 20;
      end
    endtask
  endclass

  initial begin
    automatic C c = new;
    g = 3;
    c.forked(g, 1);
    `checkd(readFirst, 3);
    `checkd(readLast, 7);
    g = 3;
    c.timed(g, 1);
    `checkd(readFirst, 3);
    `checkd(readLast, 6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
