// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// An 'if' without 'else' is taken as often as its share of the solutions (IEEE 1800-2023 18.5.9)
class One;
  rand bit [1:0] sel;
  rand bit [7:0] len;
  constraint c {if (sel == 1) len inside {[0 : 99]};}
endclass

class Bit;
  rand bit sel;
  rand bit [7:0] len;
  constraint c {if (sel == 1) len < 100;}
endclass

// Several branches, of several variables
class Chain;
  rand bit [1:0] sel;
  rand bit [7:0] len;
  rand bit [7:0] addr;
  constraint c {
    if (sel == 1) {
      len < 200;
      addr < 200;
    } else if (sel == 2) {
      len < 100;
    }
  }
endclass

// Wide, so the branch is almost never taken
class Wide;
  rand bit [1:0] sel;
  rand bit [31:0] len;
  constraint c {if (sel == 1) len inside {[0 : 19]};}
endclass

class Rows;
  rand bit [1:0] sels[4];
  rand bit [7:0] lens[4][2];
  constraint c {foreach (lens[i, j]) if (sels[i] == 1) lens[i][j] inside {[0 : 179]};}
endclass

class Holder;
  rand One one;
  function new;
    one = new;
  endfunction
endclass

module t;
  localparam int CALLS = 300;

  initial begin
    automatic One same = new;
    automatic Wide wide_same = new;
    automatic int counts[8] = '{0, 0, 0, 0, 0, 0, 0, 0};
    automatic int chain_counts[4] = '{0, 0, 0, 0};
    automatic int ok;
    for (int n = 0; n < CALLS; ++n) begin
      automatic One one = new;
      automatic Bit one_bit = new;
      automatic Chain chain = new;
      automatic Wide wide = new;
      automatic Rows rows = new;
      automatic Holder holder = new;
      one.srandom(n);
      one_bit.srandom(n);
      chain.srandom(n);
      wide.srandom(n);
      rows.srandom(n);
      holder.srandom(n);
      ok = one.randomize();
      `checkd(ok, 1);
      `checkd(one.sel == 1 && one.len > 99, 1'b0);
      counts[0] += int'(one.sel == 1);
      ok = same.randomize();
      `checkd(ok, 1);
      counts[1] += int'(same.sel == 1);
      ok = one_bit.randomize();
      `checkd(ok, 1);
      `checkd(one_bit.sel && one_bit.len > 99, 1'b0);
      counts[2] += int'(one_bit.sel);
      ok = chain.randomize();
      `checkd(ok, 1);
      `checkd(chain.sel == 1 && (chain.len > 199 || chain.addr > 199), 1'b0);
      `checkd(chain.sel == 2 && chain.len > 99, 1'b0);
      ++chain_counts[chain.sel];
      ok = wide.randomize();
      `checkd(ok, 1);
      counts[3] += int'(wide.sel == 1);
      ok = wide_same.randomize();
      `checkd(ok, 1);
      counts[4] += int'(wide_same.sel == 1);
      ok = rows.randomize();
      `checkd(ok, 1);
      foreach (rows.sels[i]) begin
        `checkd(rows.sels[i] == 1 && (rows.lens[i][0] > 179 || rows.lens[i][1] > 179), 1'b0);
        counts[5] += int'(rows.sels[i] == 1);
      end
      ok = holder.randomize();
      `checkd(ok, 1);
      counts[6] += int'(holder.one.sel == 1);
    end
    // 100 of 868 solutions, so 35 expected, standard deviation 6
    `check_range(counts[0], 8, 65);
    `check_range(counts[1], 8, 65);
    `check_range(counts[6], 8, 65);
    // 100 of 356, so 84, standard deviation 8
    `check_range(counts[2], 45, 125);
    // 256, 156, 100 and 256 of 768, so 100, 61, 39 and 100
    `check_range(chain_counts[0], 60, 140);
    `check_range(chain_counts[1], 25, 97);
    `check_range(chain_counts[2], 10, 70);
    `check_range(chain_counts[3], 60, 140);
    `check_range(counts[3], 0, 3);
    `check_range(counts[4], 0, 3);
    // 0.494 of 3.494 for each row, so 170 of 1200, standard deviation 12
    `check_range(counts[5], 105, 235);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
