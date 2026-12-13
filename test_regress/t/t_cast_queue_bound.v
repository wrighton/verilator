// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

// Casts of fixed-size arrays to an equivalent type whose queue elements have
// another bound (IEEE 1800-2023 6.22.2, 6.24.1, 7.10.5)
module t (
    input clk
);
  typedef int short_q_t[$:1];
  typedef int long_q_t[$:4];
  typedef short_q_t short_a_t[2];
  typedef short_q_t short_r_t[1:0];
  typedef short_a_t short_aa_t[3];

  // Test: read with a with clause
  initial begin
    long_q_t a[2];
    int idx[$];
    a[0] = '{8, 6};
    a[1] = '{5};
    `checkd(short_a_t'(a).sum() with (item.size()), 3);
    idx = short_a_t'(a).find_index() with (item.size() == 1);
    `checkp(idx, "'{'h1}");
    `checkp(short_a_t'(a), "'{'{'h8, 'h6}, '{'h5}}");
  end

  // Test: a method writing the value of the cast leaves the operand unchanged
  initial begin
    long_q_t a[2];
    a[0] = '{8, 6};
    a[1] = '{5};
    short_a_t'(a).reverse();
    `checkp(a, "'{'{'h8, 'h6}, '{'h5}}");
  end

  // Test: elements in left-to-right order into reversed bounds
  initial begin
    long_q_t a[0:1];
    int idx[$];
    a[0] = '{8, 6};
    a[1] = '{5};
    idx = short_r_t'(a).find_index() with (item.size() == 2);
    `checkp(idx, "'{'h1}");
  end

  // Test: nested fixed-size dimensions
  initial begin
    long_q_t a[3][2];
    a[0][1] = '{8, 6};
    a[2][0] = '{5};
    `checkd(short_aa_t'(a).sum() with (item.sum() with (item.size())), 3);
  end

  // Test: elements beyond the bound of the cast type are discarded
  initial begin
    long_q_t a[2];
    a[0] = '{8, 6, 4};
    a[1] = '{5};
    `checkd(short_a_t'(a).sum() with (item.sum()), 19);
    `checkd(a[0].size(), 3);
  end

  // Test: in an automatic function and in a class method
  function automatic int sizes(long_q_t a[2]);
    return short_a_t'(a).sum() with (item.size());
  endfunction
  class Cls;
    static function int sums(long_q_t a[2]);
      return short_a_t'(a).sum() with (item.sum());
    endfunction
  endclass
  initial begin
    long_q_t a[2];
    a[0] = '{8, 6};
    a[1] = '{5};
    `checkd(sizes(a), 3);
    `checkd(Cls::sums(a), 19);
  end

  // Test: in a default argument and a static local initializer
  long_q_t d_a[2];
  function automatic int dflt(input short_a_t x = short_a_t'(d_a));
    return x.sum() with (item.size());
  endfunction
  function automatic int stat();
    static short_a_t x = short_a_t'(d_a);
    return x.sum() with (item.size());
  endfunction
  initial begin
    d_a[0] = '{8, 6, 4};
    `checkd(dflt(), 2);
    `checkd(stat(), 0);
  end

  // Test: of the iterator in a with clause
  initial begin
    typedef long_q_t long_a_t[2];
    long_a_t a[2];
    int idx[$];
    a[1][0] = '{8, 6};
    idx = a.find_index() with (short_a_t'(item) == item);
    `checkd(idx.size(), 2);
    `checkd(a.sum() with (short_a_t'(item).sum() with (item.size())), 2);
  end

  // Test: queues of another bound under a queue are not converted
  initial begin
    typedef long_q_t long_d_t[$];
    typedef short_q_t short_d_t[$];
    typedef short_d_t short_ad_t[1];
    long_d_t a[1];
    a[0].push_back('{7, 8});
    `checkp(short_ad_t'(a), "'{'{'{'h7, 'h8}}}");
  end

  // Test: bounds given by parameters
  initial begin
    localparam int SHORT = 1;
    localparam int LONG = SHORT * 4;
    typedef int short_p_t[$:SHORT];
    typedef int long_p_t[$:LONG];
    typedef short_p_t short_pa_t[2];
    long_p_t a[2];
    a[0] = '{8, 6};
    a[1] = '{5};
    `checkd(short_pa_t'(a).sum() with (item.size()), 3);
  end

  // Test: a forced value and an assertion
  short_a_t f_dst;
  long_q_t f_src[2];
  property p_same;
    bit same;
    @(posedge clk) (1, same = (short_a_t'(f_src) == f_dst)) |-> same;
  endproperty
  assert property (p_same);
  initial begin
    f_src[0] = '{3};
    force f_dst = short_a_t'(f_src);
  end

  // Test: in a continuous assignment, with values changing each cycle
  long_q_t c_a[2];
  int c_sum;
  assign c_sum = short_a_t'(c_a).sum() with (item.sum());
  int cyc = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    c_a[0] <= '{cyc, cyc + 1};
    c_a[1] <= '{cyc * 3};
    if (cyc > 1) `checkd(c_sum, (cyc - 1) * 5 + 1);
    if (cyc == 2) begin
      `checkd(f_dst[0][0], 3);
      f_src[0] = '{4};
    end
    if (cyc == 3) `checkd(f_dst[0][0], 4);
    if (cyc == 9) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
