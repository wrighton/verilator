// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each call of a function, and each process a fork starts, assigning a queue to a slice of its own
// array, reads its own queue, also when calls run at the same time (IEEE 1800-2023 6.21, 7.6, 9.3.2)

localparam int N = 131;

typedef int rows_t[$][0:1];

// Checksum, from 7, of row {0, 0} and then those of 'q', by position
function automatic int expected(rows_t q);
  int s;
  s = 7;
  s = s * 31;
  s = s * 31;
  foreach (q[i]) begin
    s = s * 31 + q[i][0];
    s = s * 31 + q[i][1];
  end
  return s;
endfunction

class Cls;
  int tag;
  static function int s_sum(rows_t q);
    /*verilator no_inline_task*/
    int a[0:N][1:0];
    int s;
    a[1:N] = q;
    s = 7;
    foreach (a[i, k]) s = s * 31 + a[i][k];
    return s;
  endfunction
  function int m_sum(rows_t q);
    /*verilator no_inline_task*/
    int a[0:N][1:0];
    int s;
    a[1:N] = q;
    s = 7;
    foreach (a[i, k]) s = s * 31 + a[i][k];
    return s + tag;
  endfunction
endclass

module t;
  bit clk = 0;
  always #1 clk = ~clk;

  // Test: two processes call one function, static method and method of one object together, each
  // with its own queue
  function automatic int f_sum(rows_t q);
    /*verilator no_inline_task*/
    int a[0:N][1:0];
    int s;
    a[1:N] = q;
    s = 7;
    foreach (a[i, k]) s = s * 31 + a[i][k];
    return s;
  endfunction
  Cls obj = new;
  rows_t qa;
  rows_t qb;
  int na = 0;
  int nb = 0;
  initial begin
    for (int i = 0; i < N; ++i) begin
      qa.push_back('{i * 10 + 1, i * 10 + 2});
      qb.push_back('{i * 10 + 50001, i * 10 + 50002});
    end
  end
  always @(posedge clk) begin
    qa[na%N][0] = na;
    `checkd(f_sum(qa), expected(qa));
    `checkd(Cls::s_sum(qa), expected(qa));
    `checkd(obj.m_sum(qa), expected(qa));
    ++na;
  end
  always @(posedge clk) begin
    qb[nb%N][1] = -nb;
    `checkd(f_sum(qb), expected(qb));
    `checkd(Cls::s_sum(qb), expected(qb));
    `checkd(obj.m_sum(qb), expected(qb));
    ++nb;
  end

  // Test: processes a fork starts in a loop each assign their own queue to a slice of their own array
  int forks_done = 0;
  initial begin
    for (int p = 0; p < 3; ++p) begin
      fork
        automatic int k = p;
        begin
          automatic rows_t q;
          automatic int a[0:N][1:0];
          for (int i = 0; i < N; ++i) q.push_back('{k * 1000 + i, k * 1000 + i + 500});
          a[1:N] = q;
          #1;
          for (int i = 0; i < N; ++i) begin
            `checkd(a[i+1][1], k * 1000 + i);
            `checkd(a[i+1][0], k * 1000 + i + 500);
          end
          ++forks_done;
        end
      join_none
    end
    wait fork;
    `checkd(forks_done, 3);
  end

  initial begin
    #400;
    `checkd(na, 200);
    `checkd(nb, 200);
    `checkd(forks_done, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
