// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Disables of a task from a process of a fork in it: all of the task ends, and what follows the
// call goes on (IEEE 1800-2023 9.6.2)
class Cls #(
    int K = 0
);
  int x = 0;
  task run();
    fork
      begin
        #K;
        disable run;
        x += 100;
      end
      #9 x += 1000;
    join
    x += 10000;
  endtask
endclass

module t;
  int x_join = 0, x_block = 0, x_any = 0, x_none = 0, x_loop = 0, x_now = 0;

  task run_join();
    fork
      begin
        #2;
        disable run_join;
        x_join += 100;
      end
      #9 x_join += 1000;
    join
    x_join += 10000;
  endtask

  // In named blocks around and in the fork
  task run_block();
    begin : outer
      fork
        begin : inner
          #2;
          if (x_block == 0) disable run_block;
          x_block += 100;
        end
        #9 x_block += 1000;
      join
      x_block += 10000;
    end
  endtask

  // In a fork in a fork, after the task went on
  task run_any();
    fork
      fork
        begin
          #2;
          disable run_any;
          x_any += 100;
        end
        #9 x_any += 1000;
      join
      #1;
    join_any
    x_any += 1;
    #9;
    x_any += 10000;
  endtask

  task run_none();
    fork
      #2 disable run_none;
      #9 x_none += 1000;
    join_none
    x_none += 1;
    #5;
    x_none += 10000;
  endtask

  task run_loop();
    fork
      forever begin
        #1;
        ++x_loop;
        if (x_loop == 3) disable run_loop;
      end
      #9 x_loop += 1000;
    join
    x_loop += 10000;
  endtask

  // Before the other processes of the fork, and of one in it, start
  task run_now();
    fork
      disable run_now;
      #1 x_now += 100;
      fork
        #1 x_now += 1000;
      join
    join
    x_now += 10000;
  endtask

  initial begin
    automatic Cls #(2) c2 = new;
    automatic Cls #(4) c4 = new;
    run_join();
    `checkd($time, 2);
    `checkd(x_join, 0);
    run_block();
    `checkd($time, 4);
    `checkd(x_block, 0);
    run_any();
    `checkd($time, 6);
    `checkd(x_any, 1);
    run_none();
    `checkd($time, 8);
    `checkd(x_none, 1);
    run_loop();
    `checkd($time, 11);
    `checkd(x_loop, 3);
    run_now();
    `checkd($time, 11);
    fork
      c2.run();
      c4.run();
    join
    `checkd($time, 15);
    #20;
    `checkd(x_join, 0);
    `checkd(x_block, 0);
    `checkd(x_any, 1);
    `checkd(x_none, 1);
    `checkd(x_loop, 3);
    `checkd(x_now, 0);
    `checkd(c2.x, 0);
    `checkd(c4.x, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
