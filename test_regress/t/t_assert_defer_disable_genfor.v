// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each iteration of a generate loop has its own blocks, so a disable in one flushes no deferred
// assertion report of the others (IEEE 1800-2023 16.4.4, 27.4)
module t;
  bit clk = 1'b0;

  for (genvar i = 0; i < 3; ++i) begin : g
    int n_outer = 0, n_label = 0, n_final = 0, n_fork = 0;
    function automatic void hit_outer();
      ++n_outer;
    endfunction
    function automatic void hit_label();
      ++n_label;
    endfunction
    function automatic void hit_final();
      ++n_final;
    endfunction
    function automatic void hit_fork();
      ++n_fork;
    endfunction
    always @(posedge clk) begin : b_outer
      assert #0 (0)
      else hit_outer();
    end
    always @(posedge clk) begin : b_label
      a_label : assert #0 (0)
      else hit_label();
      if (i == 1) disable a_label;
    end
    always @(posedge clk) begin : b_final
      assert final (0)
      else hit_final();
    end
    always @(posedge clk)
      fork
        begin : b_fork
          assert #0 (0)
          else hit_fork();
          #1;
        end
      join
    if (i == 0) begin : g_kill
      always @(posedge clk) begin
        #0;
        disable b_outer;
        disable b_final;
        disable b_fork;
      end
    end
  end

  initial begin
    for (int n = 1; n <= 3; ++n) begin
      #5;
      clk = 1'b1;
      #5;
      clk = 1'b0;
      `checkd(g[0].n_outer, 0);
      `checkd(g[1].n_outer, n);
      `checkd(g[2].n_outer, n);
      `checkd(g[0].n_label, n);
      `checkd(g[1].n_label, 0);
      `checkd(g[2].n_label, n);
      `checkd(g[0].n_final, 0);
      `checkd(g[1].n_final, n);
      `checkd(g[2].n_final, n);
      `checkd(g[0].n_fork, 0);
      `checkd(g[1].n_fork, n);
      `checkd(g[2].n_fork, n);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
