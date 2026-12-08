// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// The object a wait reads an element of, replaced while waiting, is no longer needed by the
// wait, nor the frame of a process killed while waiting, so memory use must not grow with the
// number of objects replaced, or of processes killed

class Obj;
  int data[4095];
  bit [2:0] flags[3];
endclass

class Holder;
  Obj obj;
endclass

class Waiter;
  int data[4095];
  bit [2:0] flags[3];

  task run();
    wait (flags[2] == 3'd5);
  endtask
endclass

module t;
  localparam int COUNT = 2000;

  Holder h = new;
  int hits = 0;
  Waiter w;

  initial begin
    h.obj = new;
    fork
      automatic int k = 2;
      begin
        wait (h.obj.flags[k] == 3'd5);
        ++hits;
      end
    join_none
    for (int i = 0; i < COUNT; ++i) begin
      #1;
      h.obj = new;
      h.obj.data[4094] = i;
    end
    #1;
    `checkd(hits, 0);
    h.obj.flags[2] = 3'd5;
    #1;
    `checkd(hits, 1);
    for (int i = 0; i < COUNT; ++i) begin
      w = new;
      fork : f_kill
        w.run();
      join_none
      #1;
      disable f_kill;
    end
    #1;
    `checkd(hits, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
