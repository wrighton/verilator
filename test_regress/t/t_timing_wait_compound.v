// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Compound assignments and increments directly after a wait or an event control, whose target is
// at a position evaluated once, in a statement of its own
module t;
  class Cls;
    int count = 0;
    int values[4];
    function int next();
      ++count;
      return count;
    endfunction
    task run();
      wait (tick == 2) values[queue.size()] += 4;
    endtask
  endclass

  function automatic int through_handle(Cls handle);
    ++handle.count;
    return handle.count;
  endfunction

  int queue[$] = '{7, 8};
  int assoc[int];
  int values[4];
  int result;
  logic [79:0] bits;
  logic [7:0] tick = 0;
  Cls c = new;

  logic [31:0] ignored = 0;
  Cls ignored_calls = new;
  int ignored_values[4];

  initial #1 tick = 2;

  initial begin
    wait (tick == 2) bits = '0;
    wait (tick == 2) bits[queue.size()+:4] ^= 4'd5;
    `checkh(bits, 80'h14);
    wait (tick == 2) bits[$bits(assoc.exists(1))+:4] ^= 4'd5;
    `checkh(bits, 80'h500000014);
    wait (tick == 2) values[queue.size()]++;
    `checkh(values[2], 1);
    wait (tick == 2) --values[queue.size()];
    `checkh(values[2], 0);
    wait (tick == 2) values[queue.pop_front()&3] += 2;
    `checkh(values[3], 2);
    `checkh(queue.size(), 1);
    wait (tick == 2) result = (values[queue.size()] += 3);
    `checkh(result, 3);
    `checkh(values[1], 3);
    wait (tick == 2) values[c.next()] -= 1;
    `checkh(values[1], 2);
    `checkh(c.count, 1);
    wait (tick == 2) values[through_handle(c)&3] += 5;
    `checkh(values[2], 5);
    `checkh(c.count, 2);
    assoc[3] = 9;
    wait (tick == 2) bits[32'(assoc.exists(3))+:4] ^= 4'd5;
    `checkh(bits, 80'h50000001e);
    wait (tick == 2) bits[assoc.exists(3)+:4] ^= 4'd5;
    `checkh(bits, 80'h500000014);
    c.run();
    `checkh(c.values[1], 4);
    fork
      #1 tick = 3;
      @(tick) values[queue.size()] <<= 1;
    join
    `checkh(values[1], 4);
    #1 values[queue.size()]--;
    `checkh(values[1], 3);

    `checkh(ignored, 32'h50501);
    `checkh(ignored_values[1], 9);
    `checkh(ignored_calls.count, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end

  // The statement is executed at once if the control is ignored
  // verilator timing_off
  initial begin
    int sizes[$];
    sizes = '{1};
    ignored = 1;
    @(tick) ignored[8*sizes.size()+:4] ^= 4'd5;
    wait (tick == 9) ignored[16*sizes.size()+:4] ^= 4'd5;
    @(tick) ignored_values[sizes.size()] += 7;
    @(tick) ignored_values[through_handle(ignored_calls)] += 2;
  end
  // verilator timing_on
endmodule
