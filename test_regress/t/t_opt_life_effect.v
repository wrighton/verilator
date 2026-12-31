// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The side effects in a value that is overwritten before it is read, or never read, still happen
module t (
    input clk
);

  class Holder;
    int items[$] = '{1, 2, 3, 4, 5, 6, 7, 8};
  endclass

  int cyc = 0;
  int arr[9] = '{8, 7, 6, 5, 4, 3, 2, 1, 0};
  int q_index[$] = '{1, 2, 3, 4, 5, 6, 7, 8};
  int q_cond[$] = '{1, 2, 3, 4, 5, 6, 7, 8};
  int q_arg[$] = '{1, 2, 3, 4, 5, 6, 7, 8};
  int q_loop[$] = '{1, 2, 3, 4, 5, 6, 7, 8};
  int q_local[$] = '{1, 2, 3, 4, 5, 6, 7, 8};
  int q_both[$] = '{1, 2, 3, 4, 5, 6, 7, 8};
  int q_two[2][$] = '{'{1, 2, 3, 4}, '{5, 6, 7, 8}};
  Holder holder = new;
  bit one = 1'b1;
  int sum = 0;
  int fd;
  int pos;
  int x;

  function automatic int unused_arg(input int unused);
    return 5;
  endfunction
  function automatic void add_other(input int unused, input int value);
    sum += value;
  endfunction

  initial begin
    x = arr[q_index.pop_front()];
    x = arr[arr[q_index.pop_back()]];
    x = arr[q_index.pop_front()] + arr[q_index.pop_front()];
    x = 5;
    `checkd(q_index.size(), 4);

    x = one ? q_cond.pop_front() : 1;
    x = arr[q_cond.pop_front()] > 3 ? 1 : 2;
    x = 6;
    `checkd(q_cond.size(), 6);

    x = unused_arg(q_arg.pop_front());
    x = unused_arg(arr[q_arg.pop_front()]);
    void'(unused_arg(q_arg.pop_front()));
    `checkd(q_arg.size(), 5);

    repeat (3) x = arr[q_loop.pop_front()];
    x = 7;
    repeat (3) x = unused_arg(q_loop.pop_front());
    `checkd(q_loop.size(), 2);

    begin
      automatic int never_read;
      never_read = arr[q_local.pop_front()];
    end
    `checkd(q_local.size(), 7);

    x = arr[q_two[1].pop_front()];
    x = arr[holder.items.pop_front()];
    x = 8;
    `checkd(q_two[0].size(), 4);
    `checkd(q_two[1].size(), 3);
    `checkd(holder.items.size(), 7);

    fd = $fopen(`__FILE__, "r");
    x = $fgetc(fd);
    x = arr[$fgetc(fd) & 7];
    x = 9;
    pos = $ftell(fd);
    $fclose(fd);
    `checkd(pos, 2);
    `checkd(x, 9);
  end

  // Several in one block, each in order
  always @(posedge clk) begin
    if (cyc == 1 || cyc == 2) begin
      automatic int last;
      last = arr[q_both.pop_front()];
      last = 1;
      add_other(q_both.pop_front(), 9);
      last = q_both.pop_front();
      if (cyc == 1) `checkd(last, 3);
    end
    if (cyc == 3) begin
      `checkd(q_both.size(), 2);
      `checkd(q_both[0], 7);
      `checkd(sum, 18);
    end
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 4) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
