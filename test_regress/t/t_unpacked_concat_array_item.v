// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A fixed-size array item of an unpacked array concatenation whose element type is a queue is
// one element, not spliced into several (IEEE 1800-2023 10.10)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class B;
  int id;
  function new(int i);
    id = i;
  endfunction
endclass

package pkg;
  localparam byte BYTE_ROWS[$][0:1] = '{'{8'd1, 8'd2}};
  typedef struct {
    int a;
    byte unsigned q[$][1:0] = {BYTE_ROWS};
  } defaulted_t;
  typedef struct {defaulted_t inner;} nested_t;
endpackage
package compare_pkg;
  localparam bit SAME = type (pkg::nested_t) == type (pkg::nested_t);
endpackage

module t;
  typedef int iq_t[$];
  typedef B bq_t[$];

  // Rows of a type that is not equivalent, in a function called, and in a type used, by the value
  // of a parameter
  localparam int CALLED = called(0);
  function automatic int called(input int mode);
    byte unsigned q[$][1:0];
    if (mode == 0) return 7;
    q = {pkg::BYTE_ROWS};
    return int'(q[0][1]);
  endfunction
  // Rows of an equivalent type
  localparam bit signed [31:0] BY_KEY[int][0:1] = '{5: '{3, 4}};
  localparam int FROM_KEY[$][1:0] = {BY_KEY};
  pkg::defaulted_t defaulted;
  initial begin
    `checkd(CALLED, 7);
    `checkd(called(1), 1);
    `checkd(compare_pkg::SAME, 1);
    `checkd(defaulted.q[0][1], 1);
    `checkd(FROM_KEY[0][1], 3);
    `checkd(FROM_KEY[0][0], 4);
  end

  initial begin
    begin : pattern_beside_reversed_row
      // Scenario: an assignment pattern without a type beside a row that is one element
      int rows[2][1:0];
      int row[0:1];
      row = '{3, 4};
      rows = {row, '{5, 6}};
      `checkd(rows[0][1], 3);
      `checkd(rows[0][0], 4);
      `checkd(rows[1][1], 5);
      `checkd(rows[1][0], 6);
    end
    begin : int_queue_of_queues
      // Scenario: one fixed-size array of int as the only item
      iq_t qq[$];
      int fa[2];
      fa = '{4, 5};
      qq = {fa};
      `checkd(qq.size(), 1);
      `checkd(qq[0].size(), 2);
      `checkd(qq[0][0], 4);
      `checkd(qq[0][1], 5);
      // Scenario: beside a queue item
      qq = {fa, qq[0]};
      `checkd(qq.size(), 2);
      `checkd(qq[1][1], 5);
    end
    begin : class_queue_of_queues
      // Scenario: one fixed-size array of class handles as the only item
      bq_t qq[$];
      B bfa[2];
      bfa[0] = new(1);
      bfa[1] = new(2);
      qq = {bfa};
      `checkd(qq.size(), 1);
      `checkd(qq[0].size(), 2);
      `checkd(qq[0][1].id, 2);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
