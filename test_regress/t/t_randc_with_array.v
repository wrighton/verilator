// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The elements of a randc array cycle (IEEE 1800-2023 18.4.2) across randomize() with
// calls

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A dynamic array sized by a class constraint
class RandcDyn;
  randc bit [1:0] q[];
  rand bit [3:0] y;
  constraint c {
    q.size() == 2;
    foreach (q[i]) q[i] != 0;
  }
endclass

// A fixed array
class RandcFixed;
  randc bit [1:0] f[2];
  rand bit [3:0] y;
  constraint c {foreach (f[i]) f[i] != 0;}
endclass

// Without class constraints
class RandcNone;
  randc bit [1:0] n[2];
endclass

module t;
  initial begin
    automatic RandcDyn dyn = new;
    automatic RandcFixed fixed = new;
    automatic RandcNone none = new;
    automatic int randomize_result;
    for (int trial = 0; trial < 3; ++trial) begin
      // Values seen in this cycle, per element
      automatic bit [3:0] dyn_seen[2] = '{0, 0};
      automatic bit [3:0] fixed_seen[2] = '{0, 0};
      automatic bit [3:0] none_seen[2] = '{0, 0};
      for (int i = 0; i < 3; ++i) begin
        // Alternating with randomize() without with
        if (i % 2 == 0) begin
          randomize_result = dyn.randomize() with {y < 4'd5;};
        end
        else begin
          randomize_result = dyn.randomize();
        end
        `checkd(randomize_result, 1);
        `checkd(dyn.q.size(), 2);
        foreach (dyn.q[k]) begin
          `checkd(dyn.q[k] == 0, 0);
          `checkd(dyn_seen[k][dyn.q[k]], 0);
          dyn_seen[k][dyn.q[k]] = 1;
        end

        randomize_result = fixed.randomize() with {y < 4'd5;};
        `checkd(randomize_result, 1);
        `checkd(fixed.y < 4'd5, 1);
        foreach (fixed.f[k]) begin
          `checkd(fixed.f[k] == 0, 0);
          `checkd(fixed_seen[k][fixed.f[k]], 0);
          fixed_seen[k][fixed.f[k]] = 1;
        end

        randomize_result = none.randomize() with {foreach (n[k]) n[k] != 0;};
        `checkd(randomize_result, 1);
        foreach (none.n[k]) begin
          `checkd(none.n[k] == 0, 0);
          `checkd(none_seen[k][none.n[k]], 0);
          none_seen[k][none.n[k]] = 1;
        end
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
