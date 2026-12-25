// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package Pkg;
  int v;
endpackage

// Nonblocking assignments in productions
module t;

  typedef struct {int m;} struct_t;

  // Variable, element, member, bits, concatenation and stream
  initial begin
    static int v = 0;
    static int arr[4] = '{default: 0};
    static struct_t st = '{0};
    static bit [6:0] bits = '0;
    static bit [2:0] hi = '0;
    static bit [6:0] lo = '0;
    static bit [15:0] stream = '0;
    static int blocking = 0;
    #1;
    for (int start = 5; start <= 60; start += 55) begin
      automatic int old = v;
      randsequence(main)
        main : simple rest;
        simple : { v <= start; blocking = start; };
        rest : {
          arr[blocking%4] <= start + 1;
          st.m <= start + 2;
          bits[4:2] <= start[2:0];
          {hi, {lo}} <= 10'(start * 9);
          {<<8{stream}} <= 16'(start);
        };
      endsequence
      `checkd(v, old);
      `checkd(blocking, start);
      #1;
      `checkd(v, start);
      `checkd(arr[start%4], start + 1);
      `checkd(st.m, start + 2);
      `checkd(bits[4:2], start[2:0]);
      `checkd({hi, lo}, 10'(start * 9));
      `checkd(stream, 16'(start * 256));
    end
  end

  // The variable assigned is also read, and written by blocking assignments
  initial begin
    static int v = 0;
    #1;
    for (int start = 5; start <= 60; start += 55) begin
      randsequence(main)
        main : {
          v <= start;
          #1;
          v = v + 1;
          `checkd(v, start + 1);
          v <= v + 10;
        };
      endsequence
      `checkd(v, start + 1);
      #1;
      `checkd(v, start + 11);
      randsequence(main)
        main : rand join add keep;
        add : { v <= v + 20; };
        keep : { `checkd(v, start + 11); };
      endsequence
      `checkd(v, start + 11);
      #1;
      `checkd(v, start + 31);
    end
  end

  // Automatic variables as delay, and as index written in the target, which is done immediately
  function automatic int next(inout int i);
    i = i + 1;
    return i;
  endfunction
  int idx_arr[8];
  int idx_hi;
  int delayed;
  task automatic index_task(int start);
    int i = start;
    int old = delayed;
    randsequence(main)
      main : first second late;
      first : { idx_arr[i++] <= start + 10; #1; };
      second : { {idx_hi, idx_arr[next(i)]} <= {start, start + 20}; #1; };
      // verilator lint_off ZERODLY
      late : { delayed <= #(i) start + 30; };
    endsequence
    `checkd(i, start + 2);
    #(start + 1) `checkd(delayed, old);
    // verilator lint_on ZERODLY
    #2 `checkd(delayed, start + 30);
    `checkd(idx_arr[start], start + 10);
    `checkd(idx_hi, start);
    `checkd(idx_arr[start+2], start + 20);
  endtask
  initial begin
    index_task(1);
    index_task(4);
  end

  // A variable of a package, and a clocking output
  bit cb_clk;
  int cb_out;
  clocking cb @(posedge cb_clk);
    output cb_out;
  endclocking
  initial begin
    for (int start = 5; start <= 60; start += 55) begin
      #1 cb_clk = 1;
      randsequence(main)
        main : { Pkg::v <= start; cb.cb_out <= start + 1; };
      endsequence
      `checkd(Pkg::v, start == 5 ? 0 : 5);
      `checkd(cb_out, start == 5 ? 0 : 6);
      #1 cb_clk = 0;
      `checkd(Pkg::v, start);
      `checkd(cb_out, start + 1);
    end
  end

  // A production calling itself
  initial begin
    static int count = 0;
    static int arr[8] = '{default: 0};
    #1;
    randsequence(main)
      main : { ++count; arr[count] <= count * 10; if (count == 5) break; } main;
    endsequence
    `checkd(arr[5], 0);
    #1;
    for (int i = 1; i <= 5; ++i) `checkd(arr[i], i * 10);
  end

  // Members of a class
  class Cls;
    int m;
    static int s;
    task run(int start);
      int old = m;
      randsequence(main)
        main : { m <= start; s <= start + 1; };
      endsequence
      `checkd(m, old);
      #1;
      `checkd(m, start);
      `checkd(s, start + 1);
    endtask
  endclass
  initial begin
    static Cls c = new;
    #1;
    c.run(5);
    c.run(60);
  end

  // The updates are seen by other logic, also those of a production with a reference to a member
  // as argument, or using a variable that a fork uses too
  bit clk;
  always #5 clk = !clk;
  int cyc;
  int inl;
  int noinl;
  int noinl_arr[4];
  int captured;
  int comb;
  int seen;
  int last_comb;
  int changes;
  always_comb comb = inl + noinl + noinl_arr[1];
  always @(posedge clk) seen <= comb;
  always @(noinl) changes = changes + 1;
  always @(posedge clk) begin
    static struct_t st = '{0};
    st.m = cyc * 3;
    cyc <= cyc + 1;
    randsequence(main)
      main : local_prod ref_prod(st.m);
      local_prod : { inl <= cyc; };
      ref_prod(ref int r) : { noinl <= noinl + r; noinl_arr[cyc%4] <= r; };
    endsequence
  end
  always @(posedge clk) begin
    automatic int value = cyc + 7;
    fork
      #1 `checkd(value, cyc + 6);
    join_none
    randsequence(main)
      main : { captured <= value; };
    endsequence
  end
  always @(negedge clk) begin
    `checkd(inl, cyc - 1);
    `checkd(noinl, 3 * (cyc - 1) * cyc / 2);
    `checkd(noinl_arr[(cyc-1)%4], 3 * (cyc - 1));
    `checkd(captured, cyc + 6);
    `checkd(comb, inl + noinl + noinl_arr[1]);
    if (cyc > 1) begin
      `checkd(seen, last_comb);
      `checkd(changes, cyc - 1);
    end
    last_comb = comb;
    if (cyc == 10) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
