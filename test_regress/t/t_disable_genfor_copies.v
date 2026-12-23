// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each iteration of a generate loop has its own blocks, forks and tasks, so a disable in one
// leaves those of the others running (IEEE 1800-2023 9.6.2, 27.4)
module t;
  bit clk = 1'b0;
  always #5 clk = ~clk;  // Rises at 5, 15, 25 and so on

  for (genvar i = 0; i < 3; ++i) begin : g
    // A fork with a timeout
    int n_fork = 0;
    initial begin
      fork : f
        begin
          #(10 * (i + 1));
          n_fork += 1;
          disable f;
        end
        begin
          #25;
          n_fork += 10;
          disable f;
        end
      join
      n_fork += 100;
    end

    // The same with a named block
    int n_block = 0;
    initial begin
      begin : b
        fork
          begin
            #(10 * (i + 1));
            n_block += 1;
            disable b;
          end
          begin
            #25;
            n_block += 10;
            disable b;
          end
        join
        n_block += 1000;
      end
      n_block += 100;
    end

    // A block and a task disabled by another process, in one iteration
    int n_always = 0;
    always begin : ba
      @(posedge clk);
      #2;
      ++n_always;
    end
    int n_task = 0;
    task tk();
      #2;
      ++n_task;
    endtask
    always @(posedge clk) tk();
    if (i == 1) begin : g_kill
      always @(posedge clk) begin
        #1;
        disable ba;
        disable tk;
      end
    end

    // In a loop in the loop
    for (genvar j = 0; j < 2; ++j) begin : h
      int n = 0;
      initial begin : bn
        #20;
        ++n;
      end
      if (i == 2 && j == 0) begin : g_kill
        initial begin
          #10;
          disable bn;
        end
      end
    end
  end

  // Without a begin-end
  int n_plain[2] = '{0, 0};
  for (genvar i = 0; i < 2; ++i)
  initial
    fork : fp
      begin
        #(10 * (i + 1));
        ++n_plain[i];
        disable fp;
      end
      #100 n_plain[i] += 10;
    join

  initial begin
    #60;
    `checkd(g[0].n_fork, 101);
    `checkd(g[1].n_fork, 101);
    `checkd(g[2].n_fork, 110);
    `checkd(g[0].n_block, 101);
    `checkd(g[1].n_block, 101);
    `checkd(g[2].n_block, 110);
    `checkd(g[0].n_always, 6);
    `checkd(g[1].n_always, 0);
    `checkd(g[2].n_always, 6);
    `checkd(g[0].n_task, 6);
    `checkd(g[1].n_task, 0);
    `checkd(g[2].n_task, 6);
    `checkd(g[0].h[0].n, 1);
    `checkd(g[0].h[1].n, 1);
    `checkd(g[1].h[0].n, 1);
    `checkd(g[1].h[1].n, 1);
    `checkd(g[2].h[0].n, 0);
    `checkd(g[2].h[1].n, 1);
    #100;
    `checkd(n_plain[0], 1);
    `checkd(n_plain[1], 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
