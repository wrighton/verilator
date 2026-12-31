// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2019 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t;
  task scalar_arg(int value);
  endtask

  import "DPI-C" function void dpii_open_arg(input int h[]);

  initial begin
    int i;

    i = {} + 1;

    i = {};

    i = int'({});

    scalar_arg({});

    dpii_open_arg({});

    begin
      int iq[$];
      iq.push_back({});
      iq.delete({});
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end

  class Cls;
  endclass

  initial begin
    Cls cq[$];
    Cls ca[2];
    cq = {cq, {}};
    ca = {ca[0], {}};
  end

  initial begin
    int qa[2][$];
    int q1[$], q2[$];
    int qq[$][$];
    bit dict[int];
    bit c;
    qa = {{}, {}};
    qa = '{default: {}};
    qa = ({} == {}) ? qa : qa;
    qa = {c ? {} : q1, q2};
    qq = {c ? {} : q1, q2};
    qa = {c ? q1 : {}, q2};
    qq = {c ? q1 : {}, q2};
    qa = {c ? (c ? {} : q1) : q1, q2};
    qa = '{default: c ? {} : q1};
    q1 = {} ? q1 : q2;
    qq = {c ? (c ? {} : q1) : q1, q2};
    qq = {c ? q1 :
          (c ? q1 : {}), q2};
    c = c ? {} : {};
    scalar_arg(c ? {} : {});
    c = dict.exists({});
    dict.delete({});
    qa = $signed({});
    qa = $unsigned({});
    c = 1'({});
  end

  task automatic ref_arg(ref int values[$]);
  endtask

  function void out_func (output int q[$]);
  endfunction

  function void inout_func(inout int q[$]);
  endfunction

  initial begin
    int values[$];
    bit choose;
    ref_arg({});
    out_func({});
    ref_arg(choose ? {} : values);
    out_func(choose ? {} : values);
    out_func(choose ? values : {});
    inout_func({});
    inout_func(choose ? {} : values);
    inout_func(choose ? values : {});
  end

  // An untyped sequence or property formal, used or not, or a typed one, given '{}'
  logic clk;
  sequence s_used(x);
    x == x;
  endsequence
  sequence s_unused(x);
    1;
  endsequence
  sequence s_int(int x);
    x == 0;
  endsequence
  property p_used(x);
    @(posedge clk) x + 1 == 1;
  endproperty
  sequence s_written(x);
    (1, x = 0) ##1 x == 0;
  endsequence
  int q[$];
  sequence s_cmp_queue(x);
    x == q;
  endsequence
  sequence s_queue_cmp(x);
    q == x;
  endsequence
  sequence s_queue(int qq[$]);
    qq.size() == 0;
  endsequence
  sequence s_fwd(x);
    s_queue(x);
  endsequence
  sequence s_assign_local(x);
    int lq[$];
    (1, lq = x) ##1 1;
  endsequence
  property p_seq(y);
    @(posedge clk) s_used(y);
  endproperty
  property p_written(y);
    @(posedge clk) s_written(y);
  endproperty
  property p_written_own(x);
    @(posedge clk) (1, x = 0) |-> ##1 x == 0;
  endproperty
  sequence s_two(x, y);
    x == y;
  endsequence
  sequence s_clock_formal(x, ck);
    @(posedge ck) x == x;
  endsequence
  property p_clock_missing(y);
    s_clock_formal(y);
  endproperty
  int v;
  assert property (@(posedge clk) s_used({}));
  // Controls: an unused untyped formal and a typed one, reported as before
  assert property (@(posedge clk) s_unused({}));
  assert property (@(posedge clk) s_int({}));
  assert property (p_used({}));
  assert property (@(posedge clk) s_written({}));
  assert property (@(posedge clk) s_cmp_queue({}));
  assert property (@(posedge clk) s_queue_cmp({}));
  assert property (@(posedge clk) s_fwd({}));
  assert property (@(posedge clk) s_assign_local({}));
  assert property (p_seq({}));
  assert property (p_written({}));
  assert property (p_written_own({}));
  assert property (@(posedge clk) s_used({}) and s_used({}));
  assert property (@(posedge clk) s_two({}, {}));
  // Its other errors are not reported, as the instance is not elaborated further
  assert property (p_clock_missing({}));
  // Another instance, of an actual of its own type, is elaborated as before
  assert property (@(posedge clk) s_used(v));

  sequence s_mixed(x, y);
    @(posedge clk) x == x;
  endsequence
  sequence s_default(x, y = {});
    @(posedge clk) x == x;
  endsequence
  // Only an unused formal given an empty queue, so it is reported as for s_unused
  assert property (@(posedge clk) s_mixed(v, {}));
  assert property (@(posedge clk) s_default(v));

  // Referenced only as a boolean or a sequence, so replaced by '{}' (IEEE 1800-2023 F.4.1)
  sequence s_bool_delay(x, y);
    @(posedge clk) x == x ##1 y;
  endsequence
  sequence s_bool_and(x, y);
    @(posedge clk) x == x && y;
  endsequence
  property p_bool_impl(x, y);
    @(posedge clk) x == x and (y |-> 1'b1);
  endproperty
  property p_bool_disable(x, y);
    @(posedge clk) disable iff (y) x == x;
  endproperty
  sequence s_seq_first_match(x, y);
    @(posedge clk) x == x ##0 first_match(y);
  endsequence
  sequence s_seq_throughout(x, y);
    @(posedge clk) x == x ##0 (y throughout (1 ##1 1));
  endsequence
  sequence s_seq_repeat(x, y);
    @(posedge clk) x == x ##0 y[*2];
  endsequence
  sequence s_bool_only(z);
    @(posedge clk) z;
  endsequence
  sequence s_bool_given_on(x, y);
    @(posedge clk) x == x ##0 s_bool_only(y);
  endsequence
  assert property (s_bool_delay(v, {}));
  assert property (s_bool_and(v, {}));
  assert property (p_bool_impl(v, {}));
  assert property (p_bool_disable(v, {}));
  assert property (s_seq_first_match(v, {}));
  assert property (s_seq_throughout(v, {}));
  assert property (s_seq_repeat(v, {}));
  assert property (s_bool_given_on(v, {}));

  // Mutually recursive, with the instance given '{}' after one of the other (IEEE 1800-2023
  // 16.12.17), so its formal is found referenced through the other's
  property p_recursive(x);
    @(posedge clk) 1'b1 |=> q_recursive(x);
  endproperty
  property q_recursive(y);
    @(posedge clk) (1'b1 |=> p_recursive(y)) or (y == y);
  endproperty
  assert property (q_recursive(v));
  assert property (p_recursive({}));

  // Within, not the whole of, the actual argument of an unused formal, so referenced
  sequence s_unused_z(z);
    @(posedge clk) 1;
  endsequence
  sequence s_in_select(x, y);
    @(posedge clk) x == x ##0 s_unused_z(y[0]);
  endsequence
  sequence s_in_not(x, y);
    @(posedge clk) x == x ##0 s_unused_z(!y);
  endsequence
  sequence s_in_eq(x, y);
    @(posedge clk) x == x ##0 s_unused_z(y == y);
  endsequence
  sequence s_in_add(x, y);
    @(posedge clk) x == x ##0 s_unused_z(y + 1);
  endsequence
  sequence s_in_past(x, y);
    @(posedge clk) x == x ##0 s_unused_z($past(y));
  endsequence
  sequence s_in_size(x, y);
    @(posedge clk) x == x ##0 s_unused_z(y.size());
  endsequence
  assert property (s_in_select(v, {}));
  assert property (s_in_not(v, {}));
  assert property (s_in_eq(v, {}));
  assert property (s_in_add(v, {}));
  assert property (s_in_past(v, {}));
  assert property (s_in_size(v, {}));

  // Only passed along a cycle of instances, so not referenced
  property p_ring_a(x, y);
    @(posedge clk) y == y and (1'b1 |=> p_ring_b(x, y));
  endproperty
  property p_ring_b(x, y);
    @(posedge clk) y == y and (1'b1 |=> p_ring_a(x, y));
  endproperty
  assert property (p_ring_a({}, v));
endmodule
