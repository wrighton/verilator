// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Memory must not grow with the executions of what a disable may end, but never does
module t;
  localparam int WARMUP = 300000;
  localparam int COUNT = 600000;
  localparam int MAX_GROWTH = 150000;  // KiB, more than a sanitizer keeps of freed memory

  bit stop_all = 1'b0;
  int n_block = 0, n_task = 0, n_fork = 0, n_made = 0;

  always @(posedge stop_all) begin
    disable main.b_block;
    disable tk;
    disable make;
    disable main.f_fork;
  end

  // Resident memory in KiB, or 0 if not known
  function automatic int memory();
    int fd, value;
    string line;
    fd = $fopen("/proc/self/status", "r");
    if (fd == 0) return 0;
    while ($fgets(line, fd) != 0) begin
      if ($sscanf(line, "VmRSS: %d", value) == 1) break;
    end
    $fclose(fd);
    return value;
  endfunction

  task automatic tk(int cycles);
    #(cycles);
    ++n_task;
  endtask

  // Ends at once, but what it made does not
  task automatic make(bit fork_one);
    if (fork_one) begin
      fork
        #(2 * WARMUP) ++n_made;
      join_none
    end
  endtask

  int mem_before = 0;

  initial begin : main
    repeat (WARMUP + COUNT) begin : b_block
      if (n_block == WARMUP) mem_before = memory();
      #1;
      ++n_block;
    end
    if (memory() > mem_before + MAX_GROWTH) begin
      $write("%%Error: block: %0d KiB, was %0d KiB\n", memory(), mem_before);
      `stop;
    end

    // Overlapping calls, one of them for the whole test
    fork
      tk(1000000000);
    join_none
    for (int i = 0; i < WARMUP + COUNT; ++i) begin
      if (i == WARMUP) mem_before = memory();
      fork
        tk(1 + i % 8);
      join_none
      #1;
    end
    if (memory() > mem_before + MAX_GROWTH) begin
      $write("%%Error: task: %0d KiB, was %0d KiB\n", memory(), mem_before);
      `stop;
    end

    repeat ((WARMUP + COUNT) / 2) begin
      if (n_fork == WARMUP) mem_before = memory();
      fork : f_fork
        #1 ++n_fork;
        #2 ++n_fork;
      join
    end
    if (memory() > mem_before + MAX_GROWTH) begin
      $write("%%Error: fork: %0d KiB, was %0d KiB\n", memory(), mem_before);
      `stop;
    end

    // Those still running end, and what those that completed made
    n_task = 0;
    make(1'b1);
    repeat (1000) make(1'b0);
    fork
      repeat (WARMUP) tk(1);
      tk(WARMUP + 1);
      tk(WARMUP + 3);
    join_none
    #(WARMUP + 2);
    `checkd(n_task, WARMUP + 1);
    stop_all = 1'b1;
    #(2 * WARMUP);
    `checkd(n_task, WARMUP + 1);
    `checkd(n_made, 0);
    `checkd(n_block, WARMUP + COUNT);
    `checkd(n_fork, WARMUP + COUNT);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
