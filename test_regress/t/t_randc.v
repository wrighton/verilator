// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

class ClsNarrow #(
    parameter int WIDTH
);
  randc bit [WIDTH-1:0] m_var;

  function void test;
    automatic int i;
    automatic int count[2**WIDTH];
    automatic int maxcount;
    automatic bit bad;
    automatic int randomize_result;
    $display("Test %m");
    for (int trial = 0; trial < 10; ++trial) begin
      for (i = 0; i < (2 ** WIDTH); ++i) begin
        randomize_result = randomize();
        if (randomize_result !== 1) $stop;
`ifdef TEST_VERBOSE
        $display("w%0d i=%0d m_var=%x", WIDTH, i, m_var);
`endif
        ++count[m_var];
      end
    end
    maxcount = count[0];
    bad = '0;
`ifndef TEST_IGNORE_RANDC
    for (i = 0; i < (2 ** WIDTH); ++i) begin
      if (maxcount != count[i]) bad = '1;
    end
`endif
    if (bad) begin
      $display("%%Error: count mismatch");
      for (i = 0; i < (2 ** WIDTH); ++i) begin
        $display("w%0d entry[%0d]=%0d", WIDTH, i, count[i]);
      end
      $stop;
    end
  endfunction

endclass

class ClsWide #(
    parameter int WIDTH
);
  randc bit [WIDTH-1:0] m_var;

  function void test;
    automatic bit [WIDTH-1:0] last;
    automatic int randomize_result;
    $display("Test %m");
    for (int i = 0; i < 100; ++i) begin
      randomize_result = randomize();
      if (randomize_result !== 1) $stop;
`ifdef TEST_VERBOSE
      $display("ww%0d i=%0d m_var=%x", WIDTH, i, m_var);
`endif
      if (i != 0) begin
`ifndef TEST_IGNORE_RANDC
        if (m_var == last) $stop;
`endif
      end
      last = m_var;
    end
  endfunction

endclass

class ClsEnum;
  typedef enum bit [3:0] {
    TWO = 2,
    FIVE = 5,
    SIX = 6
  } enum_t;

  randc enum_t m_var;

  function void test;
    automatic enum_t last;
    automatic int randomize_result;
    $display("Test %m");
    for (int trial = 0; trial < 10; ++trial) begin
      for (int i = 0; i < 3; ++i) begin
        randomize_result = randomize();
        if (randomize_result !== 1) $stop;
`ifdef TEST_VERBOSE
        $display("we i=%0d m_var=%x", i, m_var);
`endif
        if (m_var != TWO && m_var != FIVE && m_var != SIX) $stop;
        if (i != 0) begin
`ifndef TEST_IGNORE_RANDC
          if (m_var == last) $stop;
`endif
        end
        last = m_var;
      end
    end
  endfunction

endclass

class ClsPacked;
  typedef struct packed {
    bit [3:0] p;
    bit [2:0] q;
  } struct_t;
  typedef union packed {
    bit [4:0] a;
    struct packed {
      bit x;
      bit [3:0] y;
    } s;
  } union_t;

  randc struct_t m_struct;
  randc union_t m_union;

  function void test;
    automatic bit seen_struct[2**$bits(struct_t)];
    automatic bit seen_union[2**$bits(union_t)];
    automatic int randomize_result;
    $display("Test %m");
    // Each cycle of 2**width calls gives every value once (IEEE 1800-2023 18.4.2)
    for (int trial = 0; trial < 3 * 2 ** $bits(struct_t); ++trial) begin
      if (trial % 2 ** $bits(struct_t) == 0) seen_struct = '{default: 0};
      if (trial % 2 ** $bits(union_t) == 0) seen_union = '{default: 0};
      randomize_result = randomize();
      if (randomize_result !== 1) $stop;
`ifdef TEST_VERBOSE
      $display("wp i=%0d m_struct=%x m_union=%x", trial, m_struct, m_union);
`endif
`ifndef TEST_IGNORE_RANDC
      if (seen_struct[m_struct]) $stop;
      if (seen_union[m_union]) $stop;
`endif
      seen_struct[m_struct] = 1;
      seen_union[m_union] = 1;
    end
  endfunction

endclass

module t;

  ClsNarrow #(1) c1;  // Degenerate case
  ClsNarrow #(2) c2;
  ClsNarrow #(3) c3;
  ClsNarrow #(3) c3b;  // Need to have two of same size to cover dtype dedup code
  ClsNarrow #(9) c9;
  ClsWide #(31) c31;
  ClsWide #(32) c32;
  ClsEnum ce;
  ClsPacked cp;

  initial begin
    c1 = new;
    c1.test();
    c2 = new;
    c2.test();
    c3 = new;
    c3.test();
    c3b = new;
    c3b.test();
    c9 = new;
    c9.test();
    c31 = new;
    c31.test();
    c32 = new;
    c32.test();
    ce = new;
    ce.test();
    cp = new;
    cp.test();
    $write("*-* All Finished *-*\n");
    $finish();
  end

endmodule
